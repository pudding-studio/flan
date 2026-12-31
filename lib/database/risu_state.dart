import 'dart:convert';
import 'package:sqflite/sqflite.dart';

import '../utils/risu_script.dart';
import 'generation_destination.dart';

/// Store snapshots only when a card changes state. A fork inherits the
/// last snapshot in its retained messages, including when it is empty.
class RisuState {
  static Future<Map<String, String>> read(
    DatabaseExecutor db,
    int room,
    RisuScript script, {
    GenerationDestination destination = GenerationDestination.live,
  }) async {
    final rows = await db.rawQuery(
      '''
      SELECT COALESCE((SELECT risu_vars FROM ${destination.table('chat_messages')}
        WHERE chat_room_id = r.id AND risu_vars IS NOT NULL${destination.scope}
        ORDER BY created_at DESC, id DESC LIMIT 1), r.risu_vars) AS vars
      FROM ${destination.table('chat_rooms')} r WHERE r.id = ?${destination.scope}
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
    GenerationDestination destination = GenerationDestination.live,
  }) async {
    if (!inline && !script.contains(action)) return null;
    final current = await read(tx, room, script, destination: destination);
    final messages = destination.table('chat_messages');
    final where = 'chat_room_id=?${destination.scope}';
    final rows = await tx.rawQuery(
      '''
      SELECT (SELECT id FROM $messages WHERE $where
        ORDER BY created_at DESC,id DESC LIMIT 1) AS last,
        COUNT(*) AS total FROM $messages WHERE $where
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
      await tx.update(
        destination.table('chat_rooms'),
        change,
        where: 'id=?${destination.scope}',
        whereArgs: [room],
      );
    } else {
      await tx.update(
        messages,
        change,
        where: 'id=? AND $where',
        whereArgs: [last, room],
      );
    }
    return next;
  }
}
