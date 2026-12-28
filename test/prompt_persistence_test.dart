import 'package:flan/database/database_helper.dart';
import 'package:flan/database/prompt_persistence.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/models/chat/summary_prompt_item.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/prompt/prompt_condition.dart';
import 'package:flan/models/prompt/prompt_condition_option.dart';
import 'package:flan/models/prompt/prompt_condition_preset.dart';
import 'package:flan/models/prompt/prompt_condition_preset_value.dart';
import 'package:flan/models/prompt/prompt_item.dart';
import 'package:flan/models/prompt/prompt_item_folder.dart';
import 'package:flan/models/prompt/prompt_regex_rule.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/providers/tokenizer_provider.dart';
import 'package:flan/screens/settings/auto_summary_screen.dart';
import 'package:flan/screens/settings/prompt_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets(
    'main editor imports copied Flan request with a final editable status',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return {
            'text':
                'POST https://example.invalid\n\nContent-Type: application/json\n\n'
                '{"systemInstruction":{"parts":[{"text":"rules"}]},"contents":['
                '{"role":"user","parts":[{"text":"ask"}]},{"role":"model","parts":[{"text":"answer"}]}]}',
          };
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      Future<void> waitFor(Finder finder) async {
        for (int i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(finder, findsWidgets);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => TokenizerProvider(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: const Scaffold(body: Text('home')),
            initialRoute: '/edit',
            routes: {'/edit': (_) => const PromptEditScreen()},
          ),
        ),
      );
      await waitFor(find.byIcon(Icons.check));
      await tester.enterText(find.byType(TextField).first, 'From log');
      await tester.tap(find.text('프롬프트').first);
      await tester.pumpAndSettle();
      final button = find.text('로그 붙여넣기');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pump();
      await tester.pumpAndSettle();
      await tester.tap(find.text('덮어쓰기'));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text('덮어쓰기'),
            )
            .last,
      );
      await waitFor(find.byIcon(Icons.shield_outlined));
      await tester.tap(find.byIcon(Icons.check).first);
      await waitFor(find.text('home'));
      await tester.runAsync(() async {
        final saved = (await helper.readAllChatPrompts()).singleWhere(
          (p) => p.name == 'From log',
        );
        final items = await helper.readOrderedPromptItems(saved.id!);
        expect(items.map((i) => i.role), [
          PromptRole.system,
          PromptRole.user,
          PromptRole.assistant,
          PromptRole.chat,
          PromptRole.system,
        ]);
        expect(items.take(3).map((i) => i.content), ['rules', 'ask', 'answer']);
        expect(items.last.isOutputFormat, isTrue);
        expect(items.last.content, contains('【📍|'));
        expect(items.last.contentEnglish, contains('Status Window'));
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'summary overwrite keeps the dynamic target and format on close',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return {'text': 'System: rules\nUser: question\nAssistant: answer'};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      Future<void> waitFor(Finder finder) async {
        for (int i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(finder, findsWidgets);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ChatModelSettingsProvider(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: const Scaffold(body: Text('done')),
            initialRoute: '/summary',
            routes: {'/summary': (_) => const AutoSummaryScreen(chatRoomId: 0)},
          ),
        ),
      );
      await waitFor(find.text('프롬프트'));
      await tester.tap(find.text('프롬프트').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('로그 붙여넣기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('로그 붙여넣기'));
      await tester.pump();
      await tester.pumpAndSettle();
      await tester.tap(find.text('덮어쓰기'));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text('덮어쓰기'),
            )
            .last,
      );
      await waitFor(find.text('메인에서 가져오기'));
      await tester.tap(find.byIcon(Icons.close).first);
      await waitFor(find.text('done'));
      final stored =
          (await tester.runAsync(() => helper.getAutoSummarySettings(0)))!;
      final items = SummaryPromptItem.listFromJson(stored.summaryPromptItems);
      expect(items.take(3).map((i) => i.content), [
        'rules',
        'question',
        'answer',
      ]);
      expect(items[3].role, SummaryPromptRole.summary);
      expect(items.last.isOutputFormat, isTrue);
      expect(items.last.content, contains('## Summary Format'));
      expect(tester.takeException(), isNull);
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
