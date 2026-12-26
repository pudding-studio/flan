import 'package:flan/database/database_helper.dart';
import 'package:flan/database/prompt_persistence.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/prompt/prompt_condition.dart';
import 'package:flan/models/prompt/prompt_condition_option.dart';
import 'package:flan/models/prompt/prompt_condition_preset.dart';
import 'package:flan/models/prompt/prompt_condition_preset_value.dart';
import 'package:flan/models/prompt/prompt_item.dart';
import 'package:flan/models/prompt/prompt_item_folder.dart';
import 'package:flan/models/prompt/prompt_regex_rule.dart';
import 'package:flan/providers/tokenizer_provider.dart';
import 'package:flan/screens/settings/prompt_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;

  testWidgets(
    'new prompt opens with localized defaults and validates a blank name',
    (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => TokenizerProvider(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: const PromptEditScreen(),
          ),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.byIcon(Icons.check).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.check).first);
      await tester.pumpAndSettle();
      expect(find.text('프롬프트 이름을 입력해주세요'), findsOneWidget);
    },
  );

  group('prompt transaction', () {
    late Database db;
    late int promptId;
    late int roomId;
    late int presetId;

    Future<int> save(
      ChatPrompt prompt, {
      int? previous,
      bool clear = false,
    }) async {
      return PromptPersistence(db).save(
        prompt: prompt,
        conditions: [
          PromptCondition(
            id: -2,
            name: 'switch',
            options: [PromptConditionOption(name: 'yes')],
          ),
        ],
        presets:
            clear
                ? []
                : [
                  PromptConditionPreset(
                    id: previous ?? -1,
                    name: 'preset',
                    values: [
                      PromptConditionPresetValue(conditionId: -2, value: 'on'),
                    ],
                  ),
                ],
        folders: [
          PromptItemFolder(
            name: 'folder',
            order: 0,
            items: [
              PromptItem(
                role: PromptRole.system,
                content: '안내',
                conditionId: -2,
              ),
            ],
          ),
        ],
        standalone: [
          PromptItem(role: PromptRole.user, content: '질문', order: 1),
        ],
        rules: [PromptRegexRule(name: 'first', pattern: 'a', replacement: 'b')],
      );
    }

    setUp(() async {
      db = await helper.database;
      promptId = await save(
        ChatPrompt(name: 'first', description: 'keep', isSelected: true),
      );
      presetId = (await helper.readPromptConditionPresets(promptId)).single.id!;
      roomId = await helper.createChatRoom(
        ChatRoom(
          characterId: 1,
          name: 'room',
          selectedChatPromptId: promptId,
          selectedConditionPresetId: presetId,
        ),
      );
    });

    test(
      'editing preserves selection and rewires children without orphan rows',
      () async {
        await save(ChatPrompt(id: promptId, name: 'new'), previous: presetId);
        final prompt = (await helper.readChatPrompt(promptId))!;
        final room = (await helper.readChatRoom(roomId))!;
        expect(prompt.description, isNull);
        expect(prompt.isSelected, isTrue);
        expect(room.selectedConditionPresetId, presetId);
        expect(
          (await helper.readPromptConditionPresets(promptId)).single.id,
          presetId,
        );
        final condition = (await helper.readPromptConditions(promptId)).single;
        expect(
          (await db.query('prompt_condition_options')).single['condition_id'],
          condition.id,
        );
        expect(
          (await db.query(
            'prompt_condition_preset_values',
          )).single['condition_id'],
          condition.id,
        );
        expect(
          (await helper.readOrderedPromptItems(promptId)).first.conditionId,
          condition.id,
        );
        await save(prompt, clear: true);
        expect(
          (await helper.readChatRoom(roomId))!.selectedConditionPresetId,
          isNull,
        );
      },
    );

    test(
      'failure on the last insert restores the entire previous prompt',
      () async {
        await db.execute(
          "CREATE TRIGGER reject_rule BEFORE INSERT ON prompt_regex_rules BEGIN SELECT RAISE(ABORT, 'test'); END",
        );
        await expectLater(
          save(ChatPrompt(id: promptId, name: 'new'), clear: true),
          throwsA(isA<DatabaseException>()),
        );
        final saved = (await helper.readChatPrompt(promptId))!;
        expect(saved.name, 'first');
        expect(saved.description, 'keep');
        expect(saved.items, hasLength(2));
        expect(
          (await helper.readChatRoom(roomId))!.selectedConditionPresetId,
          presetId,
        );
        expect(
          (await helper.readPromptConditionPresets(promptId)).single.id,
          presetId,
        );
      },
    );

    test(
      'deletion clears room links and all children, built-in prompts stay protected',
      () async {
        final other = await helper.createChatPrompt(
          ChatPrompt(name: 'default', isDefault: true),
        );
        expect(await helper.deleteChatPrompt(other), 0);
        expect(await helper.deleteChatPrompt(promptId), 1);
        expect(await helper.readChatPrompt(other), isNotNull);
        final room = (await helper.readChatRoom(roomId))!;
        expect(room.selectedChatPromptId, isNull);
        expect(room.selectedConditionPresetId, isNull);
        for (final table in [
          'prompt_items',
          'prompt_item_folders',
          'prompt_regex_rules',
          'prompt_conditions',
          'prompt_condition_options',
          'prompt_condition_presets',
          'prompt_condition_preset_values',
        ]) {
          expect(await db.query(table), isEmpty, reason: table);
        }
      },
    );
  });
}
