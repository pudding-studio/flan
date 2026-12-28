import '../database/database_helper.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/chat_prompt.dart';
import '../models/prompt/prompt_condition.dart';
import '../models/prompt/prompt_condition_preset_value.dart';
import '../models/prompt/prompt_item.dart';
import '../utils/prompt_inline_conditions.dart';
import '../utils/prompt_log_parser.dart';
import 'prompt_output_format.dart';

/// One independent checkbox. Only adjacent alternatives of the same condition
/// in the same folder share a checkbox. The same condition may appear again
/// elsewhere in a prompt with a different choice.
class PromptImportRow {
  final String? folder;
  final PromptCondition? condition;
  final List<PromptItem> variants;
  final List<PromptCondition> _variables;
  final Map<int, String> values = {};
  final Map<int, String> custom = {};
  final branches = <String, BranchChoice>{};
  PromptRole? role;
  String? option;
  late final _templates = {
    for (final item in variants)
      item: (
        PromptInlineConditions(item.content),
        PromptInlineConditions(item.contentEnglish ?? ''),
      ),
  };

  PromptImportRow._(
    this.variants, {
    this.condition,
    this.folder,
    List<PromptCondition> variables = const [],
    Map<int, PromptConditionPresetValue> defaults = const {},
  }) : _variables = variables {
    option = variants.first.conditionValue;
    for (final c in variables) {
      final value = defaults[c.id];
      values[c.id!] =
          value?.value ??
          c.options.firstOrNull?.name ??
          PromptConditionPresetValue.customOptionKey;
      custom[c.id!] = value?.customValue ?? '';
    }
  }

  PromptItem? get active =>
      condition == null
          ? variants.first
          : variants.where((v) => v.conditionValue == option).firstOrNull;

  Iterable<String> get expressions {
    final pair = _templates[active];
    if (pair == null) return const [];
    return {...pair.$1.expressions, ...pair.$2.expressions};
  }

  List<PromptCondition> get variables {
    final item = active;
    if (item == null) return const [];
    return _variables.where((c) {
      final tag = '{{${c.variableName}}}';
      return item.content.contains(tag) ||
          (item.contentEnglish?.contains(tag) ?? false);
    }).toList();
  }

  /// Materialize a snapshot, never a foreign condition ID or live link.
  PromptItem? resolve() {
    final item = active;
    if (item == null) return null;
    final pair = _templates[item]!;
    final replacements = {
      for (final c in variables)
        c.variableName!:
            values[c.id] == PromptConditionPresetValue.customOptionKey
                ? custom[c.id] ?? ''
                : values[c.id]!,
    };
    String render(PromptInlineConditions template) {
      final raw = template.resolve(branches);
      if (replacements.isEmpty) return raw;
      return raw.replaceAllMapped(
        RegExp(r'{{([^{}]+)}}'),
        (m) => replacements[m[1]] ?? m[0]!,
      );
    }

    final native = render(pair.$1);
    final english = render(pair.$2);
    if (native.trim().isEmpty && english.trim().isEmpty) return null;
    return PromptItem(
      name: item.name,
      role: role ?? item.role,
      content: native,
      contentEnglish: english,
    );
  }

  static List<PromptImportRow> log(List<LogMessage> messages, bool english) => [
    for (final m in messages)
      PromptImportRow._([
        PromptItem(
          role: PromptRole.values.byName(m.role.name),
          content: english ? '' : m.text,
          contentEnglish: english ? m.text : '',
        ),
      ]),
  ];

  static Future<List<PromptImportRow>> main(
    ChatPrompt prompt,
    String locale, {
    required bool summary,
  }) async {
    final db = DatabaseHelper.instance;
    final id = prompt.id!;
    final format = await PromptOutputFormat.main(locale);
    final folders = {
      for (final f in await db.readPromptItemFolders(id)) f.id!: f.name,
    };
    final conditions = {
      for (final c in await db.readPromptConditions(id)) c.id!: c,
    };
    for (final c in conditions.values) {
      c.options.addAll(await db.readPromptConditionOptions(c.id!));
    }
    final presets = await db.readPromptConditionPresets(id);
    final preset =
        presets.where((p) => p.isDefault).firstOrNull ?? presets.firstOrNull;
    final defaults = {
      if (preset != null)
        for (final v in await db.readPromptConditionPresetValues(preset.id!))
          if (v.conditionId != null) v.conditionId!: v,
    };
    final variables =
        conditions.values
            .where(
              (c) =>
                  c.type == ConditionType.variable &&
                  (c.variableName?.isNotEmpty ?? false),
            )
            .toList();
    final rows = <PromptImportRow>[];
    PromptImportRow? previous;
    // Read the stored language pair, before chat rendering swaps in English.
    for (final item in await db.readOrderedPromptItems(id)) {
      final last = previous;
      previous = null;
      if (item.role == PromptRole.chat || item.isOutputFormat) continue;
      final body =
          format
              .partition(
                AuxiliaryPromptMessage(
                  role: AuxiliaryPromptRole.parse(item.role.name),
                  contentNative: item.content,
                  contentEnglish: item.contentEnglish ?? '',
                ),
                itemName: item.name,
              )
              .body;
      if (body == null) continue;
      var native = body.contentNative;
      var english = body.contentEnglish;
      if (summary) {
        if ((prompt.useEnglishPrompt || native.trim().isEmpty) &&
            english.trim().isNotEmpty) {
          native = english;
        }
        english = '';
      }
      if (native.trim().isEmpty && english.trim().isEmpty) continue;
      final copy = item.copyWith(content: native, contentEnglish: english);
      final condition =
          item.enableMode == EnableMode.conditional &&
                  item.conditionValue != null
              ? conditions[item.conditionId]
              : null;
      if (condition != null &&
          last != null &&
          last.condition == condition &&
          last.variants.first.folderId == item.folderId &&
          !last.variants.any((v) => v.conditionValue == item.conditionValue)) {
        last.variants.add(copy);
        previous = last;
      } else {
        previous = PromptImportRow._(
          [copy],
          condition: condition,
          folder: folders[item.folderId],
          variables: variables,
          defaults: defaults,
        );
        rows.add(previous);
      }
    }
    for (final row in rows) {
      final initial = defaults[row.condition?.id]?.value;
      if (initial != null &&
          row.variants.any((v) => v.conditionValue == initial)) {
        row.option = initial;
      }
    }
    return rows;
  }
}
