import 'package:sqflite/sqflite.dart';

import 'trash_schema.dart';

/// Resolve the parent inside the same transaction that writes the result.
/// This handles both orders of a concurrent trash move or restore. A deleted
/// child may have a different trash_id from its room, even in the same room.
class GenerationDestination {
  const GenerationDestination._(this.trashId);
  static const live = GenerationDestination._(null);
  final int? trashId;

  bool get archived => trashId != null;

  static Future<GenerationDestination?> room(Transaction tx, int roomId) =>
      _find(tx, 'chat_rooms', 'id=?', [roomId]);

  static Future<GenerationDestination?> post(
    Transaction tx,
    int roomId,
    int postId,
  ) =>
      _find(tx, 'community_posts', 'id=? AND chat_room_id=?', [postId, roomId]);

  /// A summary must remain hidden until both ends of its range are back.
  /// Separately deleted messages are restored after their enclosing room.
  static Future<GenerationDestination> summary(
    Transaction tx,
    int roomId,
    int start,
    int end,
  ) async {
    final parent = await room(tx, roomId);
    if (parent == null) throw StateError('Missing room');
    var result = parent;
    for (final id in {start, end}..remove(0)) {
      final pin = await _find(tx, 'chat_messages', 'id=? AND chat_room_id=?', [
        id,
        roomId,
      ]);
      if (pin == null) throw StateError('Missing summary endpoint');
      if (pin.archived && pin.trashId != parent.trashId) result = pin;
    }
    return result;
  }

  static Future<GenerationDestination?> _find(
    Transaction tx,
    String table,
    String where,
    List<int> args,
  ) async {
    final rows = await tx.rawQuery(
      'SELECT NULL AS trash_id FROM "$table" WHERE $where '
      'UNION ALL SELECT trash_id FROM "trash_$table" WHERE $where LIMIT 1',
      [...args, ...args],
    );
    if (rows.isEmpty) return null;
    return GenerationDestination._(rows.single['trash_id'] as int?);
  }

  String table(String name) => archived ? 'trash_$name' : name;

  // Only include children archived with this parent, never items the user
  // moved to the trash separately.
  String get scope => archived ? ' AND trash_id=$trashId' : '';

  /// IDs are reserved across both tables until permanent removal.
  static Future<int> updateResult(
    Database db,
    String table,
    int id,
    Map<String, Object?> values,
  ) => db.transaction((tx) async {
    final count = await tx.update(
      table,
      values,
      where: 'id=?',
      whereArgs: [id],
    );
    if (count != 0) return count;
    return tx.update('trash_$table', values, where: 'id=?', whereArgs: [id]);
  });

  Future<int> insert(
    Transaction tx,
    String name,
    Map<String, Object?> fields,
  ) async {
    if (!archived) return tx.insert(name, fields);
    // Trash tables share the live table's ID space. Reserve a fresh ID now
    // so that a later live insert cannot make restoration fail.
    final next =
        Sqflite.firstIntValue(
          await tx.rawQuery(
            'SELECT max(coalesce((SELECT seq FROM sqlite_sequence WHERE name=?),0), '
            'coalesce((SELECT max(id) FROM "trash_$name"),0)) + 1',
            [name],
          ),
        )!;
    await tx.insert(table(name), {...fields, 'id': next, 'trash_id': trashId});
    await TrashSchema.reserveId(tx, name, next);
    return next;
  }
}
