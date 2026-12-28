import 'dart:convert';
import 'package:sqflite/sqflite.dart';

import '../utils/risu_script.dart';

/// Store snapshots only when a card changes state. A fork inherits the
/// last snapshot in its retained messages, including when it is empty.
class RisuState {
  static Future<Map<String, String>> read(
    DatabaseExecutor db,
    int room,
    RisuScript script,
  ) async {
    final rows = await db.rawQuery(
      '''
      SELECT COALESCE((SELECT risu_vars FROM chat_messages
        WHERE chat_room_id = r.id AND risu_vars IS NOT NULL
        ORDER BY created_at DESC, id DESC LIMIT 1), r.risu_vars) AS vars
      FROM chat_rooms r WHERE r.id = ?
    ''',
      [room],
    );
    final raw = rows.firstOrNull?['vars'];
    if (raw is String) {
      try {
        final data = jsonDecode(raw);
        if (data is Map) return Map<String, String>.from(data);
      } catch (_) {
        // A malformed snapshot cannot block chat.
      }
    }
    return script.run('onStart', {}) ?? {};
  }

  static Future<Map<String, String>?> apply(
    Transaction tx,
    int room,
    RisuScript script,
    String action, {
    bool inline = false,
    String message = '',
  }) async {
    if (!inline && !script.contains(action)) return null;
    final current = await read(tx, room, script);
    final rows = await tx.rawQuery(
      '''
      SELECT (SELECT id FROM chat_messages WHERE chat_room_id=?
        ORDER BY created_at DESC,id DESC LIMIT 1) AS last,
        COUNT(*) AS total FROM chat_messages WHERE chat_room_id=?
    ''',
      [room, room],
    );
    final last = rows.single['last'];
    final next = script.run(
      action,
      current,
      inline: inline,
      messageCount: rows.single['total'] as int,
      message: message,
    );
    if (next == null) return null;
    final change = {'risu_vars': jsonEncode(next)};
    if (last == null) {
      await tx.update('chat_rooms', change, where: 'id=?', whereArgs: [room]);
    } else {
      await tx.update(
        'chat_messages',
        change,
        where: 'id=? AND chat_room_id=?',
        whereArgs: [last, room],
      );
    }
    return next;
  }
}
