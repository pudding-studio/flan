import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/prompt/auxiliary_catalog.dart';
import '../../../models/prompt/auxiliary_prompt.dart';
import '../../../models/prompt/shared_prompt.dart';
import '../../../services/auxiliary_prompt_service.dart';
import '../../../services/shared_prompt_service.dart';
import '../../../utils/common_dialog.dart';
import '../../settings/auxiliary_multi_prompt_edit_screen.dart';

class CommunityPromptPicker extends StatefulWidget {
  final int characterId;
  const CommunityPromptPicker({super.key, required this.characterId});

  @override
  State<CommunityPromptPicker> createState() => _CommunityPromptPickerState();
}

class _CommunityPromptPickerState extends State<CommunityPromptPicker> {
  final _service = AuxiliaryPromptService.instance;
  final _catalogs = <AuxiliaryPromptKey, AuxiliaryCatalog>{};
  List<SharedPrompt> _shared = [];
  bool _busy = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final catalogs = await Future.wait([
        for (final key in [
          AuxiliaryPromptKey.snsGenerate,
          AuxiliaryPromptKey.snsPostReplies,
          AuxiliaryPromptKey.snsCommentReplies,
        ])
          _service.catalog(key),
      ]);
      final shared = await SharedPromptService.all();
      if (!mounted) return;
      setState(() {
        _shared = shared;
        for (final c in catalogs) {
          _catalogs[c.base.key] = c;
        }
        _failed = false;
        _busy = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _select(AuxiliaryPromptKey key, int? value) async {
    if (value == null || _busy) return;
    final l = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final updated =
          value < -1
              ? await _service.assignShared(key, widget.characterId, -value - 1)
              : await _service.edit(key, (catalog) {
                catalog.assign(
                  value == -1 ? null : value,
                  characterId: widget.characterId,
                );
              });
      if (mounted) setState(() => _catalogs[key] = updated);
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l.auxSaveFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _manage() async {
    final l = AppLocalizations.of(context);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder:
            (_) => AuxiliaryMultiPromptEditScreen(
              title: l.auxPromptSnsTitle,
              tabs: MultiAuxTab.sns(l),
            ),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = true);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.auxSnsCharacter, style: Theme.of(context).textTheme.titleSmall),
        if (_busy) const LinearProgressIndicator(),
        if (_failed) TextButton(onPressed: _load, child: Text(l.commonRetry)),
        for (final tab in MultiAuxTab.sns(l))
          if (_catalogs[tab.key] case final catalog?) _picker(l, tab, catalog),
        TextButton.icon(
          key: const ValueKey('sns-edit-prompts'),
          onPressed: _busy ? null : _manage,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: Text(l.auxSnsManage),
        ),
      ],
    );
  }

  Widget _picker(
    AppLocalizations l,
    MultiAuxTab tab,
    AuxiliaryCatalog catalog,
  ) {
    final sharedNames = {for (final p in _shared) p.id: p.name};
    final linked = <int>{};
    String label(int id) {
      final name = catalog.named[id]?.name ?? l.auxBase;
      final ref = catalog.prompt(id).shared?.id;
      if (ref == null) return name;
      linked.add(ref);
      final shared = sharedNames[ref];
      return shared == null || shared == name ? name : '$name · $shared';
    }

    // Negative values represent unsaved choices in this dropdown only.
    final names = {
      -1: '${l.auxPresetInherit} · ${label(catalog.selected)}',
      0: label(0),
      for (final id in catalog.named.keys) id: label(id),
      for (final p in _shared)
        if (!linked.contains(p.id))
          -1 - p.id!: '${l.auxSharedPreset} · ${p.name}',
    };
    return InputDecorator(
      decoration: InputDecoration(
        labelText:
            tab.key == AuxiliaryPromptKey.snsGenerate
                ? l.auxSnsFeed
                : tab.label,
        isDense: true,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          key: ValueKey('sns-prompt-${tab.key.name}'),
          isDense: true,
          isExpanded: true,
          value: catalog.assignments[widget.characterId] ?? -1,
          items: [
            for (final entry in names.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(entry.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _busy ? null : (id) => _select(tab.key, id),
        ),
      ),
    );
  }
}
