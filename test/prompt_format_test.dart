import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/database/prompt_persistence.dart';
import 'package:flan/models/chat/summary_prompt_item.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/prompt/prompt_condition.dart';
import 'package:flan/models/prompt/prompt_condition_preset.dart';
import 'package:flan/models/prompt/prompt_condition_preset_value.dart';
import 'package:flan/models/prompt/prompt_item.dart';
import 'package:flan/models/prompt/prompt_item_folder.dart';
import 'package:flan/services/auxiliary_preset_transfer.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flan/services/prompt_import_source.dart';
import 'package:flan/services/prompt_log_merge.dart';
import 'package:flan/services/prompt_output_format.dart';
import 'package:flan/utils/prompt_log_parser.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final db = DatabaseHelper.instance;
  final service = AuxiliaryPromptService.instance;
  final log =
      PromptLog.parse(
        'System: New\nUser: Question\nAssistant: Answer',
      ).messages;
  List<PromptItem> imported(bool english) => [
    for (final row in PromptImportRow.log(log, english)) row.resolve()!,
  ];
  final messages = imported(false);
  var next = -20;
  test(
    'bundled conditions are independent by section and never linked to the new prompt',
    () async {
      final data =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/defaults/chat_prompts/gemini_flan_ko.json',
                ),
              )
              as Map<String, dynamic>;
      final prompt = ChatPrompt.fromJson(data);
      final id = await PromptPersistence(await db.database).save(
        prompt: prompt,
        conditions: prompt.conditionsFromJson(data),
        presets: prompt.conditionPresetsFromJson(data),
        folders: prompt.foldersFromJson(data),
        standalone: prompt.standaloneItemsFromJson(data),
        rules: [],
      );
      final rows = await PromptImportRow.main(
        prompt.copyWith(id: id),
        'ko',
        summary: false,
      );
      expect(
        rows.where(
          (r) => r.variants.any(
            (v) => v.role == PromptRole.chat || v.name == '상태창',
          ),
        ),
        isEmpty,
      );
      final perspectives =
          rows.where((row) => row.condition?.name == '시점').toList();
      expect(perspectives, hasLength(3));
      expect(perspectives.first.folder, '출력 지침');
      expect(perspectives[1].folder, '최종 체크리스트');
      perspectives.first.option = '1인칭';
      perspectives[1].option = '제한적 3인칭';
      final variable = perspectives.first.variables.single;
      perspectives.first.values[variable.id!] = '{{char}}';
      final chosen = perspectives.first.resolve()!;
      expect(chosen.content, contains('{{char}}'));
      expect(chosen.content, isNot(contains('{{시점자}}')));
      expect(chosen.name, '시점 (1인칭)');
      expect(chosen.enableMode, EnableMode.enabled);
      expect(chosen.conditionId, isNull);
      expect(chosen.folderId, isNull);
      final another = perspectives[1].resolve()!;
      expect(another.name, contains('제한적 3인칭'));
      final result =
          mergeMainPrompt(
            format: await PromptOutputFormat.main('ko'),
            folders: [],
            standalone: [],
            messages: [chosen, another],
            english: false,
            overwrite: false,
            nextId: () => next--,
          )!;
      expect(result.standalone.map((i) => i.name), [
        chosen.name,
        another.name,
        '상태창',
      ]);
      expect(result.standalone.last.isOutputFormat, isTrue);
      expect(result.standalone.first.id, isNegative);
    },
  );

  test(
    'toggle and custom value copy one language into basic summary',
    () async {
      final prompt = ChatPrompt(name: 'Two languages', useEnglishPrompt: true);
      final id = await PromptPersistence(await db.database).save(
        prompt: prompt,
        conditions: [
          PromptCondition(id: 4, name: 'Toggle'),
          PromptCondition(
            id: 5,
            name: 'View',
            type: ConditionType.variable,
            variableName: 'who',
          ),
        ],
        presets: [
          PromptConditionPreset(
            isDefault: true,
            values: [
              PromptConditionPresetValue(conditionId: 4, value: 'false'),
              PromptConditionPresetValue(
                conditionId: 5,
                value: PromptConditionPresetValue.customOptionKey,
                customValue: '{{char}}',
              ),
            ],
          ),
        ],
        folders: [],
        rules: [],
        standalone: [
          PromptItem(
            role: PromptRole.user,
            content: '초안',
            contentEnglish: 'draft {{who}}',
            conditionId: 4,
            conditionValue: 'true',
            enableMode: EnableMode.conditional,
          ),
          PromptItem(
            role: PromptRole.assistant,
            content: '대안',
            contentEnglish: 'other',
            conditionId: 4,
            conditionValue: 'false',
            enableMode: EnableMode.conditional,
            order: 1,
          ),
          PromptItem(role: PromptRole.system, content: 'native only', order: 2),
        ],
      );
      final rows = await PromptImportRow.main(
        prompt.copyWith(id: id),
        'ko',
        summary: true,
      );
      final first = rows.first;
      expect(first.resolve()!.content, 'other');
      expect(first.resolve()!.role, PromptRole.assistant);
      first.option = 'true';
      expect(first.resolve()!.content, 'draft {{char}}');
      first.custom[first.variables.single.id!] = 'custom';
      final copied = first.resolve()!;
      expect(copied.role, PromptRole.user);
      expect(copied.content, 'draft custom');
      expect(copied.contentEnglish, isEmpty);
      expect(rows.last.resolve()!.content, 'native only');
      final merged =
          mergeSummaryPrompt(
            format: await PromptOutputFormat.summary(),
            items: await SummaryPromptItem.loadDefaultItems(),
            messages: [copied],
            overwrite: true,
          )!;
      expect(merged.first.content, 'draft custom');
      expect(merged[1].role, SummaryPromptRole.summary);
      expect(merged.last.isOutputFormat, isTrue);
    },
  );

  for (final lang in ['ko', 'ja', 'en']) {
    test(
      '$lang status survives replacement and repeated imports after a manual move',
      () async {
        final fmt = await PromptOutputFormat.main(lang);
        expect(fmt.fallback.contentEnglish, contains('【📅|YYYY.MM.DD】'));
        final history = PromptItem(
          id: 1,
          role: PromptRole.chat,
          content: '',
          recentChatCount: 9,
        );
        final edited = PromptItem(
          id: 2,
          role: PromptRole.system,
          content: '${fmt.fallback.contentNative}\ncustom',
          contentEnglish: 'English edit',
          name: fmt.name,
          order: 1,
        );
        final folder = PromptItemFolder(
          id: 3,
          name: 'top',
          order: 0,
          items: [history, edited],
        );
        final first =
            mergeMainPrompt(
              format: fmt,
              folders: [folder],
              standalone: [
                PromptItem(
                  id: 9,
                  role: PromptRole.user,
                  content: 'old',
                  order: 1,
                ),
              ],
              messages: messages,
              english: false,
              overwrite: true,
              nextId: () => next--,
            )!;
        expect(first.folders.single.items.single.recentChatCount, 9);
        expect(first.folders.single.order, 3);
        expect(first.standalone.map((i) => i.content), [
          'New',
          'Question',
          'Answer',
          edited.content,
        ]);
        final status = first.standalone.last;
        expect(status.order, 4);
        expect(status.folderId, isNull);
        expect(status.contentEnglish, 'English edit');
        expect(status.isOutputFormat, isTrue);
        final changed = PromptItem.fromJson(
          status.toJson(),
        ).copyWith(order: 0, content: 'moved', name: 'custom');
        final second =
            mergeMainPrompt(
              format: fmt,
              folders: [],
              standalone: [changed],
              messages: imported(true),
              english: true,
              overwrite: true,
              nextId: () => next--,
            )!;
        expect(second.standalone.last.content, 'moved');
        expect(second.standalone.first.contentEnglish, 'New');
        expect(second.standalone.where((i) => i.isOutputFormat), hasLength(1));
      },
    );
  }

  test(
    'in-place split keeps folder, label, opposite language, and status at end',
    () async {
      final fmt = await PromptOutputFormat.main('ko');
      final items =
          mergeMainPrompt(
            format: fmt,
            folders: [
              PromptItemFolder(
                id: 7,
                name: 'F',
                order: 0,
                items: [
                  PromptItem(
                    id: 2,
                    role: PromptRole.system,
                    content: 'old',
                    name: 'label',
                    contentEnglish: 'other',
                  ),
                  PromptItem(
                    id: 3,
                    role: PromptRole.assistant,
                    content: 'tail',
                    order: 1,
                  ),
                ],
              ),
            ],
            standalone: [],
            messages: messages,
            english: false,
            overwrite: false,
            nextId: () => next--,
            target: 2,
          )!;
      final folder = items.folders.single.items;
      expect(folder.map((e) => e.content), [
        'New',
        'Question',
        'Answer',
        'tail',
      ]);
      expect(folder.first.name, 'label');
      expect(folder.first.contentEnglish, 'other');
      expect(folder[1].folderId, 7);
      expect(items.standalone.last.content, contains('【📍|'));
    },
  );

  test('merged system instruction is not imported a second time', () async {
    final fmt = await PromptOutputFormat.main('ko');
    final output = fmt.fallback.contentNative;
    final result =
        mergeMainPrompt(
          format: fmt,
          folders: [],
          standalone: [
            PromptItem(
              id: 1,
              role: PromptRole.system,
              content: 'before\n\n$output\n\n## After\nkeep',
            ),
          ],
          messages: [
            PromptItem(role: PromptRole.system, content: 'other\n\n$output'),
          ],
          english: false,
          overwrite: false,
          nextId: () => next--,
        )!;
    expect(result.standalone.last.content, output);
    expect(result.standalone.first.content, contains('## After'));
    expect(result.standalone[1].content, 'other');
    expect(
      result.standalone.where((e) => e.content.contains('【📍|')),
      hasLength(1),
    );
  });

  test(
    'rendered status is deduplicated without swallowing following text',
    () async {
      final format = await PromptOutputFormat.main('ko');
      final status = format.fallback.contentNative.replaceAll(
        '{{user}}',
        'Mira',
      );
      final edited = PromptItem(
        id: 1,
        role: PromptRole.system,
        isOutputFormat: true,
        content: 'custom',
      );
      final result =
          mergeMainPrompt(
            format: format,
            folders: [],
            standalone: [edited],
            english: false,
            overwrite: true,
            nextId: () => next--,
            messages: [
              PromptItem(
                role: PromptRole.system,
                content: 'first\n\n$status\n\nunrelated rule',
              ),
              PromptItem(role: PromptRole.user, content: 'custom'),
            ],
          )!;
      expect(result.standalone.first.content, contains('unrelated rule'));
      expect(result.standalone.first.content, isNot(contains('【📍|')));
      expect(result.standalone[1].content, 'custom');
      expect(result.standalone.last.isOutputFormat, isTrue);
    },
  );

  for (final key in AuxiliaryPromptKey.values) {
    test(
      '${key.name} protects its format without duplicating copied instructions',
      () async {
        final format = await PromptOutputFormat.auxiliary(key);
        final original = await service.defaultPrompt(key);
        final marker = switch (key) {
          AuxiliaryPromptKey.snsGenerate => '[Post]',
          AuxiliaryPromptKey.snsPostReplies ||
          AuxiliaryPromptKey.snsCommentReplies => '[Comment]',
          AuxiliaryPromptKey.newsGenerate ||
          AuxiliaryPromptKey.newsEventGenerate => '[Article]',
          AuxiliaryPromptKey.diaryGenerate => '[Diary]',
          AuxiliaryPromptKey.flanAgentSystem => '```tool_call',
          AuxiliaryPromptKey.agentSummary => '"episodes"',
          AuxiliaryPromptKey.chatTranslation => 'Output ONLY',
        };
        final saved = format.mergeAuxiliary(
          existing: original.messages,
          messages: messages,
          english: false,
          overwrite: true,
        );
        expect(saved, hasLength(4));
        expect(saved.last.isOutputFormat, isTrue);
        expect(saved.last.contentEnglish, contains(marker));
        expect(saved.last.contentNative, contains(marker));
        expect(saved.last.contentNative, isNot(original.contentNative));
        final first = format.mergeAuxiliary(
          existing: saved,
          messages: [
            PromptItem(
              role: PromptRole.system,
              content: 'Rules\n\n${original.contentNative}',
            ),
          ],
          english: false,
          overwrite: true,
        );
        expect(
          first.where((m) => m.contentNative.contains(marker)),
          hasLength(1),
        );
        expect(first.first.contentNative, contains('Rules'));
        expect(first.last.contentNative, saved.last.contentNative);
        final updated = format.mergeAuxiliary(
          existing: [
            const AuxiliaryPromptMessage(
              contentNative: 'custom format',
              contentEnglish: 'edited',
              isOutputFormat: true,
            ),
            ...first.take(1),
          ],
          messages: imported(true),
          english: true,
          overwrite: false,
        );
        expect(updated.last.contentEnglish, 'edited');
        expect(updated.last.contentNative, 'custom format');
        expect(updated[1].contentEnglish, 'New');
        expect(updated[1].contentNative, isEmpty);
      },
    );
  }

  test(
    'summary target and renamed format survive re-import after moving',
    () async {
      final fmt = await PromptOutputFormat.summary();
      final first =
          mergeSummaryPrompt(
            format: fmt,
            items: await SummaryPromptItem.loadDefaultItems(),
            messages: messages,
            overwrite: true,
          )!;
      expect(first.map((m) => m.role), [
        SummaryPromptRole.system,
        SummaryPromptRole.user,
        SummaryPromptRole.assistant,
        SummaryPromptRole.summary,
        SummaryPromptRole.system,
      ]);
      expect(first.last.content, contains('## Summary Format'));
      final reopened = SummaryPromptItem.listFromJson(
        SummaryPromptItem.listToJson([
          first.last.copyWith(name: 'custom', content: 'edited'),
          ...first.take(4),
        ]),
      );
      final second =
          mergeSummaryPrompt(
            format: fmt,
            items: reopened,
            messages: messages,
            overwrite: true,
          )!;
      expect(second.last.isOutputFormat, isTrue);
      expect(second.last.name, 'custom');
      expect(second.last.content, 'edited');
      expect(second.where((m) => m.isOutputFormat), hasLength(1));
    },
  );

  test(
    'v72 upgrade and presets preserve a format moved to first position',
    () async {
      const key = AuxiliaryPromptKey.snsGenerate;
      await service.upsert(
        key: key,
        contentNative: 'old',
        contentEnglish: '',
        useEnglish: false,
      );
      final raw = await db.database;
      for (final table in ['prompt_items', 'auxiliary_prompts']) {
        await raw.execute('ALTER TABLE $table DROP COLUMN is_output_format');
      }
      await raw.setVersion(72);
      await db.closeDatabase();
      final old = await service.get(key);
      expect(old.contentNative, 'old');
      expect(old.messages.first.isOutputFormat, isFalse);
      final edited = AuxiliaryPrompt(
        key: key,
        contentNative: 'revised',
        contentEnglish: 'edited',
        useEnglish: false,
        isOutputFormat: true,
        updatedAt: DateTime.now(),
        additionalMessages: [
          const AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.user,
            contentNative: 'body',
          ),
        ],
      );
      await service.save(edited);
      final saved = await service.get(key);
      expect(saved.messages.first.isOutputFormat, isTrue);
      expect(saved.messages.last.isOutputFormat, isFalse);
      final roundtrip = AuxiliaryPresetTransfer.decode(
        AuxiliaryPresetTransfer.encode('copy', saved),
        key,
      );
      expect(roundtrip.prompt.messages.first.isOutputFormat, isTrue);
    },
  );
}
