import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../services/ai_requests.dart';
import '../services/generation_tasks.dart';
import '../services/play_updates.dart';

/// The home notice can be dismissed. The settings row remains available.
class PlayUpdateNotice extends StatelessWidget {
  const PlayUpdateNotice({super.key, this.inSettings = false});

  final bool inSettings;

  @override
  Widget build(BuildContext context) {
    final updates = context.watch<PlayUpdates?>();
    if (updates == null || (!inSettings && !updates.showNotice)) {
      return const SizedBox.shrink();
    }
    if (updates.status != PlayUpdateStatus.downloaded) {
      return _notice(context, updates);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        GenerationTasks.instance,
        AiRequests.instance,
      ]),
      builder: (context, _) => _notice(context, updates),
    );
  }

  Widget _notice(BuildContext context, PlayUpdates updates) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final message = switch (updates.status) {
      PlayUpdateStatus.checking => l.playUpdateChecking,
      PlayUpdateStatus.unavailable => l.playUpdateUnavailable,
      PlayUpdateStatus.current => l.playUpdateCurrent,
      PlayUpdateStatus.available => l.playUpdateAvailable,
      PlayUpdateStatus.downloading => l.playUpdateDownloading,
      PlayUpdateStatus.downloaded =>
        updates.generating ? l.playUpdateBusy : l.playUpdateReady,
      PlayUpdateStatus.installing => l.playUpdateInstalling,
      PlayUpdateStatus.failed => l.playUpdateFailed,
    };
    return Material(
      color:
          inSettings ? Colors.transparent : theme.colorScheme.primaryContainer,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4),
          child: Row(
            children: [
              if (inSettings) ...[
                const Icon(Icons.system_update),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color:
                        inSettings
                            ? null
                            : theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (updates.status == PlayUpdateStatus.available)
                FilledButton(
                  onPressed: updates.pending ? null : updates.download,
                  child: Text(l.playUpdateDownload),
                )
              else if (updates.status == PlayUpdateStatus.downloaded)
                FilledButton(
                  onPressed:
                      updates.pending || updates.generating
                          ? null
                          : updates.restart,
                  child: Text(l.playUpdateRestart),
                )
              else if (updates.pending ||
                  updates.status == PlayUpdateStatus.downloading ||
                  updates.status == PlayUpdateStatus.installing)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                IconButton(
                  tooltip: l.playUpdateCheck,
                  onPressed: updates.check,
                  icon: const Icon(Icons.refresh),
                ),
              if (!inSettings)
                IconButton(
                  tooltip: l.playUpdateLater,
                  onPressed: updates.later,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
