import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../../utils/common_dialog.dart';
import '../../utils/date_formatter.dart';

class AuxiliaryHistoryScreen extends StatefulWidget {
  const AuxiliaryHistoryScreen({
    super.key,
    required this.current,
    required this.builtin,
    required this.versions,
    this.sharedNames = const {},
  });
  final Map<int, String> sharedNames;
  final AuxiliaryPrompt current;
  final AuxiliaryPrompt builtin;
  final List<AuxiliaryPrompt> versions;

  @override
  State<AuxiliaryHistoryScreen> createState() => _HistoryState();
}

class _HistoryState extends State<AuxiliaryHistoryScreen> {
  late int _index = widget.versions.isEmpty ? -1 : 0;

  Future<void> _restore(AuxiliaryPrompt from) async {
    final l = AppLocalizations.of(context);
    final ok = await CommonDialog.showConfirmation(
      context: context,
      title: l.auxRestore,
      content: l.auxRestoreConfirm,
      confirmText: l.auxRestore,
    );
    if (ok == true && mounted) Navigator.pop(context, from);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final versions = widget.versions;
    final names = {
      -1: l.auxBuiltin,
      for (final (i, v) in versions.indexed)
        i: '#${versions.length - i} · ${DateFormatter.formatDateTime(v.updatedAt.toLocal())}',
    };
    final selected = _index == -1 ? widget.builtin : versions[_index];
    final draft = widget.current;
    final changes = <({String label, String previous, String current})>[];
    void compare(String label, String? previous, String? current) {
      if (previous == current) return;
      changes.add((
        label: label,
        previous: previous ?? l.auxPresetInherited,
        current: current ?? l.auxPresetInherited,
      ));
    }

    compare(
      l.auxPresetModel,
      selected.generation.modelId,
      draft.generation.modelId,
    );
    compare(
      l.auxPresetTemperature,
      selected.generation.temperature?.toString(),
      draft.generation.temperature?.toString(),
    );
    compare(
      l.auxPresetLimit,
      selected.generation.maxOutputTokens?.toString(),
      draft.generation.maxOutputTokens?.toString(),
    );
    compare(
      'Top P',
      selected.generation.topP?.toString(),
      draft.generation.topP?.toString(),
    );
    compare(
      'Top K',
      selected.generation.topK?.toString(),
      draft.generation.topK?.toString(),
    );
    compare(
      l.autoSummaryPresencePenalty,
      selected.generation.presencePenalty?.toString(),
      draft.generation.presencePenalty?.toString(),
    );
    compare(
      l.autoSummaryFrequencyPenalty,
      selected.generation.frequencyPenalty?.toString(),
      draft.generation.frequencyPenalty?.toString(),
    );
    String? sharedName(int? id) =>
        id == null ? null : widget.sharedNames[id] ?? l.auxSharedMissing;
    compare(
      l.auxSharedPreset,
      sharedName(selected.shared?.id),
      sharedName(draft.shared?.id),
    );
    compare(
      '${l.auxSharedFormat} · ${l.auxLanguageNative}',
      selected.shared?.native,
      draft.shared?.native,
    );
    compare(
      '${l.auxSharedFormat} · ${l.auxLanguageEnglish}',
      selected.shared?.english,
      draft.shared?.english,
    );
    compare(
      l.auxUseEnglish,
      selected.useEnglish ? l.auxLanguageEnglish : l.auxLanguageNative,
      draft.useEnglish ? l.auxLanguageEnglish : l.auxLanguageNative,
    );
    final before = selected.messages;
    final after = draft.messages;
    for (var i = 0; i < before.length || i < after.length; i++) {
      final a = before.elementAtOrNull(i);
      final b = after.elementAtOrNull(i);
      final number = '#${i + 1}';
      compare(
        number,
        a?.role.label ?? l.auxVersionRemoved,
        b?.role.label ?? l.auxVersionRemoved,
      );
      compare(
        '$number · ${l.auxLanguageNative}',
        a?.contentNative ?? '',
        b?.contentNative ?? '',
      );
      compare(
        '$number · ${l.auxLanguageEnglish}',
        a?.contentEnglish ?? '',
        b?.contentEnglish ?? '',
      );
    }
    final theme = Theme.of(context);
    Widget block(String label, String value, Color color) => Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: color, width: 3)),
        color: color.withValues(alpha: 0.06),
      ),
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          SelectableText(value.isEmpty ? '-' : value),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.auxHistory)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(l.auxHistoryHint),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: _index,
                decoration: InputDecoration(labelText: l.auxRevision),
                items: [
                  for (final e in names.entries)
                    DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _index = v);
                },
              ),
            ),
            Expanded(
              child:
                  changes.isEmpty
                      ? Center(child: Text(l.auxNoDifference))
                      : ListView.builder(
                        key: ValueKey(_index),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: changes.length,
                        itemBuilder: (context, i) {
                          final c = changes[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  c.label,
                                  style: theme.textTheme.titleSmall,
                                ),
                                block(
                                  names[_index]!,
                                  c.previous,
                                  theme.colorScheme.secondary,
                                ),
                                block(
                                  l.auxCurrent,
                                  c.current,
                                  theme.colorScheme.primary,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                icon: const Icon(Icons.restore),
                onPressed: changes.isEmpty ? null : () => _restore(selected),
                label: Text(l.auxRestore),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
