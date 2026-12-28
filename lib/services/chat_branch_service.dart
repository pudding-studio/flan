import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import '../utils/date_formatter.dart';
import '../utils/metadata_parser.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/chat_message_metadata.dart';
import '../models/chat/chat_room.dart';
import '../models/chat/branch_tree.dart';

typedef _Row = Map<String, Object?>;

class ChatBranchService {
  final DatabaseHelper _db = DatabaseHelper.instance;

  static final ChatBranchService instance = ChatBranchService._();
  ChatBranchService._();

  Future<BranchTree> tree({int? characterId}) async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      '''
      SELECT r.id, r.character_id, c.name AS character_name, r.name,
        r.branch_parent_id, r.branch_position, m.id IS NOT NULL AS source_found
      FROM chat_rooms r
      INNER JOIN characters c ON r.character_id = c.id
      LEFT JOIN chat_messages m ON m.id = r.branch_message_id
        AND m.chat_room_id = r.branch_parent_id
      ${characterId == null ? '' : 'WHERE r.character_id = ?'}
      ORDER BY c.name COLLATE NOCASE, c.id, r.created_at, r.id
    ''',
      [if (characterId != null) characterId],
    );
    return BranchTree(rows.map(BranchRoom.fromRow));
  }

  Future<String> generateBranchName(ChatRoom source) async =>
      _nextName(await _db.database, source);

  Future<String> _nextName(DatabaseExecutor db, ChatRoom source) async {
    final suffix = RegExp(r'^(.+)\((\d+)\)$');
    final base = suffix.firstMatch(source.name)?.group(1) ?? source.name;
    final rooms = await db.query(
      'chat_rooms',
      columns: ['name'],
      where: 'character_id = ?',
      whereArgs: [source.characterId],
    );
    var highest = BigInt.zero;
    for (final room in rooms) {
      final match = suffix.firstMatch(room['name'] as String);
      if (match == null || match.group(1) != base) continue;
      final number = BigInt.parse(match.group(2)!);
      if (number > highest) highest = number;
    }
    return '$base(${highest + BigInt.one})';
  }

  /// Copy the visible conversation through the chosen message, inclusive.
  /// The name, source rows and all dependent IDs belong to one transaction.
  Future<int> createBranch({
    required ChatRoom source,
    required List<ChatMessage> messages,
    required Map<int, ChatMessageMetadata> metadataMap,
    required int branchAtIndex,
  }) async {
    RangeError.checkValidIndex(branchAtIndex, messages, 'branchAtIndex');
    final sourceId = source.id;
    if (sourceId == null) {
      throw ArgumentError('An unsaved room cannot be branched');
    }
    final selected = messages.sublist(0, branchAtIndex + 1);
    final cachedMetadata = Map.of(metadataMap);
    final db = await _db.database;
    return db.transaction((txn) async {
      final rooms = await txn.query(
        'chat_rooms',
        where: 'id = ? AND character_id = ?',
        whereArgs: [sourceId, source.characterId],
      );
      if (rooms.isEmpty) throw StateError('Source room no longer exists');
      final ids = await txn.query(
        'chat_messages',
        columns: ['id', 'created_at', 'risu_vars'],
        where: 'chat_room_id = ?',
        whereArgs: [sourceId],
        orderBy: 'created_at ASC, id ASC',
        limit: selected.length,
      );
      if (ids.length != selected.length ||
          selected.indexed.any(
            (entry) =>
                entry.$2.chatRoomId != sourceId ||
                entry.$2.id != ids[entry.$1]['id'],
          )) {
        throw StateError('Conversation changed before branching');
      }

      Future<int> copy(String table, _Row row, _Row changes) =>
          txn.insert(table, {...row, ...changes}..remove('id'));

      final now = DateTime.now().toIso8601String();
      final roomId = await copy('chat_rooms', rooms.single, {
        'name': await _nextName(txn, ChatRoom.fromMap(rooms.single)),
        'branch_parent_id': sourceId,
        'branch_message_id': selected.last.id,
        'branch_position': selected.length,
        'community_draft': null,
        'chat_draft': null,
        // The room-wide summary has no source range. Only summaries whose
        // endpoints survive the fork can safely be reused.
        'summary': '',
        'total_token_count': selected.fold<int>(
          0,
          (sum, m) => sum + m.tokenCount,
        ),
        'created_at': now,
        'updated_at': now,
      });
      Future<List<_Row>> rows(String table) => txn.query(
        table,
        where: 'chat_room_id = ?',
        whereArgs: [sourceId],
        orderBy: 'id',
      );
      Future<int> clone(String table, _Row row, [_Row? changes]) =>
          copy(table, row, {'chat_room_id': roomId, ...?changes});

      // Some metadata (e.g. agent_summarized) is only stored in SQLite.
      final metadata = {
        for (final row in await rows('chat_message_metadata'))
          row['chat_message_id'] as int: row,
      };
      final cutoff = _BranchTime(
        DateTime.parse(ids.last['created_at'] as String),
        _BranchTime.storyEnd(selected, metadata, cachedMetadata),
      );
      final messageIds = <int, int>{0: 0};
      for (final (index, message) in selected.indexed) {
        final oldId = message.id!;
        final newId = await clone('chat_messages', message.toMap(), {
          'risu_vars': ids[index]['risu_vars'],
        });
        messageIds[oldId] = newId;
        final saved = metadata[oldId];
        final cached = cachedMetadata[oldId];
        if (saved != null || cached != null) {
          await clone('chat_message_metadata', saved ?? cached!.toMap(), {
            'chat_message_id': newId,
          });
        }
      }
      for (final row in await rows('chat_summaries')) {
        final start = messageIds[row['start_pin_message_id']];
        final end = messageIds[row['end_pin_message_id']];
        if (start == null || end == null || end == 0) continue;
        await clone('chat_summaries', row, {
          'start_pin_message_id': start,
          'end_pin_message_id': end,
        });
      }
      for (final row in await rows('auto_summary_settings')) {
        await clone('auto_summary_settings', row);
      }
      for (final row in await rows('diary_entries')) {
        if (cutoff.includes(row)) await clone('diary_entries', row);
      }
      final agentIds = <int, int>{};
      for (final row in await rows('agent_entries')) {
        if (!cutoff.includes(row) || cutoff.after(row['updated_at'])) continue;
        agentIds[row['id'] as int] = await clone('agent_entries', row);
      }
      for (final row in await rows('news_articles')) {
        if (!cutoff.includes(row)) continue;
        await clone('news_articles', row, {
          'agent_entry_id': agentIds[row['agent_entry_id']],
        });
      }
      final postIds = <int, int>{};
      for (final post in await rows('community_posts')) {
        if (!cutoff.includes(post)) continue;
        postIds[post['id'] as int] = await clone('community_posts', post, {
          'community_draft': null,
          if (cutoff.after(post['favorite_used_at'])) ...{
            'favorite_used': 0,
            'favorite_used_at': null,
          },
          if (cutoff.after(post['favorited_at'])) ...{
            'is_favorited': 0,
            'favorited_at': null,
          },
        });
      }
      if (postIds.isNotEmpty) {
        final comments = await txn.rawQuery(
          '''
          SELECT c.* FROM community_comments c
          JOIN community_posts p ON p.id=c.post_id
          WHERE p.chat_room_id=? ORDER BY c.id
        ''',
          [sourceId],
        );
        for (final comment in comments) {
          final postId = postIds[comment['post_id']];
          if (postId == null || !cutoff.includes(comment)) continue;
          await copy('community_comments', comment, {'post_id': postId});
        }
      }
      return roomId;
    });
  }
}

/// Wall time prevents later publications from leaking into an old branch,
/// even for a backdated diary. Story time also bounds scheduled posts.
class _BranchTime {
  _BranchTime(this.created, this.storyUntil);
  final DateTime created;
  final DateTime? storyUntil;

  static DateTime? storyEnd(
    List<ChatMessage> messages,
    Map<int, _Row> metadata,
    Map<int, ChatMessageMetadata> cached,
  ) {
    for (final message in messages.reversed) {
      final id = message.id;
      final row = metadata[id];
      final parsed = MetadataParser.parse(message.content);
      final date = (row?['date'] as String?) ?? cached[id]?.date ?? parsed.date;
      final time = (row?['time'] as String?) ?? cached[id]?.time ?? parsed.time;
      final instant = DateFormatter.parseMetadataDateTime(
        date?.replaceAll('-', '.'),
        time,
      );
      if (instant == null) continue;
      if (time == null || !RegExp(r'^\d{1,2}:\d{2}$').hasMatch(time)) {
        return DateTime(instant.year, instant.month, instant.day + 1);
      }
      return instant.add(const Duration(minutes: 1));
    }
    return null;
  }

  bool after(Object? value) =>
      value is String && (DateTime.tryParse(value)?.isAfter(created) ?? true);

  bool includes(_Row row) {
    if (after(row['created_at'])) return false;
    final until = storyUntil;
    final date = row['date'] as String?;
    if (date != null && until != null) {
      final day = DateFormatter.parseMetadataDateTime(
        date.replaceAll('-', '.'),
        null,
      );
      return day == null || day.isBefore(until);
    }
    final time = row['time'] as String?;
    if (time == null) return true;
    final stamp = DateTime.tryParse(time);
    if (until != null) return stamp != null && stamp.isBefore(until);
    // Pre-v70 comments have only a displayed date. When there is no scene
    // clock, use that date as the sole available estimate.
    return row['created_at'] != null ||
        (stamp != null && !stamp.isAfter(created));
  }
}
