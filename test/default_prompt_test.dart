import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/database/prompt_persistence.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/prompt/prompt_item.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flan/services/default_seeder_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  final service = DefaultSeederService();

  test(
    'refresh keeps explicit and implicit room presets and a custom global choice',
    () async {
      await service.seedDefaultChatPrompts();
      final promptId = (await helper.readSelectedChatPrompt())!.id!;
      final presets = await helper.readPromptConditionPresets(promptId);
      expect(presets.length, greaterThanOrEqualTo(2));
      final first = await helper.createChatRoom(
        ChatRoom(
          characterId: 1,
          name: 'explicit',
          selectedChatPromptId: promptId,
          selectedConditionPresetId: presets.last.id,
        ),
      );
      final second = await helper.createChatRoom(
        ChatRoom(
          characterId: 1,
          name: 'implicit',
          selectedConditionPresetId: presets.first.id,
        ),
      );
      final custom = await helper.createChatPrompt(ChatPrompt(name: 'custom'));
      await helper.setSelectedChatPrompt(custom);
      final db = await helper.database;
      // Simulate a localization change on the next app update.
      await db.update(
        'prompt_condition_presets',
        {'name': '이전 언어'},
        where: 'id = ?',
        whereArgs: [presets.last.id],
      );
      await db.update(
        'chat_prompts',
        {'use_english_prompt': 1},
        where: 'id = ?',
        whereArgs: [promptId],
      );
      await service.seedDefaultChatPrompts();
      final explicit = (await helper.readChatRoom(first))!;
      expect(explicit.selectedChatPromptId, promptId);
      expect(explicit.selectedConditionPresetId, presets.last.id);
      final implicit = (await helper.readChatRoom(second))!;
      expect(implicit.selectedChatPromptId, isNull);
      expect(implicit.selectedConditionPresetId, presets.first.id);
      final after = await helper.readPromptConditionPresets(promptId);
      expect(after.map((p) => p.name), presets.map((p) => p.name));
      expect(after.map((p) => p.id), presets.map((p) => p.id));
      expect((await helper.readChatPrompt(promptId))!.useEnglishPrompt, isTrue);
      expect((await helper.readSelectedChatPrompt())!.id, custom);
      expect(
        await db.query('chat_prompts', where: 'is_selected = 1'),
        hasLength(1),
      );
    },
  );

  test('failed refresh keeps all old rows and links', () async {
    await service.seedDefaultChatPrompts();
    final db = await helper.database;
    final id = (await helper.readSelectedChatPrompt())!.id!;
    final room = await helper.createChatRoom(
      ChatRoom(
        characterId: 1,
        name: 'room',
        selectedChatPromptId: id,
        selectedConditionPresetId:
            (await helper.readPromptConditionPresets(id)).last.id,
      ),
    );
    Future<List<Object>> rows() async => [
      for (final table in [
        'chat_prompts',
        'prompt_items',
        'prompt_item_folders',
        'prompt_conditions',
        'prompt_condition_options',
        'prompt_condition_presets',
        'prompt_condition_preset_values',
        'prompt_regex_rules',
        'chat_rooms',
      ])
        await db.query(table, orderBy: 'id'),
    ];
    final before = await rows();
    await db.execute(
      "CREATE TRIGGER fail_refresh BEFORE INSERT ON prompt_items BEGIN SELECT RAISE(ABORT, 'forced'); END",
    );
    await expectLater(
      service.seedDefaultChatPrompts(),
      throwsA(isA<DatabaseException>()),
    );
    expect((await helper.readChatRoom(room))!.selectedChatPromptId, id);
    expect(await rows(), before);
  });

  test(
    'import rolls back the parent, conditions and items on insert failure',
    () async {
      final db = await helper.database;
      final json =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/defaults/chat_prompts/gemini_flan_ko.json',
                ),
              )
              as Map<String, dynamic>;
      final prompt = ChatPrompt.fromJson(json);
      await db.execute(
        "CREATE TRIGGER fail_import BEFORE INSERT ON prompt_items BEGIN SELECT RAISE(ABORT, 'forced'); END",
      );
      await expectLater(
        helper.insertChatPromptFromJson(prompt, json),
        throwsA(isA<DatabaseException>()),
      );
      for (final table in [
        'chat_prompts',
        'prompt_conditions',
        'prompt_condition_presets',
        'prompt_items',
        'prompt_item_folders',
      ]) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    },
  );
  test(
    'edits to a built-in prompt survive app updates until explicit reset',
    () async {
      await service.seedDefaultChatPrompts();
      final orig = (await helper.readSelectedChatPrompt())!;
      final db = await helper.database;
      await PromptPersistence(db).save(
        prompt: orig.copyWith(name: '직접 수정한 제목'),
        conditions: [],
        presets: [],
        folders: [],
        standalone: [PromptItem(role: PromptRole.user, content: '개인 본문')],
        rules: [],
      );
      await service.seedDefaultChatPrompts();
      final saved = (await helper.readSelectedChatPrompt())!;
      expect(saved.id, orig.id);
      expect(saved.name, '직접 수정한 제목');
      expect(
        (await helper.readOrderedPromptItems(orig.id!)).single.content,
        '개인 본문',
      );
      await service.seedDefaultChatPrompts(resetEdits: true);
      final reset = (await helper.readSelectedChatPrompt())!;
      expect(reset.name, orig.name);
      expect(reset.id, orig.id);
      expect(
        (await helper.readOrderedPromptItems(orig.id!)).length,
        greaterThan(1),
      );
      expect(await helper.readAllChatPrompts(), hasLength(1));
    },
  );

  test(
    'legacy database upgrade and web restore preserve customizations and the old role field',
    () async {
      await service.seedDefaultChatPrompts();
      final id = (await helper.readSelectedChatPrompt())!.id!;
      final db = await helper.database;
      await db.update('chat_prompts', {
        'description': '보존할 설정',
        'created_at': '2025-01-01T12:00:00.123456',
        'updated_at': '2025-02-01T12:00:00.000',
      });
      final backup = WebBackupService();
      final snapshot = jsonDecode(utf8.decode(await backup.exportToBytes()));
      snapshot['schema_version'] = 61;
      final row = snapshot['tables']['chat_prompts'].single;
      row.remove('customized_default_name');
      row['role'] = 'system';
      await db.execute(
        'ALTER TABLE chat_prompts DROP COLUMN customized_default_name',
      );
      await db.execute('ALTER TABLE chat_prompts DROP COLUMN role');
      await db.execute('PRAGMA user_version = 61');
      await helper.closeDatabase();
      Future<void> check() async {
        await service.seedDefaultChatPrompts();
        final current = (await helper.readSelectedChatPrompt())!;
        expect(current.id, id);
        expect(current.description, '보존할 설정');
        expect(
          (await (await helper.database).query('chat_prompts')).single['role'],
          'system',
        );
      }

      await check();
      await service.seedDefaultChatPrompts(resetEdits: true);
      await backup.restoreFromBytes(utf8.encode(jsonEncode(snapshot)));
      await check();
    },
  );
}
