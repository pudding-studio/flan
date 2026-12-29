import 'package:flan/database/database_helper.dart';
import 'package:flan/database/prompt_persistence.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/prompt/prompt_condition.dart';
import 'package:flan/models/prompt/prompt_condition_option.dart';
import 'package:flan/models/prompt/prompt_condition_preset.dart';
import 'package:flan/models/prompt/prompt_condition_preset_value.dart';
import 'package:flan/models/prompt/prompt_item.dart';
import 'package:flan/models/prompt/prompt_item_folder.dart';
import 'package:flan/screens/settings/auxiliary_multi_prompt_edit_screen.dart';
import 'package:flan/screens/settings/auxiliary_prompt_edit_screen.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

const _generate = AuxiliaryPromptKey.snsGenerate;
const _post = AuxiliaryPromptKey.snsPostReplies;
const _reply = AuxiliaryPromptKey.snsCommentReplies;
final _service = AuxiliaryPromptService.instance;

Future<void> _ready(WidgetTester tester) async {
  // A new tab can start its first database read mid-animation.
  for (var i = 0; i < 320; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    if (!tester.binding.hasScheduledFrame) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Editor is still busy');
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _ready(tester);
  if (finder.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
    await _ready(tester);
  }
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 350));
  await _ready(tester);
}

Future<void> _open(
  WidgetTester tester, {
  bool single = false,
  String language = 'ko',
  Size size = const Size(390, 740),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(language),
      home: const Scaffold(body: Text('home')),
      initialRoute: '/edit',
      routes: {
        '/edit':
            (_) =>
                single
                    ? const AuxiliaryPromptEditScreen(
                      promptKey: _generate,
                      title: 'SNS',
                    )
                    : const AuxiliaryMultiPromptEditScreen(
                      title: 'SNS',
                      tabs: [
                        MultiAuxTab(label: '생성', key: _generate),
                        MultiAuxTab(label: '게시글 댓글', key: _post),
                        MultiAuxTab(label: '댓글의 댓글', key: _reply),
                      ],
                    ),
      },
    ),
  );
  await _ready(tester);
}

Finder _body(int index, {bool english = false}) =>
    find.byKey(ValueKey('aux-text-$index-$english'));
Finder _role(int index) => find.byKey(ValueKey('aux-role-$index'));
Finder _actions(int index) => find.byKey(ValueKey('aux-actions-$index'));

void main() {
  useTestDatabase();
  tearDown(rootBundle.clear);

  setUp(() async {
    for (final key in [_generate, _post, _reply]) {
      await _service.upsert(
        key: key,
        contentNative: '원문 ${key.name}',
        contentEnglish: 'Existing',
        useEnglish: false,
      );
    }
  });

  Future<void> waitForDialog(WidgetTester tester) async {
    for (
      var i = 0;
      i < 180 && find.byType(AlertDialog).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _ready(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
  }

  testWidgets('shared editor moves the slot and edits only the linked format', (
    tester,
  ) async {
    await _open(
      tester,
      single: true,
      language: 'en',
      size: const Size(340, 620),
    );
    final format = find.byKey(const ValueKey('shared-format-false'));
    final name = find.byKey(const ValueKey('shared-name'));
    Future<void> waitFor(Finder widget) async {
      for (var i = 0; i < 200 && widget.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      await _ready(tester);
      expect(widget, findsOneWidget);
    }

    final create = find.byKey(const ValueKey('aux-shared-add'));
    await waitFor(create);
    await _tap(tester, create);
    await waitFor(name);
    await tester.enterText(name, 'Daily');
    await tester.enterText(_body(0), 'A<>Z');
    tester
        .widget<TextField>(_body(0))
        .controller!
        .selection = const TextSelection.collapsed(offset: 2);
    await _tap(tester, find.byKey(const ValueKey('shared-slot-0')));
    expect(
      tester.widget<TextField>(_body(0)).controller!.text,
      'A<{{format}}>Z',
    );
    tester
        .widget<TextField>(_body(0))
        .controller!
        .selection = const TextSelection.collapsed(offset: 7);
    await _tap(tester, find.byKey(const ValueKey('shared-slot-0')));
    expect(
      tester.widget<TextField>(_body(0)).controller!.text,
      'A<{{format}}>Z',
    );
    await _tap(tester, find.text('Save'));
    await waitFor(format);
    expect(
      tester.widget<TextField>(format).controller!.text,
      contains('[Post]'),
    );
    expect(_body(0), findsNothing);
    await tester.enterText(format, '[custom]');
    await _tap(tester, find.byTooltip('Preview request'));
    expect(find.textContaining('A<[custom]>Z'), findsWidgets);
    await tester.pageBack();
    await _ready(tester);
    await _tap(tester, find.text('Save'));
    final request = await tester.runAsync(() => _service.prepare(_generate));
    expect(request!.systemPrompt, 'A<[custom]>Z');
    await _tap(tester, find.byTooltip('Edit shared instructions'));
    await waitFor(name);
    await tester.enterText(_body(0), 'No slot');
    await _tap(tester, find.text('Save'));
    expect(name, findsOneWidget);
    expect(find.textContaining('Use exactly one'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await _ready(tester);
    await tester.enterText(_body(0), 'New {{format}}');
    await _tap(tester, find.text('Save'));
    await waitFor(format);
    expect(
      (await tester.runAsync(() => _service.prepare(_generate)))!.systemPrompt,
      'New [custom]',
    );
    await _tap(tester, find.byKey(const ValueKey('aux-shared')));
    await _tap(tester, find.text('Use local instructions').last);
    expect(
      tester.widget<TextField>(_body(0)).controller!.text,
      '원문 snsGenerate',
    );
    await _tap(tester, find.text('Save'));
    expect(
      (await tester.runAsync(() => _service.prepare(_generate)))!.systemPrompt,
      '원문 snsGenerate',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'advanced parameters can be enabled per feature on a small screen',
    (tester) async {
      await _open(
        tester,
        single: true,
        language: 'en',
        size: const Size(340, 620),
      );
      await _tap(tester, find.byTooltip('Preset'));
      await _tap(tester, find.text('Generation settings'));
      await waitForDialog(tester);
      await _tap(tester, find.byKey(const ValueKey('aux-parameters')));
      await _tap(tester, find.byType(Checkbox).first);
      await _tap(tester, find.byType(Checkbox).last);
      await _tap(tester, find.text('OK'));
      await _tap(tester, find.text('Save'));
      final saved = await tester.runAsync(() => _service.get(_generate));
      expect(saved!.generation.topP, .95);
      expect(saved.generation.frequencyPenalty, 0);
      expect(saved.generation.presencePenalty, isNull);
      expect(
        (await tester.runAsync(() => _service.get(_reply)))!.generation.topP,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('copy only checked main options without changing the source', (
    tester,
  ) async {
    final db = DatabaseHelper.instance;
    final id =
        (await tester.runAsync(
          () async => PromptPersistence(await db.database).save(
            prompt: ChatPrompt(name: 'Main source', useEnglishPrompt: true),
            rules: [],
            conditions: [
              PromptCondition(
                id: 1,
                name: '시점',
                type: ConditionType.singleSelect,
                options: [
                  PromptConditionOption(name: '1인칭'),
                  PromptConditionOption(name: '3인칭'),
                  PromptConditionOption(name: '없음'),
                ],
              ),
              PromptCondition(
                id: 2,
                name: '시점자',
                variableName: '시점자',
                type: ConditionType.variable,
                options: [
                  PromptConditionOption(name: '{{user}}'),
                  PromptConditionOption(name: '{{char}}'),
                ],
              ),
            ],
            presets: [
              PromptConditionPreset(
                isDefault: true,
                name: 'default',
                values: [
                  PromptConditionPresetValue(conditionId: 1, value: '3인칭'),
                  PromptConditionPresetValue(conditionId: 2, value: '{{user}}'),
                ],
              ),
            ],
            folders: [
              PromptItemFolder(
                name: '표현',
                order: 0,
                items: [
                  PromptItem(
                    name: 'First',
                    role: PromptRole.user,
                    content: '{{시점자}} {{#if night}}밤{{:else}}낮{{/if}}',
                    contentEnglish:
                        '{{시점자}} {{#if night}}night{{:else}}day{{/if}}',
                    enableMode: EnableMode.conditional,
                    conditionId: 1,
                    conditionValue: '1인칭',
                  ),
                  PromptItem(
                    name: 'Third',
                    role: PromptRole.system,
                    content: '3인칭 문장',
                    contentEnglish: 'third',
                    enableMode: EnableMode.conditional,
                    conditionId: 1,
                    conditionValue: '3인칭',
                  ),
                  PromptItem(
                    name: 'Skip',
                    role: PromptRole.assistant,
                    content: 'Omit',
                    contentEnglish: 'skip',
                  ),
                ],
              ),
            ],
            standalone: [
              PromptItem(
                name: 'Chat',
                role: PromptRole.chat,
                content: 'live',
                order: 1,
              ),
              PromptItem(
                name: 'Edited format',
                isOutputFormat: true,
                role: PromptRole.system,
                content: 'custom status',
                order: 2,
              ),
            ],
          ),
        ))!;
    await _open(tester, single: true, size: const Size(360, 640));
    await _tap(tester, find.text('메인에서 가져오기'));
    final picker = find.byKey(const ValueKey('prompt-main-source'));
    for (var i = 0; i < 250 && picker.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await _tap(tester, picker);
    await _tap(tester, find.text('Main source').last);
    await _ready(tester);
    expect(find.text('표현 › 시점'), findsOneWidget);
    expect(find.text('3인칭 문장'), findsOneWidget);
    expect(find.text('시점자'), findsNothing);
    expect(find.text('0개 선택'), findsOneWidget);
    final first = find.descendant(
      of: find.byType(Card).first,
      matching: find.byType(Checkbox),
    );
    await _tap(tester, first);
    await _tap(tester, find.byType(DropdownButton<String>).first);
    await _tap(tester, find.text('없음').last);
    expect(find.textContaining('이 선택에는'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '추가'))
          .onPressed,
      isNull,
    );
    await _tap(tester, find.byType(DropdownButton<String>).first);
    await _tap(tester, find.text('1인칭').last);
    await _tap(tester, find.byType(DropdownButton<String>).last);
    await _tap(tester, find.text('{{char}}').last);
    await _tap(tester, find.text('거짓'));
    expect(find.text('{{char}} 낮'), findsOneWidget);
    await _tap(tester, find.text('덮어쓰기'));
    await _tap(
      tester,
      find
          .descendant(of: find.byType(AlertDialog), matching: find.text('덮어쓰기'))
          .last,
    );
    expect(tester.widget<TextField>(_body(0)).controller!.text, '{{char}} 낮');
    await _tap(tester, find.text('저장'));
    final saved = (await tester.runAsync(() => _service.get(_generate)))!;
    expect(saved.messages, hasLength(2));
    expect(saved.messages.first.role, AuxiliaryPromptRole.user);
    expect(saved.messages.first.contentEnglish, '{{char}} day');
    expect(saved.messages.last.isOutputFormat, isTrue);
    expect(saved.messages.last.contentNative, contains('[Post]'));
    final source =
        (await tester.runAsync(() => db.readOrderedPromptItems(id)))!;
    expect(source, hasLength(5));
    expect(source.first.content, contains('{{#if night}}'));
    expect(source.first.conditionValue, '1인칭');
    expect(source.last.content, 'custom status');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a split draft keeps a moved, edited format across save and overwrite',
    (tester) async {
      await _open(tester, single: true);
      await tester.enterText(_body(0), '');
      await tester.enterText(
        _body(0),
        'System: rules\nUser: ask\nModel: reply',
      );
      await _ready(tester);
      await _tap(tester, find.text('여기에 나누기'));
      await _ready(tester);
      expect(tester.widget<TextField>(_body(1)).controller!.text, 'ask');
      expect(
        tester.widget<TextField>(_body(3)).controller!.text,
        contains('[Post]'),
      );
      await tester.enterText(_body(3), 'custom format');
      await _tap(tester, _actions(3));
      await _tap(tester, find.text('위로 이동'));
      await _tap(tester, find.text('저장'));
      final saved = (await tester.runAsync(() => _service.get(_generate)))!;
      expect(saved.messages[2].isOutputFormat, isTrue);
      expect(saved.messages[2].contentNative, 'custom format');
      expect(saved.messages.first.contentEnglish, 'Existing');
      await tester.pumpWidget(const SizedBox.shrink());
      await _open(tester, single: true);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return {'text': '[User] new\n[Assistant] answer'};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _tap(tester, find.text('로그 붙여넣기'));
      await _tap(tester, find.text('덮어쓰기'));
      await _tap(tester, find.widgetWithText(TextButton, '취소'));
      await _tap(tester, find.text('덮어쓰기'));
      await _tap(
        tester,
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text('덮어쓰기'),
            )
            .last,
      );
      await _ready(tester);
      expect(tester.widget<TextField>(_body(0)).controller!.text, 'new');
      expect(tester.widget<TextField>(_body(1)).controller!.text, 'answer');
      expect(
        tester.widget<TextField>(_body(2)).controller!.text,
        'custom format',
      );
      expect(_body(3), findsNothing);
      final beforeSave =
          (await tester.runAsync(() => _service.get(_generate)))!;
      expect(beforeSave.messages, hasLength(4));
      await _tap(tester, find.text('저장'));
      final finalPrompt =
          (await tester.runAsync(() => _service.get(_generate)))!;
      expect(finalPrompt.messages.last.isOutputFormat, isTrue);
      expect(finalPrompt.messages.last.contentEnglish, contains('[Post]'));
      expect(finalPrompt.messages.map((m) => m.role), [
        AuxiliaryPromptRole.user,
        AuxiliaryPromptRole.assistant,
        AuxiliaryPromptRole.system,
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancel and paste as text leave the auxiliary message structure intact',
    (tester) async {
      await _open(tester, single: true);
      const text = '[System] rules\n[User] literal';
      await tester.enterText(_body(0), '');
      await tester.enterText(_body(0), text);
      await _ready(tester);
      await _tap(tester, find.byType(CloseButton));
      await _ready(tester);
      expect(tester.widget<TextField>(_body(0)).controller!.text, isEmpty);
      await tester.enterText(_body(0), text);
      await _ready(tester);
      await _tap(tester, find.byTooltip('일반 텍스트로 붙여넣기'));
      expect(tester.widget<TextField>(_body(0)).controller!.text, text);
      expect(_body(1), findsNothing);
    },
  );

  testWidgets(
    'generation controls reject invalid numbers and persist only after save',
    (tester) async {
      await _open(
        tester,
        single: true,
        language: 'en',
        size: const Size(340, 600),
      );
      await _tap(tester, find.byTooltip('Preset'));
      await _tap(tester, find.text('Generation settings'));
      await waitForDialog(tester);
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      expect(find.text('Google AI Studio'), findsWidgets);
      await _tap(tester, find.text('Gemini 4 Neon').first);
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.first, '3');
      await tester.enterText(fields.last, '401');
      await _tap(tester, find.text('OK'));
      expect(find.textContaining('Enter a temperature'), findsOneWidget);
      await tester.enterText(fields.first, '0.8');
      await _tap(tester, find.text('OK'));
      expect(
        (await tester.runAsync(
          () => _service.get(_generate),
        ))!.generation.toJson(),
        isEmpty,
      );
      await _tap(tester, find.text('Save'));
      final saved = await tester.runAsync(() => _service.get(_generate));
      expect(saved!.generation.modelId, isNotNull);
      expect(saved.generation.temperature, 0.8);
      expect(saved.generation.maxOutputTokens, 401);
    },
  );

  testWidgets('assign a character without changing the active global preset', (
    tester,
  ) async {
    final id = await tester.runAsync(() async {
      final id = await DatabaseHelper.instance.createCharacter(
        Character(name: 'Character 1'),
      );
      await _service.edit(
        _generate,
        (c) => c.add('Local', c.base.copyWith(contentNative: 'only here')),
      );
      return id;
    });
    await _open(tester, single: true, language: 'en');
    await _tap(tester, find.byTooltip('Preset'));
    await _tap(tester, find.text('Assign to characters'));
    await waitForDialog(tester);
    await _tap(tester, find.text('Follow global setting'));
    await _tap(tester, find.text('Local').last);
    await _tap(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    final c = await tester.runAsync(() => _service.catalog(_generate));
    expect(c!.resolve(id).contentNative, 'only here');
    expect(c.resolve(null).contentNative, '원문 snsGenerate');
  });

  testWidgets(
    'compare unsaved draft with history and defaults, restore and undo',
    (tester) async {
      await tester.runAsync(() async {
        final saved = await _service.get(_generate);
        await _service.save(
          saved.copyWith(
            contentNative: 'Saved 2',
            role: AuxiliaryPromptRole.assistant,
          ),
        );
      });
      await _open(tester, single: true, language: 'en');
      await tester.enterText(_body(0), 'Draft 3');
      await _tap(tester, find.byTooltip('Preset'));
      await _tap(tester, find.text('Version history and comparison'));
      for (
        var i = 0;
        i < 160 && find.text('Restore this version').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _ready(tester);
      expect(
        find.text('Restore this version'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' / '),
      );
      Finder compared(String value) =>
          find.byWidgetPredicate((w) => w is SelectableText && w.data == value);
      expect(
        compared('원문 snsGenerate'),
        findsOneWidget,
        reason: tester
            .widgetList<SelectableText>(find.byType(SelectableText))
            .map((t) => t.data)
            .join(' / '),
      );
      expect(compared('Draft 3'), findsOneWidget);
      expect(compared('Assistant'), findsOneWidget);
      await _tap(tester, find.byType(DropdownButtonFormField<int>));
      await _tap(tester, find.text('Built-in default').last);
      expect(compared('원문 snsGenerate'), findsNothing);
      await _tap(tester, find.byType(DropdownButtonFormField<int>));
      await _tap(tester, find.textContaining('#1 · ').last);
      await _tap(tester, find.text('Restore this version'));
      await _tap(tester, find.text('Restore this version').last);
      expect(
        (await tester.runAsync(() => _service.get(_generate)))!.contentNative,
        '원문 snsGenerate',
      );
      final history = await tester.runAsync(
        () => DatabaseHelper.instance.readPromptHistory(_generate, 0),
      );
      expect(history!.first.contentNative, 'Saved 2');
    },
  );

  testWidgets('save a draft as a preset and explicitly activate it', (
    tester,
  ) async {
    await _open(tester, single: true, language: 'en');
    await tester.enterText(_body(0), 'Unsaved variation');
    await _tap(tester, find.byTooltip('Preset'));
    await _tap(tester, find.text('Save draft as new preset'));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Example',
    );
    await _tap(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    await _ready(tester);
    expect(
      (await tester.runAsync(() => _service.get(_generate)))!.contentNative,
      '원문 snsGenerate',
    );
    await _tap(tester, find.byIcon(Icons.star_border));
    await _ready(tester);
    expect(
      (await tester.runAsync(() => _service.get(_generate)))!.contentNative,
      'Unsaved variation',
    );
  });

  testWidgets(
    'edit, reorder, delete and save bilingual messages on a small screen',
    (tester) async {
      await _open(tester, size: const Size(360, 580));
      await _tap(tester, _role(0));
      await _tap(tester, find.text('User').last);
      await tester.enterText(_body(0), '질문');
      await _tap(tester, find.text('메시지 추가'));
      expect(
        tester.widget<DropdownButton<AuxiliaryPromptRole>>(_role(1)).value,
        AuxiliaryPromptRole.assistant,
      );
      await tester.enterText(_body(1), '예시 답변');
      await _tap(tester, find.text('영어'));
      await tester.enterText(_body(1, english: true), 'response');
      await _tap(tester, find.text('영어 프롬프트 사용'));
      await _tap(tester, find.text('메시지 추가'));
      await _tap(tester, _actions(2));
      await _tap(tester, find.text('삭제'));
      await _tap(tester, find.text('취소'));
      expect(_body(2, english: true), findsOneWidget);
      await _tap(tester, _actions(2));
      await _tap(tester, find.text('삭제'));
      await _tap(tester, find.text('삭제'));
      expect(_body(2, english: true), findsNothing);
      await _tap(tester, _actions(1));
      await _tap(tester, find.text('위로 이동'));
      expect(
        tester.widget<TextField>(_body(0, english: true)).controller!.text,
        'response',
      );
      await _tap(tester, find.text('저장'));
      final saved = (await tester.runAsync(() => _service.get(_generate)))!;
      expect(saved.useEnglish, isTrue);
      expect(saved.messages.map((m) => m.role), [
        AuxiliaryPromptRole.assistant,
        AuxiliaryPromptRole.user,
      ]);
      expect(saved.messages.map((m) => m.contentNative), ['예시 답변', '질문']);
      expect(saved.messages.map((m) => m.contentEnglish), [
        'response',
        'Existing',
      ]);
      await _tap(tester, find.byIcon(Icons.arrow_back));
      expect(find.text('home'), findsOneWidget);
    },
  );

  testWidgets(
    'switching SNS tabs keeps drafts and guards unsaved changes across tabs',
    (tester) async {
      await _open(tester);
      await tester.enterText(_body(0), '작성 중');
      await _tap(tester, find.text('댓글의 댓글'));
      await tester.enterText(_body(0), '대댓글');
      await _tap(tester, find.text('저장'));
      await _tap(tester, find.text('생성'));
      expect(tester.widget<TextField>(_body(0)).controller!.text, '작성 중');
      await _tap(tester, find.text('게시글 댓글'));
      await _tap(tester, find.byIcon(Icons.arrow_back));
      expect(find.text('저장하지 않은 변경사항'), findsOneWidget);
      await _tap(tester, find.text('취소'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('버리기'));
      expect(find.text('home'), findsOneWidget);
      expect(
        (await tester.runAsync(() => _service.get(_generate)))!.contentNative,
        '원문 snsGenerate',
      );
      expect(
        (await tester.runAsync(() => _service.get(_reply)))!.contentNative,
        '대댓글',
      );
      expect(
        (await tester.runAsync(() => _service.get(_post)))!.contentNative,
        '원문 snsPostReplies',
      );
    },
  );

  testWidgets(
    'single editor reset removes extra messages and clears the exit warning',
    (tester) async {
      await _open(
        tester,
        single: true,
        language: 'ja',
        size: const Size(320, 430),
      );
      await _tap(tester, find.text('メッセージを追加'));
      await tester.enterText(_body(1), '例');
      await _tap(tester, find.byTooltip('既定値に戻す'));
      await _tap(tester, find.text('既定値に戻す').last);
      expect(_body(1), findsNothing);
      expect(
        tester.widget<TextField>(_body(0)).controller!.text,
        isNot(startsWith('원문')),
      );
      final restored = (await tester.runAsync(() => _service.get(_generate)))!;
      expect(restored.messages.single.role, AuxiliaryPromptRole.system);
      expect(restored.contentNative, isNot('원문 snsGenerate'));
      await _tap(tester, find.byIcon(Icons.arrow_back));
      expect(find.text('home'), findsOneWidget);
    },
  );

  testWidgets('save failure retains edits for retry', (tester) async {
    await _open(tester, single: true, language: 'en');
    await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      await db.execute(
        "CREATE TRIGGER fail_save BEFORE UPDATE ON auxiliary_prompts BEGIN SELECT RAISE(ABORT, 'test'); END;",
      );
    });
    await tester.enterText(_body(0), 'edited');
    await _tap(tester, find.text('Save'));
    expect(tester.widget<TextField>(_body(0)).controller!.text, 'edited');
    expect(
      (await tester.runAsync(() => _service.get(_generate)))!.contentNative,
      '원문 snsGenerate',
    );
    await tester.runAsync(() async {
      await (await DatabaseHelper.instance.database).execute(
        'DROP TRIGGER fail_save',
      );
    });
    await tester.pump(const Duration(seconds: 3));
    await _tap(tester, find.text('Save'));
    expect(
      (await tester.runAsync(() => _service.get(_generate)))!.contentNative,
      'edited',
    );
  });
}
