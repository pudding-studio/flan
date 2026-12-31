import 'package:sqflite/sqflite.dart';

/// Separate tables keep ordinary queries (including model context, exports
/// and statistics) free of deleted data. SQLite moves even large BLOBs without
/// serializing a whole conversation or image through an Android cursor.
class TrashSchema {
  static const characterChildren = [
    'character_book_folders',
    'character_books',
    'personas',
    'start_scenarios',
    'cover_images',
  ];
  static const roomChildren = [
    'chat_messages',
    'chat_message_metadata',
    'chat_summaries',
    'auto_summary_settings',
    'agent_entries',
    'diary_entries',
    'news_articles',
    'community_posts',
  ];
  static const tables = [
    'characters',
    ...characterChildren,
    'chat_rooms',
    ...roomChildren,
    'community_comments',
  ];
  static Set<String> get names => {
    'trash_items',
    for (final t in tables) 'trash_$t',
  };

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS trash_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL, source_id INTEGER NOT NULL,
        character_id INTEGER NOT NULL, room_id INTEGER, post_id INTEGER,
        container INTEGER, title TEXT NOT NULL, location TEXT NOT NULL,
        deleted_at INTEGER NOT NULL, assignments TEXT,
        UNIQUE(kind, source_id)
      )
    ''');
    for (final table in tables) {
      final info = await db.rawQuery('PRAGMA table_info("$table")');
      final fields = info
          .map((col) {
            final name = (col['name'] as String).replaceAll('"', '""');
            final type = switch (col['type']) {
              'INTEGER' => 'INTEGER',
              'BLOB' => 'BLOB',
              'REAL' => 'REAL',
              _ => 'TEXT',
            };
            return '"$name" $type${name == 'id' ? ' PRIMARY KEY' : ''}';
          })
          .join(',');
      await db.execute(
        'CREATE TABLE IF NOT EXISTS "trash_$table" (trash_id INTEGER NOT NULL, $fields)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS "idx_trash_$table" ON "trash_$table" (trash_id)',
      );
    }
  }

  // A backup imported on another device may have a higher deleted ID than
  // any live ID. Reserve it so restoring an old item can never replace a new one.
  static Future<void> reserveIds(DatabaseExecutor db) async {
    for (final table in tables) {
      final last = Sqflite.firstIntValue(
        await db.rawQuery('SELECT max(id) FROM "trash_$table"'),
      );
      if (last == null) continue;
      await reserveId(db, table, last);
    }
  }

  static Future<void> reserveId(
    DatabaseExecutor db,
    String table,
    int last,
  ) async {
    final updated = await db.rawUpdate(
      'UPDATE sqlite_sequence SET seq=max(seq, ?) WHERE name=?',
      [last, table],
    );
    if (updated == 0) {
      await db.insert('sqlite_sequence', {'name': table, 'seq': last});
    }
  }
}
