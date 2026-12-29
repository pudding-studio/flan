import '../database/database_helper.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/chat_prompt.dart';
import '../models/prompt/prompt_condition.dart';
import '../models/prompt/prompt_condition_preset_value.dart';
import '../models/prompt/prompt_item.dart';
import '../utils/cbs/cbs_app_bridge.dart';
import '../utils/prompt_inline_conditions.dart';
import '../utils/prompt_log_parser.dart';
import '../utils/risu_system_message.dart';
import 'prompt_option_binding.dart';
import 'prompt_output_format.dart';

/// One independent checkbox. Only adjacent alternatives of the same condition
/// in the same folder share a checkbox. The same condition may appear again
/// elsewhere in a prompt with a different choice.
class PromptImportRow {
  final String? folder;
  final PromptCondition? condition;
  final List<PromptItem> variants;
  final List<PromptCondition> _variables;
  final PromptOptionIndex? _index;
  final Map<int, PromptConditionPresetValue> _defaults;
  final _selected = <int, String?>{};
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
    PromptOptionIndex? index,
    List<PromptCondition> variables = const [],
    Map<int, PromptConditionPresetValue> defaults = const {},
  }) : _index = index,
       _defaults = defaults,
       _variables = variables {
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

  late final _bindings = {
    for (final entry in _templates.entries)
      entry.key: {
        for (final key in {
          ...entry.value.$1.expressions,
          ...entry.value.$2.expressions,
        })
          key: _index?.bind(
            key,
            entry.value.$1.usesWhenOperators(key) ||
                entry.value.$2.usesWhenOperators(key),
          ),
      },
  };

  Map<String, PromptOptionBinding?> get _current =>
      _bindings[active] ?? const {};

  Iterable<String> get manualExpressions =>
      _current.keys.where((key) => _current[key] == null);

  (String, String) samples(String key, {required bool english}) {
    final pair = _templates[active]!;
    final sample = (english ? pair.$2 : pair.$1).samples(key);
    if (sample != ('', '')) return sample;
    return (english ? pair.$1 : pair.$2).samples(key);
  }

  // Use the existing item selector when it also controls a block in its body.
  Set<PromptCondition> get _bound => {
    for (final b in _current.values)
      if (b != null) ...b.conditions,
  };

  Iterable<PromptCondition> get inlineOptions => _bound.where(
    (c) => c.id != condition?.id && c.type != ConditionType.variable,
  );

  String? selectedOption(PromptCondition c) {
    if (c.id == condition?.id) return option;
    if (_selected.containsKey(c.id)) return _selected[c.id];
    final initial = _defaults[c.id]?.value;
    if (c.type == ConditionType.toggle) {
      return initial == 'true' || initial == 'false' ? initial : null;
    }
    return c.options.any((o) => o.name == initial) ? initial : null;
  }

  void selectOption(PromptCondition c, String? value) =>
      _selected[c.id!] = value;

  List<PromptCondition> get variables {
    final item = active;
    if (item == null) return const [];
    final refs = _bound;
    return _variables.where((c) {
      if (refs.contains(c)) return true;
      if (c.variableName == null || c.variableName!.isEmpty) return false;
      final tag = '{{${c.variableName}}}';
      return item.content.contains(tag) ||
          (item.contentEnglish?.contains(tag) ?? false);
    }).toList();
  }

  Map<String, BranchChoice> _decisions() {
    final bound = _bound;
    if (bound.isEmpty) return branches;
    final states = <int, String>{};
    for (final c in bound) {
      if (c.type == ConditionType.variable) {
        final value = values[c.id];
        if (value != null) {
          states[c.id!] =
              value == PromptConditionPresetValue.customOptionKey
                  ? custom[c.id] ?? ''
                  : value;
        }
      } else if (selectedOption(c) case final value?) {
        states[c.id!] = value;
      }
    }
    final globals = cbsToggleVars(bound.toList(), states);
    return {
      ...branches,
      for (final entry in _current.entries)
        if (entry.value case final binding?)
          entry.key: switch (binding.evaluate(states, globals)) {
            true => BranchChoice.yes,
            false => BranchChoice.no,
            null => BranchChoice.keep,
          },
    };
  }

  /// Materialize a snapshot, never a foreign condition ID or live link.
  PromptItem? resolve() {
    final item = active;
    if (item == null) return null;
    final pair = _templates[item]!;
    final replacements = {
      for (final c in variables)
        if (c.variableName?.isNotEmpty ?? false)
          c.variableName!:
              values[c.id] == PromptConditionPresetValue.customOptionKey
                  ? custom[c.id] ?? ''
                  : values[c.id]!,
    };
    final choices = _decisions();
    String render(PromptInlineConditions template) {
      var text = template.resolve(choices);
      if (replacements.isNotEmpty) {
        text = text.replaceAllMapped(
          RegExp(r'{{([^{}]+)}}'),
          (m) => replacements[m[1]] ?? m[0]!,
        );
      }
      return item.role == PromptRole.user
          ? RisuSystemMessage.normalize(text)
          : text;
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
            .where((c) => c.type == ConditionType.variable)
            .toList();
    final index = PromptOptionIndex(conditions.values);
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
          index: index,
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
