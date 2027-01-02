import 'package:flan/database/database_helper.dart';
import 'package:flan/database/module_library.dart';
import 'package:flan/database/trash_schema.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/utils/card_fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  for (final version in [75, 76]) {
    test(
      'existing chat and archived character survive schema $version migration',
      () async {
        final helper = DatabaseHelper.instance;
        final old = await helper.database;
        final active = await seedChat(old, 'A');
        final archived = await seedChat(old, 'B');
        const description = 'notes <personality>my own text</personality>';
        await old.update('characters', {'description': description});
        await TrashStore.move(TrashKind.character, [archived.character]);
        final trashId = (await TrashStore.list()).single.id;
        await old.execute('DROP TABLE external_modules');
        for (final table in ['chat_rooms', 'trash_chat_rooms']) {
          await old.execute('ALTER TABLE $table DROP COLUMN module_ids');
        }
        if (version < 76) {
          for (final table in [
            'characters',
            'character_books',
            'cover_images',
            'chat_prompts',
            'prompt_items',
            'chat_rooms',
            'chat_messages',
          ]) {
            await old.execute('ALTER TABLE $table DROP COLUMN source_data');
            if (TrashSchema.tables.contains(table)) {
              await old.execute(
                'ALTER TABLE trash_$table DROP COLUMN source_data',
              );
            }
          }
        }
        await old.setVersion(version);
        await helper.closeDatabase();
        final now = await helper.database;
        expect(await now.getVersion(), DatabaseHelper.schemaVersion);
        expect(await ModuleLibrary(now).selected(active.room), isEmpty);
        await TrashStore.restore(trashId);
        for (final chat in [active, archived]) {
          final saved = (await helper.readCharacter(chat.character))!;
          expect(saved.description, description);
          expect(saved.profileText, description);
          expect(saved.cardFields, isEmpty);
          expect(
            (await helper.readChatMessagesByChatRoom(
              chat.room,
            )).map((m) => m.id),
            chat.messages,
          );
        }
      },
    );
  }
}
