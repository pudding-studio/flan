import 'package:flutter/material.dart';

import '../../database/trash_store.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/common_dialog.dart';

export '../../database/trash_store.dart' show TrashKind;

extension TrashLabel on TrashKind {
  String label(AppLocalizations l) => switch (this) {
    TrashKind.character => l.navCharacter,
    TrashKind.room => l.searchRoom,
    TrashKind.message => l.statisticsMessages,
    TrashKind.post => l.searchPost,
    TrashKind.comment => l.searchComment,
    TrashKind.article => l.auxPromptNewsTitle,
    TrashKind.diary => l.auxPromptDiaryTitle,
  };
}

String trashError(AppLocalizations l, Object error) => switch (error) {
  TrashBusy() => l.trashBusy,
  TrashParentMissing() => l.trashParent,
  _ => l.trashError,
};

Future<bool> moveToTrash(
  BuildContext context,
  TrashKind kind,
  Iterable<int> ids, {
  String? name,
}) async {
  if (!context.mounted) return false;
  final l = AppLocalizations.of(context);
  final selection = ids.toList();
  final label = [
    kind.label(l),
    if (selection.length > 1)
      l.chatSelectedCount(selection.length)
    else if (name != null && name.trim().isNotEmpty)
      name,
  ].join(' · ');
  final move = await CommonDialog.showConfirmation(
    context: context,
    title: l.trashMove,
    content: '$label\n\n${l.trashMoveHelp}',
    confirmText: l.trashMove,
    isDestructive: true,
  );
  if (move != true || !context.mounted) return false;
  try {
    await TrashStore.move(kind, selection);
  } catch (e) {
    if (context.mounted) {
      CommonDialog.showSnackBar(context: context, message: trashError(l, e));
    }
    return false;
  }
  if (context.mounted) {
    CommonDialog.showSnackBar(context: context, message: l.trashMoved);
  }
  return true;
}
