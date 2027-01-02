import 'package:flutter/material.dart';
import '../../../database/database_helper.dart';
import '../../../database/module_library.dart';
import '../../../l10n/app_localizations.dart';
import '../../../utils/common_dialog.dart';
import '../../../utils/file_transfer.dart';
import '../../../utils/risu_display.dart';
import '../../../widgets/common/common_button.dart';
import '../../../widgets/common/common_expandable_list_item.dart';
import '../../../widgets/common/common_filter_chip.dart';

class ModulePanel extends StatefulWidget {
  final int room;
  final DatabaseHelper db;
  final VoidCallback? onChanged;
  const ModulePanel({
    super.key,
    required this.room,
    required this.db,
    this.onChanged,
  });
  @override
  State<ModulePanel> createState() => _ModulePanelState();
}

class _ModulePanelState extends State<ModulePanel> {
  Map<int, String> _names = {};
  List<int> _selected = [];
  bool _busy = true;
  @override
  void initState() {
    super.initState();
    _update(null);
  }

  Future<void> _update(Future<bool> Function(ModuleLibrary)? change) async {
    if (change != null && _busy) return;
    if (!_busy) setState(() => _busy = true);
    try {
      final db = ModuleLibrary(await widget.db.database);
      if (!mounted) return;
      final changed = change != null && await change(db);
      final names = await db.names();
      final selected = await db.selected(widget.room);
      if (!mounted) return;
      _names = names;
      _selected = selected.where(names.containsKey).toList();
      if (changed) widget.onChanged?.call();
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(
            context,
          ).characterImportFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _import(ModuleLibrary db) async {
    final l10n = AppLocalizations.of(context);
    final file = await FileTransfer.pick();
    if (file == null || !mounted) return false;
    final module = await ExternalModule.read(file.name, file.bytes);
    if (!mounted) return false;
    final approved =
        module.usesRules &&
        await CommonDialog.showConfirmation(
              context: context,
              title: l10n.compatRegexTitle,
              content: l10n.compatRegexNote,
            ) ==
            true;
    if (!mounted) return false;
    final id = await db.add(module, allowRules: approved);
    await db.select(widget.room, [..._selected, id]);
    if (mounted &&
        RisuDisplay.hasUnsupportedEffects(module.data['triggerscript'])) {
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.compatSkippedRules,
      );
    }
    return true;
  }

  void _select(List<int> order) => _update((db) async {
    await db.select(widget.room, order);
    return true;
  });
  void _move(int i, int by) {
    final next = List.of(_selected);
    final id = next.removeAt(i);
    next.insert(i + by, id);
    _select(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CommonExpandableListItem(
      titleIcon: const Icon(Icons.extension_outlined),
      title: l10n.compatModules,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.compatModuleNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          for (final id in {..._selected, ..._names.keys}) _row(id, l10n),
          CommonButton.outlined(
            icon: Icons.file_download_outlined,
            size: CommonButtonSize.small,
            label: l10n.compatAddModule,
            onPressed: _busy ? null : () => _update(_import),
          ),
        ],
      ),
    );
  }

  Widget _row(int id, AppLocalizations l10n) {
    final i = _selected.indexOf(id);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        CommonFilterChip(
          label: _names[id]!,
          selected: i >= 0,
          onSelected:
              _busy
                  ? null
                  : (enabled) {
                    _select(
                      enabled
                          ? [..._selected, id]
                          : (List.of(_selected)..remove(id)),
                    );
                  },
        ),
        if (i > 0)
          IconButton(
            tooltip: l10n.auxMoveUp,
            icon: const Icon(Icons.arrow_upward),
            onPressed: _busy ? null : () => _move(i, -1),
          ),
        if (i >= 0 && i < _selected.length - 1)
          IconButton(
            tooltip: l10n.auxMoveDown,
            icon: const Icon(Icons.arrow_downward),
            onPressed: _busy ? null : () => _move(i, 1),
          ),
        IconButton(
          tooltip: l10n.commonDelete,
          icon: const Icon(Icons.delete_outline),
          onPressed:
              _busy
                  ? null
                  : () => _update((db) async {
                    final confirmed = await CommonDialog.showConfirmation(
                      context: context,
                      title: _names[id]!,
                      content: l10n.compatModuleRemove,
                      isDestructive: true,
                      confirmText: l10n.commonDelete,
                    );
                    if (confirmed != true) return false;
                    await db.delete(id);
                    return true;
                  }),
        ),
      ],
    );
  }
}
