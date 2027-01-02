import 'dart:convert';

import 'package:path/path.dart' as p;
import '../models/chat/chat_message.dart';
import '../models/chat/chat_room.dart';
import 'card_fields.dart';
import 'token_counter.dart';

/// External metadata is kept separately. Local row IDs, selected prompt and
/// character links are always assigned by the receiving database.
class ExternalChat {
  final ChatRoom room;
  final List<ChatMessage> messages;
  ExternalChat(this.room, this.messages);

  static DateTime? _date(Object? raw) {
    if (raw == null) return null;
    final number = intValue(raw);
    if (number != null && number.abs() <= 8640000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(
        number.abs() < 10000000000 ? number * 1000 : number,
      );
    }
    final date = textValue(raw);
    final value = DateTime.tryParse(date);
    if (value != null) return value.toLocal();
    final match = RegExp(
      r'^(\d{4})-(\d{1,2})-(\d{1,2})\s*@?(\d{1,2})h\s*(\d{1,2})m\s*(\d{1,2})s',
    ).firstMatch(date);
    if (match == null) return null;
    int n(int i) => int.parse(match[i]!);
    return DateTime(n(1), n(2), n(3), n(4), n(5), n(6));
  }

  static ExternalChat read(String name, String text, int characterId) {
    final rows = <JsonMap>[];
    JsonMap header = {};
    var risu = false;
    Object? doc;
    try {
      doc = jsonDecode(text);
    } on FormatException {
      for (final line in const LineSplitter().convert(text)) {
        if (line.trim().isEmpty) continue;
        final value = jsonDecode(line);
        if (value is! JsonMap) {
          throw const FormatException('Invalid JSONL record');
        }
        rows.add(value);
      }
    }
    if (doc is JsonMap && doc['type'] == 'risuChat' && doc['ver'] == 2) {
      risu = true;
      final data = {...asObject(doc['data'])};
      final list = data.remove('message');
      if (list is! List) {
        throw const FormatException('Missing risuChat messages');
      }
      header = {...doc, 'data': data};
      for (final row in list) {
        rows.add(asObject(row));
      }
    } else {
      if (doc is JsonMap) rows.add(doc);
      if (rows.isNotEmpty &&
          !rows.first.containsKey('mes') &&
          (rows.first.containsKey('chat_metadata') ||
              rows.first.containsKey('user_name') ||
              rows.first.containsKey('character_name'))) {
        header = rows.removeAt(0);
      }
    }
    if (rows.isEmpty) {
      throw const FormatException('Empty or unsupported chat file');
    }
    final messages = <ChatMessage>[];
    DateTime? previous;
    final first =
        rows
            .map((r) => _date(r['send_date'] ?? r['time']))
            .whereType<DateTime>()
            .firstOrNull ??
        DateTime.now();
    for (final raw in rows) {
      final user = risu ? raw['role'] == 'user' : raw['is_user'] == true;
      final content = raw[risu ? 'data' : 'mes'];
      if (content is! String ||
          risu &&
              !const {
                'char',
                'user',
                'assistant',
                'system',
              }.contains(raw['role'])) {
        throw FormatException('Invalid message ${messages.length + 1}');
      }
      final supplied = _date(raw['send_date'] ?? raw['time']);
      final time =
          previous != null && (supplied == null || supplied.isBefore(previous))
              ? previous
              : supplied ?? first;
      previous = time;
      final swipes = raw['swipes'];
      final times = raw['swipe_info'];
      final variants = <ChatMessageVersion>[];
      if (swipes is List) {
        for (final (i, swipe) in swipes.indexed) {
          if (swipe is! String) throw const FormatException('Invalid swipe');
          final info =
              times is List && i < times.length
                  ? asObject(times[i])
                  : <String, dynamic>{};
          variants.add(
            ChatMessageVersion(
              content: swipe,
              tokenCount: TokenCounter.estimateTokenCount(swipe),
              createdAt: _date(info['send_date']) ?? time,
            ),
          );
        }
      }
      final chosen =
          intValue(raw['swipe_id']) ??
          variants.indexWhere((v) => v.content == content);
      final index = variants.isEmpty ? 0 : chosen.clamp(0, variants.length - 1);
      final value = variants.isEmpty ? content : variants[index].content;
      final meta =
          {...raw}
            ..remove(risu ? 'data' : 'mes')
            ..remove('swipes');
      if (risu && raw['role'] == 'system') meta['is_system'] = true;
      messages.add(
        ChatMessage(
          chatRoomId: 0,
          role: user ? MessageRole.user : MessageRole.assistant,
          content: value,
          createdAt: time,
          tokenCount: TokenCounter.estimateTokenCount(value),
          versions: variants,
          versionIndex: index,
          sourceData: jsonEncode(meta),
        ),
      );
    }
    final title = textValue(asObject(header['data'])['name']);
    final room = ChatRoom(
      characterId: characterId,
      name: title.isNotEmpty ? title : p.basenameWithoutExtension(name),
      sourceData: jsonEncode({'kind': risu ? 'risu' : 'st', 'header': header}),
      totalTokenCount: messages.fold(0, (n, m) => n + m.tokenCount),
      createdAt: messages.first.createdAt,
      updatedAt: messages.last.createdAt,
    );
    return ExternalChat(room, messages);
  }

  static String write(
    ChatRoom room,
    List<ChatMessage> messages, {
    required bool risu,
    String? character,
  }) {
    final source = readSource(room.sourceData);
    final same = source['kind'] == (risu ? 'risu' : 'st');
    final header = same ? asObject(source['header']) : <String, dynamic>{};
    JsonMap row(ChatMessage m) {
      final meta = readSource(m.sourceData);
      final user = m.role == MessageRole.user;
      final name = meta['name'] ?? (user ? 'User' : character ?? 'Assistant');
      return {
        if (same) ...meta,
        'name': name,
        if (risu) ...{
          'role':
              meta['is_system'] == true
                  ? 'system'
                  : user
                  ? 'user'
                  : 'char',
          'data': m.content,
          'time': meta['time'] ?? m.createdAt.millisecondsSinceEpoch,
        } else ...{
          'is_user': user,
          'is_system': meta['is_system'] == true,
          'mes': m.content,
          'send_date': meta['send_date'] ?? m.createdAt.toIso8601String(),
        },
        if (m.versions.isNotEmpty) ...{
          'swipe_id': m.versionIndex,
          'swipes': [
            for (final (i, v) in m.versions.indexed)
              i == m.versionIndex ? m.content : v.content,
          ],
        },
      };
    }

    if (risu) {
      return jsonEncode({
        ...header,
        'type': 'risuChat',
        'ver': 2,
        'folders': header['folders'] ?? [],
        'data': {
          ...asObject(header['data']),
          'name': room.name,
          'message': messages.map(row).toList(),
        },
      });
    }
    return [
      jsonEncode({
        'user_name': 'User',
        'character_name': character ?? 'Assistant',
        'create_date': room.createdAt.toIso8601String(),
        'chat_metadata': {},
        ...header,
      }),
      for (final m in messages) jsonEncode(row(m)),
    ].join('\n');
  }
}
