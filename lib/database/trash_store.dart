import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../models/prompt/auxiliary_catalog.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../services/generation_tasks.dart';
import 'database_helper.dart';
import 'trash_schema.dart';

enum TrashKind {
  character('characters'),
  room('chat_rooms'),
  message('chat_messages'),
  post('community_posts'),
  comment('community_comments'),
  article('news_articles'),
  diary('diary_entries');

  const TrashKind(this.table);
  final String table;
}

class TrashItem {
  TrashItem.fromRow(Map<String, Object?> row)
    : id = row['id'] as int,
      kind = TrashKind.values.byName(row['kind'] as String),
      source = row['source_id'] as int,
      title = row['title'] as String,
      location = row['location'] as String,
      container = row['container'] as int?,
      deleted = DateTime.fromMillisecondsSinceEpoch(row['deleted_at'] as int);
  final int id, source;
  final int? container;
  final TrashKind kind;
  final String title, location;
  final DateTime deleted;
  DateTime get expires => deleted.add(TrashStore.retention);
}

class TrashBusy implements Exception {}

class TrashParentMissing implements Exception {}

class TrashStore {
  static const retention = Duration(days: 30);
  static final _helper = DatabaseHelper.instance;

  // Only local schema identifiers from a fixed list of application tables
  // are used. Column order can differ between upgraded and fresh databases.
  static Future<String> _columns(Transaction tx, String table) async {
    final fields = await tx.rawQuery('PRAGMA table_info("trash_$table")');
    return fields
        .map((f) => f['name'] as String)
        .where((name) => name != 'trash_id')
        .map((name) => '"${name.replaceAll('"', '""')}"')
        .join(',');
  }

  static Future<List<TrashItem>> list() async {
    await purgeExpired();
    final rows = await (await _helper.database).query(
      'trash_items',
      orderBy: 'deleted_at DESC, id DESC',
    );
    return rows.map(TrashItem.fromRow).toList();
  }

  static void _checkIdle(Iterable<int> rooms) {
    if (GenerationTasks.instance.active.any(
      (task) => rooms.contains(task.room),
    )) {
      throw TrashBusy();
    }
  }

  /// Each bulk delete commits in full or leaves the current selection intact.
  static Future<void> move(TrashKind kind, Iterable<int> selection) async {
    final ids = selection.toSet();
    if (ids.isEmpty || ids.any((id) => id <= 0)) {
      throw ArgumentError('Invalid selection');
    }
    final rooms = <int>{};
    await (await _helper.database).transaction((tx) async {
      for (final id in ids) {
        await _archive(tx, kind, id, rooms);
      }
      _checkIdle(rooms);
    });
    if (kind == TrashKind.character || kind == TrashKind.room) {
      for (final room in rooms) {
        GenerationTasks.instance.clear(room: room);
      }
    }
    if (kind == TrashKind.character) {
      try {
        final prefs = await SharedPreferences.getInstance();
        for (final id in ids) {
          await prefs.remove('autosave_character_$id');
        }
      } catch (_) {
        debugPrint('Could not remove the deleted character draft.');
      }
    }
  }

  static Future<void> _archive(
    Transaction tx,
    TrashKind kind,
    int id,
    Set<int> rooms,
  ) async {
    final character = kind == TrashKind.character;
    final room = kind == TrashKind.room;
    final post = kind == TrashKind.post;
    final comment = kind == TrashKind.comment;
    final title = switch (kind) {
      TrashKind.character || TrashKind.room => 'name',
      TrashKind.message || TrashKind.comment => 'content',
      _ => 'title',
    };
    final links = switch (kind) {
      TrashKind.character => 'characters s',
      TrashKind.room => 'chat_rooms s JOIN characters c ON c.id=s.character_id',
      TrashKind.comment =>
        'community_comments s JOIN community_posts p ON p.id=s.post_id '
            'JOIN chat_rooms r ON r.id=p.chat_room_id JOIN characters c ON c.id=r.character_id',
      _ =>
        '${kind.table} s JOIN chat_rooms r ON r.id=s.chat_room_id JOIN characters c ON c.id=r.character_id',
    };
    final location =
        character
            ? "''"
            : room
            ? 'c.name'
            : "CASE WHEN c.name=r.name THEN c.name ELSE c.name || ' · ' || r.name END";
    final row =
        (await tx.rawQuery(
          '''
      SELECT substr(s.$title,1,96) AS title, $location AS location,
        ${character ? 's.id' : 'c.id'} AS character_id,
        ${character
              ? 'NULL'
              : room
              ? 's.id'
              : 'r.id'} AS room_id,
        ${comment
              ? 's.post_id'
              : post
              ? 's.id'
              : 'NULL'} AS post_id
      FROM $links WHERE s.id=?
    ''',
          [id],
        )).single;
    final roomId = row['room_id'] as int?;
    if (character) {
      final children = await tx.query(
        'chat_rooms',
        columns: ['id'],
        where: 'character_id=?',
        whereArgs: [id],
      );
      rooms.addAll(children.map((r) => r['id'] as int));
    } else {
      rooms.add(roomId!);
    }
    _checkIdle(rooms);
    final item = await tx.insert('trash_items', {
      ...row,
      'source_id': id,
      'kind': kind.name,
      'deleted_at': DateTime.now().millisecondsSinceEpoch,
      if (character) 'assignments': await _detachAssignments(tx, id),
    });

    if (character || room || post) {
      final column =
          character
              ? 'character_id'
              : room
              ? 'room_id'
              : 'post_id';
      await tx.update(
        'trash_items',
        {'container': item},
        where: '$column=? AND id<>? AND container IS NULL',
        whereArgs: [id, item],
      );
    }
    final filters = <String, String>{kind.table: 'id=?'};
    if (character) {
      for (final t in TrashSchema.characterChildren) {
        filters[t] = 'character_id=?';
      }
      filters['chat_rooms'] = 'character_id=?';
    }
    if (room || character) {
      final condition =
          room
              ? 'chat_room_id=?'
              : 'chat_room_id IN (SELECT id FROM chat_rooms WHERE character_id=?)';
      for (final t in TrashSchema.roomChildren) {
        filters[t] = condition;
      }
      filters['community_comments'] =
          'post_id IN (SELECT id FROM community_posts WHERE $condition)';
      // API history follows the existing deletion policy. Never restore logs.
      await tx.delete(
        'chat_logs',
        where: character ? 'character_id=? OR $condition' : condition,
        whereArgs: [if (character) id, id],
      );
    } else if (post) {
      filters['community_comments'] = 'post_id=?';
    } else if (kind == TrashKind.message) {
      filters['chat_message_metadata'] = 'chat_message_id=?';
      filters['chat_summaries'] =
          'start_pin_message_id=? OR end_pin_message_id=?';
    }
    for (final t in filters.keys) {
      final columns = await _columns(tx, t);
      await tx.execute(
        'INSERT INTO "trash_$t" (trash_id,$columns) '
        'SELECT ?, $columns FROM "$t" WHERE ${filters[t]}',
        [item, id, if (t == 'chat_summaries' && kind == TrashKind.message) id],
      );
    }
    for (final t in TrashSchema.tables.reversed.where(filters.containsKey)) {
      await tx.delete(
        t,
        where: 'id IN (SELECT id FROM "trash_$t" WHERE trash_id=?)',
        whereArgs: [item],
      );
    }
    if (kind == TrashKind.message) await _helper.refreshRoomTokens(tx, roomId!);
  }

  static Future<String> _detachAssignments(Transaction tx, int id) async {
    final values = <String, int>{};
    for (final row in await tx.query(
      'auxiliary_prompts',
      where: "catalog != '{}'",
    )) {
      final catalog = AuxiliaryCatalog.fromRow(row);
      final preset = catalog.assignments.remove(id);
      if (preset == null) continue;
      values[row['prompt_key'] as String] = preset;
      await tx.update(
        'auxiliary_prompts',
        {'catalog': catalog.encode()},
        where: 'id=?',
        whereArgs: [row['id']],
      );
    }
    return jsonEncode(values);
  }

  static Future<void> _attachAssignments(
    Transaction tx,
    int id,
    String? raw,
  ) async {
    if (raw == null || raw == '{}') return;
    final values = jsonDecode(raw) as Map<String, dynamic>;
    for (final row in await tx.query('auxiliary_prompts')) {
      final preset = values[row['prompt_key']];
      if (preset is! int) continue;
      final catalog = AuxiliaryCatalog.fromRow(row);
      if (!catalog.has(preset) || !catalog.base.key.supportsCharacter) continue;
      catalog.assign(preset, characterId: id);
      await tx.update(
        'auxiliary_prompts',
        {'catalog': catalog.encode()},
        where: 'id=?',
        whereArgs: [row['id']],
      );
    }
  }

  static Future<void> restore(int id) async {
    await (await _helper.database).transaction((tx) async {
      final row =
          (await tx.query(
            'trash_items',
            where: 'id=?',
            whereArgs: [id],
          )).single;
      final item = TrashItem.fromRow(row);
      if (!item.expires.isAfter(DateTime.now())) throw StateError('Expired');
      if (item.container != null) throw TrashParentMissing();
      final room = row['room_id'] as int?;
      if (room != null) _checkIdle([room]);
      final parent = switch (item.kind) {
        TrashKind.character => null,
        TrashKind.room => ('characters', row['character_id']),
        TrashKind.comment => ('community_posts', row['post_id']),
        _ => ('chat_rooms', room),
      };
      if (parent != null &&
          (await tx.query(
            parent.$1,
            columns: ['id'],
            where: 'id=?',
            whereArgs: [parent.$2],
          )).isEmpty) {
        throw TrashParentMissing();
      }
      final root = item.kind.table;
      final source = await tx.query(
        'trash_$root',
        columns: ['id'],
        where: 'trash_id=? AND id=?',
        whereArgs: [id, item.source],
      );
      if (source.length != 1) throw StateError('Missing source record');

      for (final table in TrashSchema.tables) {
        final saved = await tx.query(
          'trash_$table',
          columns: ['id'],
          where: 'trash_id=?',
          whereArgs: [id],
          limit: 1,
        );
        if (saved.isEmpty) continue;
        // The user may have removed a persona, scenario or prompt while
        // the room was in the trash. Keep other selections intact.
        if (table == 'chat_rooms') {
          for (final (column, target) in [
            ('selected_persona_id', 'personas'),
            ('selected_start_scenario_id', 'start_scenarios'),
            ('selected_chat_prompt_id', 'chat_prompts'),
            ('selected_condition_preset_id', 'prompt_condition_presets'),
          ]) {
            await tx.execute(
              'UPDATE trash_chat_rooms SET $column=NULL '
              'WHERE trash_id=? AND $column NOT IN (SELECT id FROM $target)',
              [id],
            );
          }
        }
        if (table == 'news_articles') {
          await tx.execute(
            'UPDATE trash_news_articles SET agent_entry_id=NULL '
            'WHERE trash_id=? AND agent_entry_id NOT IN (SELECT id FROM agent_entries)',
            [id],
          );
        }
        if (table == 'chat_summaries' && item.kind == TrashKind.message) {
          // If both pins were deleted separately, the last pin restored
          // also restores the summary. Never attach it to a missing message.
          for (final endpoint in [
            'start_pin_message_id',
            'end_pin_message_id',
          ]) {
            await tx.execute(
              '''
              UPDATE trash_chat_summaries SET trash_id=(
                SELECT m.trash_id FROM trash_chat_messages m
                WHERE m.id=trash_chat_summaries.$endpoint)
              WHERE trash_id=? AND $endpoint<>0 AND $endpoint<>?
                AND $endpoint IN (SELECT id FROM trash_chat_messages)
            ''',
              [id, item.source],
            );
          }
        }
        final columns = await _columns(tx, table);
        // An ID collision must abort the entire restore, including the root.
        await tx.execute(
          'INSERT INTO "$table" ($columns) SELECT $columns '
          'FROM "trash_$table" WHERE trash_id=?',
          [id],
        );
        await tx.delete('trash_$table', where: 'trash_id=?', whereArgs: [id]);
      }
      if (item.kind == TrashKind.message) {
        await _helper.refreshRoomTokens(tx, room!);
      }
      if (item.kind == TrashKind.character) {
        await _attachAssignments(
          tx,
          item.source,
          row['assignments'] as String?,
        );
      }
      await tx.update(
        'trash_items',
        {'container': null},
        where: 'container=?',
        whereArgs: [id],
      );
      await tx.delete('trash_items', where: 'id=?', whereArgs: [id]);
    });
  }

  static Future<void> purgeExpired() => _purge('deleted_at<=?', [
    DateTime.now().subtract(retention).millisecondsSinceEpoch,
  ]);
  static Future<void> remove(int id) => _purge('id=?', [id]);
  static Future<void> empty() => _purge('1=1', []);

  static Future<void> _purge(String where, List<Object?> args) async {
    final paths = <String>[];
    await (await _helper.database).transaction((tx) async {
      final any = await tx.query(
        'trash_items',
        columns: ['id'],
        where: where,
        whereArgs: args,
        limit: 1,
      );
      if (any.isEmpty) return;
      // Include separately deleted descendants without hitting the host
      // parameter limit. UNION also terminates on a damaged cyclic backup.
      await tx.execute('CREATE TEMP TABLE purge_ids (id INTEGER PRIMARY KEY)');
      await tx.execute('''
        INSERT INTO purge_ids
        WITH RECURSIVE removal(id) AS (
          SELECT id FROM trash_items WHERE $where
          UNION SELECT t.id FROM trash_items t JOIN removal r ON t.container=r.id
        ) SELECT id FROM removal
      ''', args);
      const selected = 'trash_id IN (SELECT id FROM purge_ids)';
      final files = await tx.query(
        'trash_cover_images',
        columns: ['path'],
        where: selected,
      );
      paths.addAll(files.map((r) => r['path']).whereType<String>());
      for (final table in ['chat_rooms', 'trash_chat_rooms']) {
        await tx.update(
          table,
          {'branch_parent_id': null, 'branch_message_id': null},
          where:
              'branch_parent_id IN (SELECT id FROM trash_chat_rooms WHERE $selected)',
        );
      }
      const removed = 'SELECT id FROM trash_chat_messages WHERE $selected';
      await tx.delete(
        'trash_chat_summaries',
        where:
            'start_pin_message_id IN ($removed) OR end_pin_message_id IN ($removed)',
      );
      for (final table in TrashSchema.tables.reversed) {
        await tx.delete('trash_$table', where: selected);
      }
      await tx.delete('trash_items', where: 'id IN (SELECT id FROM purge_ids)');
      await tx.execute('DROP TABLE temp.purge_ids');
    });
    await _helper.deleteUnusedImageFiles(paths);
  }
}
