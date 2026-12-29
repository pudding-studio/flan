import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/prompt/prompt_condition.dart';
import '../../models/prompt/prompt_condition_preset_value.dart';
import '../../services/prompt_import_source.dart';
import '../../utils/prompt_inline_conditions.dart';

class PromptImportConditions extends StatelessWidget {
  final PromptImportRow row;
  final VoidCallback onChanged;
  final bool english;
  const PromptImportConditions({
    super.key,
    required this.row,
    required this.onChanged,
    this.english = false,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (row.condition case final condition?)
          _dropdown<String>(
            title:
                condition.name.isEmpty
                    ? l.promptItemsConditionSelect
                    : condition.name,
            value: row.option,
            options: {
              for (final option in condition.options) option.name: option.name,
              for (final v in row.variants)
                v.conditionValue!: v.conditionValue!,
              if (condition.type == ConditionType.toggle) ...{
                'true': l.promptItemsConditionEnabled,
                'false': l.promptItemsConditionDisabled,
              },
            },
            onChanged: (value) {
              row.option = value;
              onChanged();
            },
          ),
        for (final option in row.inlineOptions) _options(context, option),
        for (final variable in row.variables) _variable(l, variable),
        for (final key in row.manualExpressions) _manual(context, key),
      ],
    );
  }

  static String _name(AppLocalizations l, PromptCondition c) =>
      c.name.isNotEmpty
          ? c.name
          : c.variableName ?? l.promptItemsConditionNoName;

  static Map<String, String> _labels(AppLocalizations l, PromptCondition c) => {
    if (c.type == ConditionType.toggle) ...{
      'true': l.promptItemsConditionEnabled,
      'false': l.promptItemsConditionDisabled,
    } else
      for (final o in c.options) o.name: o.name,
  };

  static String? pendingSummary(
    AppLocalizations l,
    PromptImportRow row, {
    required bool included,
  }) {
    final pending = row.inlineOptions.where(
      (c) => row.selectedOption(c) == null,
    );
    if (pending.isEmpty) return null;
    if (included) return l.promptCopyExpand;
    return pending
        .map((c) {
          final options = _labels(l, c).values.join(' / ');
          return '${_name(l, c)} · $options';
        })
        .join('\n');
  }

  Widget _options(BuildContext context, PromptCondition condition) {
    final l = AppLocalizations.of(context);
    final name = _name(l, condition);
    final options = <String?, String>{
      ..._labels(l, condition),
      null: l.promptCopyKeep,
    };
    final value = row.selectedOption(condition);
    void select(String? v) {
      row.selectOption(condition, v);
      onChanged();
    }

    if (options.length > 7) {
      // With no preset, open the menu at the beginning of the option list.
      final keys = [null, ...options.keys.whereType<String>()];
      return _dropdown<int>(
        title: name,
        value: keys.indexOf(value),
        options: {for (final (i, k) in keys.indexed) i: options[k]!},
        onChanged: (i) => select(keys[i]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: 8,
            children: [
              for (final e in options.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: e.key == value,
                  onSelected: (_) => select(e.key),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _manual(BuildContext context, String key) {
    final l = AppLocalizations.of(context);
    final (yes, no) = row.samples(key, english: english);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.promptCopyFragment,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Tooltip(
                message: '${l.promptCopyIf} · $key',
                triggerMode: TooltipTriggerMode.tap,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.info_outline, size: 18),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final choice in BranchChoice.values)
                ChoiceChip(
                  label:
                      choice == BranchChoice.keep
                          ? Text(l.promptCopyKeep)
                          : _sample(
                            l,
                            choice == BranchChoice.yes ? yes : no,
                            choice,
                          ),
                  selected: (row.branches[key] ?? BranchChoice.keep) == choice,
                  onSelected: (_) {
                    row.branches[key] = choice;
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sample(AppLocalizations l, String text, BranchChoice choice) {
    if (text.isEmpty) return Text(l.promptCopyOmit);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(choice == BranchChoice.yes ? l.promptCopyTrue : l.promptCopyFalse),
        const SizedBox(width: 6),
        Flexible(
          child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  Widget _variable(AppLocalizations l, PromptCondition condition) {
    final id = condition.id!;
    final label = _name(l, condition);
    final value = row.values[id];
    const custom = PromptConditionPresetValue.customOptionKey;
    return Column(
      children: [
        _dropdown<String>(
          title: label,
          value: value,
          options: {
            for (final option in condition.options) option.name: option.name,
            if (value != null) value: value,
            custom: l.promptPresetsCustomLabel,
          },
          onChanged: (v) {
            row.values[id] = v;
            onChanged();
          },
        ),
        if (value == custom)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextFormField(
              key: ValueKey(id),
              initialValue: row.custom[id],
              decoration: InputDecoration(
                labelText: l.promptPresetsCustomInputLabel,
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) {
                row.custom[id] = v;
                onChanged();
              },
            ),
          ),
      ],
    );
  }

  Widget _dropdown<T>({
    required String title,
    required T? value,
    required Map<T, String> options,
    required ValueChanged<T> onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: title,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          isDense: true,
          value: value,
          hint: Text(title),
          items: [
            for (final e in options.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    ),
  );
}
