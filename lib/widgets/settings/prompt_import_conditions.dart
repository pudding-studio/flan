import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/prompt/prompt_condition.dart';
import '../../models/prompt/prompt_condition_preset_value.dart';
import '../../services/prompt_import_source.dart';
import '../../utils/prompt_inline_conditions.dart';

class PromptImportConditions extends StatelessWidget {
  final PromptImportRow row;
  final VoidCallback onChanged;
  const PromptImportConditions({
    super.key,
    required this.row,
    required this.onChanged,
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
        for (final variable in row.variables) _variable(l, variable),
        for (final key in row.expressions) ...[
          const SizedBox(height: 8),
          Text(
            '${l.promptCopyIf} · $key',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final choice in BranchChoice.values)
                ChoiceChip(
                  label: Text(switch (choice) {
                    BranchChoice.keep => l.promptCopyKeep,
                    BranchChoice.yes => l.promptCopyTrue,
                    BranchChoice.no => l.promptCopyFalse,
                  }),
                  selected: (row.branches[key] ?? BranchChoice.keep) == choice,
                  onSelected: (_) {
                    row.branches[key] = choice;
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _variable(AppLocalizations l, PromptCondition condition) {
    final id = condition.id!;
    final label =
        condition.name.isEmpty ? condition.variableName! : condition.name;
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
