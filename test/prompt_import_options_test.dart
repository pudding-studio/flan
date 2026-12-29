import 'package:flan/database/database_helper.dart';
import 'package:flan/database/prompt_persistence.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/prompt/prompt_condition.dart';
import 'package:flan/models/prompt/prompt_condition_option.dart';
import 'package:flan/models/prompt/prompt_condition_preset.dart';
import 'package:flan/models/prompt/prompt_condition_preset_value.dart';
import 'package:flan/models/prompt/prompt_item.dart';
import 'package:flan/services/prompt_import_source.dart';
import 'package:flan/utils/prompt_inline_conditions.dart';
import 'package:flan/utils/risu_preset_converter.dart';
import 'package:flan/widgets/settings/prompt_log_import.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

const _native =
    '{{#when::len::tis::0}}짧은 글{{/when}}'
    '{{#if {{equal::{{getglobalvar::toggle_len}}::1}}}}보통 글{{/if}}'
    '{{#if {{? @toggle_len == 2}}}}긴 글{{/if}}'
    '{{#when::분량::tisnot::0}}!{{/when}}';
const _english = '{{#when::len::tis::2}}Long{{:else}}Other{{/when}}';

PromptCondition _length() => PromptCondition(
  id: 1,
  name: '분량',
  variableName: 'len',
  type: ConditionType.singleSelect,
  options: [
    for (final name in ['짧게', '보통', '길게']) PromptConditionOption(name: name),
  ],
);

Future<ChatPrompt> _save({
  List<PromptItem>? items,
  List<PromptCondition>? conditions,
  List<PromptConditionPresetValue>? values,
}) async {
  final prompt = ChatPrompt(name: 'Option test', useEnglishPrompt: true);
  final id = await PromptPersistence(
    await DatabaseHelper.instance.database,
  ).save(
    prompt: prompt,
    conditions: conditions ?? [_length()],
    presets: [
      PromptConditionPreset(
        isDefault: true,
        values:
            values ?? [PromptConditionPresetValue(conditionId: 1, value: '보통')],
      ),
    ],
    folders: [],
    rules: [],
    standalone:
        items ??
        [
          PromptItem(
            name: 'Writing',
            role: PromptRole.system,
            content: _native,
            contentEnglish: _english,
          ),
          PromptItem(
            name: 'Check',
            role: PromptRole.user,
            content: _native,
            order: 1,
          ),
        ],
  );
  return prompt.copyWith(id: id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  // A cached asset Future from a widget test belongs to that test's fake clock.
  tearDown(rootBundle.clear);

  test('skip empty system wrappers after picking a Risu option', () async {
    final prompt = await _save(
      items: [
        PromptItem(
          role: PromptRole.user,
          content: 'system: {{#when::len::tis::0}}짧은 글{{/when}}',
          contentEnglish: 'system: {{#when::len::tis::0}}Short{{/when}}',
        ),
        PromptItem(
          role: PromptRole.user,
          content: 'system: {{#when::len::tis::2}}system: 긴 글{{/when}}',
          contentEnglish: 'system: {{#when::len::tis::0}}Short{{/when}}',
          order: 1,
        ),
      ],
    );
    final rows = await PromptImportRow.main(prompt, 'ko', summary: false);
    for (final row in rows) {
      row.selectOption(row.inlineOptions.single, '길게');
    }
    expect(rows.first.resolve(), isNull);
    expect(rows.last.resolve()!.content, 'system: 긴 글');
    expect(rows.last.resolve()!.contentEnglish, isEmpty);
    expect(rows.last.resolve()!.role, PromptRole.user);
    rows.last.selectOption(rows.last.inlineOptions.single, '짧게');
    expect(rows.last.resolve()!.content, isEmpty);
    expect(rows.last.resolve()!.contentEnglish, 'system: Short');
    rows.first.selectOption(rows.first.inlineOptions.single, null);
    expect(rows.first.resolve()!.content, rows.first.active!.content);
  });

  test(
    'group all IF and WHEN tests of a source option across both languages per row',
    () async {
      final prompt = await _save();
      final rows = await PromptImportRow.main(prompt, 'ko', summary: false);
      final row = rows.first;
      expect(row.manualExpressions, isEmpty);
      final c = row.inlineOptions.single;
      expect(c.name, '분량');
      expect(row.selectedOption(c), '보통');
      expect(row.resolve()!.content, '보통 글!');
      expect(row.resolve()!.contentEnglish, 'Other');
      row.selectOption(c, '길게');
      expect(row.resolve()!.content, '긴 글!');
      expect(row.resolve()!.contentEnglish, 'Long');
      expect(rows.last.resolve()!.content, '보통 글!');
      row.selectOption(c, '짧게');
      expect(row.resolve()!.content, '짧은 글');
      row.selectOption(c, null);
      expect(row.resolve()!.content, _native);
      expect(row.resolve()!.contentEnglish, _english);
      final summary =
          (await PromptImportRow.main(prompt, 'ko', summary: true)).first;
      summary.selectOption(summary.inlineOptions.single, '길게');
      expect(summary.resolve()!.content, 'Long');
      expect(summary.resolve()!.contentEnglish, isEmpty);
      expect(
        (await DatabaseHelper.instance.readOrderedPromptItems(
          prompt.id!,
        )).first.content,
        _native,
      );
    },
  );

  test(
    'Risu source key, group label, checkbox and nested comparison work together',
    () async {
      final raw = RisuPresetConverter.convertToNativeFormat({
        'mainPrompt': '',
        'globalNote': '',
        'customPromptTemplateToggle':
            '=문체=group\nlen=분량=select=짧게,보통,길게\nmood=분위기\n==groupEnd',
        'promptTemplate': [
          {
            'type': 'plain',
            'name': 'Rule',
            'role': 'system',
            'text':
                '{{#when::toggle::mood}}A{{#if {{? {{getglobalvar::toggle_len}} >= 1}}}}B{{:else}}C{{/if}}{{:else}}D{{/when}}'
                '{{#if {{and::{{getglobalvar::toggle_mood}}::{{equal::{{getglobalvar::toggle_len}}::2}}}}}}E{{/if}}'
                '{{#if {{not::{{getglobalvar::toggle_mood}}}}}}F{{/if}}',
          },
        ],
      }, fileName: 'test');
      final preset = ChatPrompt.fromJson(raw);
      final prompt = await _save(
        items: preset.standaloneItemsFromJson(raw),
        conditions: preset.conditionsFromJson(raw),
        values: preset.conditionPresetsFromJson(raw).single.values,
      );
      final row =
          (await PromptImportRow.main(prompt, 'ko', summary: false)).first;
      final length = row.inlineOptions.firstWhere(
        (c) => c.variableName == 'len',
      );
      final mood = row.inlineOptions.firstWhere(
        (c) => c.variableName == 'mood',
      );
      expect(length.name, '문체 / 분량');
      expect(row.manualExpressions, isEmpty);
      expect(row.selectedOption(length), isNull);
      expect(row.selectedOption(mood), 'false');
      row.selectOption(length, '길게');
      expect(row.resolve()!.content, 'DF');
      row.selectOption(mood, 'true');
      expect(row.resolve()!.content, 'ABE');
      row.selectOption(length, '짧게');
      expect(row.resolve()!.content, 'AC');
    },
  );

  test(
    'item-level condition drives the matching inline expression once',
    () async {
      final prompt = await _save(
        items: [
          for (final (i, name) in ['짧게', '보통', '길게'].indexed)
            PromptItem(
              role: PromptRole.system,
              content: _native,
              order: i,
              enableMode: EnableMode.conditional,
              conditionValue: name,
              conditionId: 1,
            ),
        ],
      );
      final row =
          (await PromptImportRow.main(prompt, 'ko', summary: false)).single;
      expect(row.manualExpressions, isEmpty);
      expect(row.inlineOptions, isEmpty);
      expect(row.resolve()!.content, '보통 글!');
      row.option = '짧게';
      expect(row.resolve()!.content, '짧은 글');
    },
  );

  test(
    'unknown runtime inputs, conflicting names and non-option macros stay manual',
    () async {
      const text =
          '{{#if {{and::{{getglobalvar::toggle_len}}::{{getvar::state}}}}}}A{{:else}}B{{/if}}'
          '{{#when::toggle::unknown}}C{{/when}}'
          '{{#if {{setvar::x::{{getglobalvar::toggle_len}}}}}}D{{/if}}'
          '{{#when::분량::tis::1}}E{{/when}}';
      final prompt = await _save(
        items: [PromptItem(role: PromptRole.system, content: text)],
        conditions: [
          _length(),
          PromptCondition(name: '분량', variableName: 'collision', id: 2),
        ],
      );
      final row =
          (await PromptImportRow.main(prompt, 'ko', summary: false)).single;
      expect(row.inlineOptions, isEmpty);
      expect(row.manualExpressions, hasLength(4));
      expect(row.resolve()!.content, text);
      final key = row.manualExpressions.first;
      expect(row.samples(key, english: false), ('A', 'B'));
      row.branches[key] = BranchChoice.no;
      expect(row.resolve()!.content, startsWith('B{{#when'));
    },
  );

  test(
    'missing option list keeps the two underlying texts selectable',
    () async {
      final prompt = await _save(
        conditions: [
          PromptCondition(
            id: 1,
            name: '분량',
            type: ConditionType.singleSelect,
            variableName: 'len',
          ),
        ],
        items: [PromptItem(role: PromptRole.system, content: _english)],
      );
      final row =
          (await PromptImportRow.main(prompt, 'ko', summary: false)).single;
      expect(row.inlineOptions, isEmpty);
      final key = row.manualExpressions.single;
      expect(row.samples(key, english: false), ('Long', 'Other'));
      row.branches[key] = BranchChoice.yes;
      expect(row.resolve()!.content, 'Long');
    },
  );

  for (final many in [false, true]) {
    testWidgets(
      'items display named options without IF syntax on a small device (long list: $many)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(340, 620));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final condition = _length();
        if (many) {
          for (var i = 0; i < 8; i++) {
            condition.options.add(PromptConditionOption(name: 'Other $i'));
          }
        }
        await tester.runAsync(() => _save(conditions: [condition], values: []));
        PromptLogImport? result;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      onPressed: () async {
                        result = await PromptLogImport.open(
                          context,
                          english: false,
                          fromMain: true,
                        );
                      },
                      child: const Text('open'),
                    ),
                  ),
            ),
          ),
        );
        Future<void> tap(Finder finder) async {
          for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 30));
          }
          expect(finder, findsOneWidget);
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pump(const Duration(milliseconds: 320));
          for (
            var i = 0;
            i < 200 &&
                find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 30));
          }
          await tester.pumpAndSettle();
        }

        await tap(find.text('open'));
        await tap(find.byKey(const ValueKey('prompt-main-source')));
        await tap(find.text('Option test').last);
        expect(find.textContaining('분량 · 짧게 / 보통 / 길게'), findsWidgets);
        expect(find.textContaining('toggle_len'), findsNothing);
        await tap(
          find.descendant(
            of: find.byType(Card).first,
            matching: find.byType(Checkbox),
          ),
        );
        expect(find.text('분량'), findsOneWidget);
        if (many) {
          await tap(find.byType(DropdownButton<int>));
        }
        expect(find.text('짧게'), findsOneWidget);
        expect(find.text('보통'), findsOneWidget);
        expect(find.text('참'), findsNothing);
        expect(find.text('거짓'), findsNothing);
        expect(find.textContaining('toggle_len'), findsNothing);
        expect(find.textContaining('tis::'), findsNothing);
        await tap(find.text('길게'));
        expect(find.text('긴 글!'), findsOneWidget);
        await tap(find.text('추가'));
        expect(result!.messages.single.content, '긴 글!');
        expect(result!.messages.single.contentEnglish, 'Long');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
