part of 'auxiliary_prompt_editor.dart';

enum _PresetAction {
  history,
  share,
  load,
  generation,
  add,
  rename,
  delete,
  assign,
}

Future<String?> _presetName(
  BuildContext context,
  AuxiliaryCatalog catalog, {
  int? rename,
  String? suggested,
}) {
  final l = AppLocalizations.of(context);
  final form = GlobalKey<FormState>();
  var name = suggested ?? catalog.named[rename]?.name ?? '';
  return showDialog<String>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: Text(rename == null ? l.auxPresetSaveAs : l.auxPresetRename),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              initialValue: name,
              decoration: InputDecoration(labelText: l.promptPresetsNameHint),
              onChanged: (v) => name = v.trim(),
              validator:
                  (_) =>
                      name.isEmpty ||
                              catalog.named.entries.any(
                                (e) =>
                                    e.key != rename &&
                                    e.value.name.toLowerCase() ==
                                        name.toLowerCase(),
                              )
                          ? l.auxPresetNameError
                          : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(context, name);
              },
              child: Text(l.commonSave),
            ),
          ],
        ),
  );
}

Future<Map<int, int>?> _chooseAssignments(
  BuildContext context,
  AuxiliaryCatalog catalog,
) async {
  final characters = await DatabaseHelper.instance.readAllCharacters();
  if (!context.mounted) return null;
  final l = AppLocalizations.of(context);
  final selected = Map.of(catalog.assignments);
  return showDialog<Map<int, int>>(
    context: context,
    builder:
        (context) => StatefulBuilder(
          builder:
              (context, update) => AlertDialog(
                title: Text(l.auxPresetCharacters),
                content: SizedBox(
                  width: 420,
                  child:
                      characters.isEmpty
                          ? Text(l.auxPresetNoCharacter)
                          : ListView.builder(
                            shrinkWrap: true,
                            itemCount: characters.length + 1,
                            itemBuilder: (context, i) {
                              if (i == 0) {
                                return Text(l.auxPresetAssignmentHelp);
                              }
                              final c = characters[i - 1];
                              final id = c.id!;
                              return Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: DropdownButtonFormField<int>(
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    labelText: c.name,
                                  ),
                                  initialValue: selected[id] ?? -1,
                                  items: [
                                    DropdownMenuItem(
                                      value: -1,
                                      child: Text(
                                        l.auxPresetInherit,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 0,
                                      child: Text(
                                        l.auxBase,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    for (final e in catalog.named.entries)
                                      DropdownMenuItem(
                                        value: e.key,
                                        child: Text(
                                          e.value.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged:
                                      (v) => update(() {
                                        if (v == null || v < 0) {
                                          selected.remove(id);
                                        } else {
                                          selected[id] = v;
                                        }
                                      }),
                                ),
                              );
                            },
                          ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l.commonCancel),
                  ),
                  if (characters.isNotEmpty)
                    FilledButton(
                      onPressed: () => Navigator.pop(context, selected),
                      child: Text(l.commonSave),
                    ),
                ],
              ),
        ),
  );
}

class _PresetBar extends StatelessWidget {
  const _PresetBar({
    required this.catalog,
    required this.id,
    required this.onSelect,
    required this.onActivate,
    required this.onAction,
  });
  final AuxiliaryCatalog catalog;
  final int id;
  final ValueChanged<int?>? onSelect;
  final VoidCallback? onActivate;
  final ValueChanged<_PresetAction>? onAction;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final names = {
      0: l.auxBase,
      for (final e in catalog.named.entries) e.key: e.value.name,
    };
    return Row(
      children: [
        Expanded(
          child: DropdownButton<int>(
            key: const ValueKey('aux-preset'),
            value: id,
            isExpanded: true,
            items: [
              for (final e in names.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: onSelect,
          ),
        ),
        IconButton(
          tooltip: '${l.auxPresetSelect} · ${names[catalog.selected]}',
          onPressed: catalog.selected == id ? null : onActivate,
          icon: Icon(
            catalog.selected == id ? Icons.star : Icons.star_border,
            color:
                catalog.selected == id
                    ? Theme.of(context).colorScheme.primary
                    : null,
          ),
        ),
        PopupMenuButton<_PresetAction>(
          tooltip: l.auxPreset,
          enabled: onAction != null,
          onSelected: onAction,
          icon: const Icon(Icons.tune),
          itemBuilder:
              (_) => [
                PopupMenuItem(
                  value: _PresetAction.generation,
                  child: Text(l.auxPresetGeneration),
                ),
                PopupMenuItem(
                  value: _PresetAction.add,
                  child: Text(l.auxPresetSaveAs),
                ),
                if (catalog.base.key.supportsCharacter)
                  PopupMenuItem(
                    value: _PresetAction.assign,
                    child: Text(l.auxPresetCharacters),
                  ),
                PopupMenuItem(
                  value: _PresetAction.history,
                  child: Text(l.auxHistory),
                ),
                PopupMenuItem(
                  value: _PresetAction.share,
                  child: Text(l.auxPresetExport),
                ),
                PopupMenuItem(
                  value: _PresetAction.load,
                  child: Text(l.auxPresetImport),
                ),
                if (id != 0) ...[
                  PopupMenuItem(
                    value: _PresetAction.rename,
                    child: Text(l.auxPresetRename),
                  ),
                  PopupMenuItem(
                    value: _PresetAction.delete,
                    child: Text(l.commonDelete),
                  ),
                ],
              ],
        ),
      ],
    );
  }
}

Future<AuxiliaryGeneration?> _editGeneration(
  BuildContext context,
  AuxiliaryGeneration current,
) async {
  final custom = await CustomModelRepository.loadAll();
  final providers = await CustomProviderRepository.loadAll();
  if (!context.mounted) return null;
  final l = AppLocalizations.of(context);
  var model = current.modelId ?? '';
  final providerNames = {
    for (final provider in providers) provider.id: provider.name,
  };
  final models = <String, ({String name, String? provider})>{
    '': (name: l.auxPresetInherited, provider: null),
    for (final m in UnifiedModel.allBuiltIn())
      m.id: (name: m.displayName, provider: m.provider.displayName),
    for (final m in custom)
      if (UnifiedModel.find('custom:${m.id}', custom, providers)
          case final value?)
        value.id: (
          name: value.displayName,
          provider: providerNames[m.providerId] ?? l.modelPresetCustom,
        ),
  };
  models.putIfAbsent(model, () => (name: model, provider: l.auxPreviewMissing));
  var advanced = PromptParameters(
    topP: current.topP,
    topK: current.topK,
    presencePenalty: current.presencePenalty,
    frequencyPenalty: current.frequencyPenalty,
  );
  var temp = current.temperature?.toString() ?? '';
  var limit = current.maxOutputTokens?.toString() ?? '';
  String? error;
  return showDialog<AuxiliaryGeneration>(
    context: context,
    builder:
        (context) => StatefulBuilder(
          builder:
              (context, update) => AlertDialog(
                title: Text(l.auxPresetGeneration),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: model,
                        isExpanded: true,
                        isDense: false,
                        itemHeight: null,
                        decoration: InputDecoration(
                          labelText: l.auxPresetModel,
                        ),
                        items: [
                          for (final m in models.entries)
                            DropdownMenuItem(
                              value: m.key,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    m.value.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (m.value.provider case final label?)
                                    Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                        ],
                        onChanged: (v) => model = v ?? '',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        initialValue: temp,
                        onChanged: (v) => temp = v.trim(),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: l.auxPresetTemperature,
                          hintText: l.auxPresetInherited,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        initialValue: limit,
                        onChanged: (v) => limit = v.trim(),
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: l.auxPresetLimit,
                          hintText: l.auxPresetInherited,
                        ),
                      ),
                      ExpansionTile(
                        key: const ValueKey('aux-parameters'),
                        tilePadding: EdgeInsets.zero,
                        title: Text(l.autoSummaryTabParameters),
                        children: [
                          PromptParametersEditor(
                            showTemperature: false,
                            parameters: advanced,
                            onChanged:
                                (value) => update(() => advanced = value),
                          ),
                        ],
                      ),
                      if (error != null)
                        Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l.commonCancel),
                  ),
                  FilledButton(
                    onPressed: () {
                      try {
                        Navigator.pop(
                          context,
                          AuxiliaryGeneration.fromJson({
                            ...advanced.toJson(),
                            if (model.isNotEmpty) 'model': model,
                            if (temp.isNotEmpty)
                              'temperature': double.parse(temp),
                            if (limit.isNotEmpty)
                              'maxOutputTokens': int.parse(limit, radix: 10),
                          }),
                        );
                      } on FormatException {
                        update(() => error = l.auxPresetInvalid);
                      }
                    },
                    child: Text(l.commonConfirm),
                  ),
                ],
              ),
        ),
  );
}
