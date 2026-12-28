import 'package:flutter/material.dart';

import '../../database/trash_store.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/common_dialog.dart';
import '../../utils/date_formatter.dart';
import '../../widgets/common/common_appbar.dart';
import '../../widgets/common/trash_actions.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<TrashItem> _items = [];
  bool _working = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _items = await TrashStore.list();
      _failed = false;
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _run(
    Future<void> Function() operation, {
    bool restore = false,
  }) async {
    if (_working || !mounted) return;
    setState(() => _working = true);
    final l = AppLocalizations.of(context);
    try {
      await operation();
      if (mounted && restore) {
        CommonDialog.showSnackBar(context: context, message: l.trashRestored);
      }
    } catch (error) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: trashError(l, error),
        );
      }
    } finally {
      await _load();
    }
  }

  Future<void> _delete([TrashItem? item]) async {
    if (_working) return;
    final l = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showConfirmation(
      context: context,
      title: item == null ? l.trashEmptyAction : l.trashRemove,
      content:
          item == null
              ? l.trashEmptyConfirm
              : '${item.title}\n\n${l.trashRemoveConfirm}',
      confirmText: l.trashRemove,
      isDestructive: true,
    );
    if (confirmed == true) {
      await _run(
        item == null ? TrashStore.empty : () => TrashStore.remove(item.id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final names = {for (final i in _items) i.id: i.title};
    return Scaffold(
      appBar: CommonAppBar(
        title: l.trashTitle,
        actions: [
          CommonAppBarIconButton(
            icon: Icons.delete_sweep_outlined,
            tooltip: l.trashEmptyAction,
            onPressed:
                _working || _failed || _items.isEmpty ? null : () => _delete(),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(l.trashHelp, style: theme.textTheme.bodyMedium),
            ),
            if (_working) const LinearProgressIndicator(),
            Expanded(
              child:
                  _failed
                      ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(l.trashError),
                            TextButton(
                              onPressed: _working ? null : _load,
                              child: Text(l.commonRetry),
                            ),
                          ],
                        ),
                      )
                      : _items.isEmpty
                      ? Center(child: Text(_working ? '' : l.trashEmpty))
                      : ListView.separated(
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final item = _items[i];
                          final parent = names[item.container];
                          final label = [
                            item.kind.label(l),
                            if (item.location.isNotEmpty) item.location,
                          ].join(' · ');
                          return Padding(
                            key: ValueKey('trash-${item.id}'),
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  item.title.trim().isEmpty
                                      ? l.trashNameFallback
                                      : item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${l.trashExpires} · ${DateFormatter.formatDateTime(item.expires)}',
                                  style: theme.textTheme.bodySmall,
                                ),
                                if (item.container != null)
                                  Text(
                                    [
                                      l.trashParent,
                                      if (parent != null) parent,
                                    ].join(' '),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Wrap(
                                    children: [
                                      TextButton(
                                        onPressed:
                                            _working
                                                ? null
                                                : () => _delete(item),
                                        style: TextButton.styleFrom(
                                          foregroundColor:
                                              theme.colorScheme.error,
                                        ),
                                        child: Text(l.trashRemove),
                                      ),
                                      TextButton.icon(
                                        icon: const Icon(
                                          Icons.restore,
                                          size: 19,
                                        ),
                                        onPressed:
                                            _working || item.container != null
                                                ? null
                                                : () => _run(
                                                  () => TrashStore.restore(
                                                    item.id,
                                                  ),
                                                  restore: true,
                                                ),
                                        label: Text(l.trashRestore),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
            ),
          ],
        ),
      ),
    );
  }
}
