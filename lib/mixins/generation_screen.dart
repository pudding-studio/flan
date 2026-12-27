import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/sound_notification_provider.dart';
import '../services/ai_requests.dart';
import '../services/generation_tasks.dart';
import '../widgets/common/request_controls.dart';

/// Screen subscriptions are removed on pop. Work and persistence stay active.
mixin GenerationScreen<T extends StatefulWidget> on State<T> {
  GenerationKey get generationKey;
  final _tasks = GenerationTasks.instance;
  GenerationTask? _shownFailure;
  GenerationTask? get generation => _tasks.current(generationKey);
  GenerationTask? get failedGeneration => _tasks.failed(generationKey);

  @override
  void initState() {
    super.initState();
    _tasks.observe(generationKey, _observe);
  }

  @override
  void dispose() {
    _tasks.detach(generationKey, _observe);
    super.dispose();
  }

  Future<void> runGeneration(
    String type,
    Future<void> Function(GenerationTask) work, {
    int? targetId,
    String? date,
  }) {
    final notifications = context.read<SoundNotificationProvider?>();
    return _tasks.run(
      GenerationTask(generationKey, type, targetId: targetId, date: date),
      work,
      notify: notifications?.notifyReply,
    );
  }

  void discardGeneration() {
    _tasks.discard(generationKey);
    _shownFailure = null;
  }

  Future<void> _observe(
    GenerationTask task,
    GenerationEvent event,
    Object? error,
  ) async {
    if (!mounted) return;
    setState(() {});
    if (event == GenerationEvent.saved) {
      await generationSaved(task);
    } else if (event == GenerationEvent.sent) {
      await messageSent(task);
    } else if (event == GenerationEvent.finished && error != null) {
      if (error is RequestCancelled) {
        showRequestError(context, error, '');
      } else {
        showGenerationFailure(error: error);
      }
      await generationFailed(task);
    } else if (event == GenerationEvent.finished) {
      await generationFinished(task);
    } else if (event == GenerationEvent.emotion) {
      emotionPicked(task);
    }
  }

  /// Also called after the first load, when drafts and messages can be read.
  void showGenerationFailure({Object? error}) {
    if (!mounted) return;
    final task = failedGeneration;
    if (task == null || _shownFailure == task) return;
    _shownFailure = task;
    final l = AppLocalizations.of(context);
    showRequestError(
      context,
      error ?? l.generationRetryHint,
      error == null ? l.generationRetryHint : generationError(task, error, l),
      retry: () {
        if (failedGeneration == task && generation == null) {
          retryGeneration(task);
        }
      },
    );
  }

  String generationError(GenerationTask task, Object error, AppLocalizations l);
  Future<void> generationSaved(GenerationTask task);
  Future<void> generationFailed(GenerationTask task) async {}
  Future<void> messageSent(GenerationTask task) async {}
  Future<void> generationFinished(GenerationTask task) async {}
  void emotionPicked(GenerationTask task) {}
  Future<void> retryGeneration(GenerationTask task);
}

class GenerationStop extends StatelessWidget {
  const GenerationStop(this.task, {super.key});
  final GenerationTask? task;

  @override
  Widget build(BuildContext context) {
    if (task?.canStop != true) return const SizedBox.shrink();
    return IconButton(
      tooltip: AppLocalizations.of(context).aiRequestStop,
      onPressed: task!.cancel,
      icon: const Icon(Icons.stop_circle_outlined),
    );
  }
}
