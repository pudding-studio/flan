import 'package:flutter/material.dart';

import '../../database/database_helper.dart';
import '../../l10n/app_localizations.dart';
import '../../models/chat/request_usage.dart';
import '../../services/ai_requests.dart';
import '../../services/generation_tasks.dart';

class AiRequestsScreen extends StatefulWidget {
  const AiRequestsScreen({super.key});
  @override
  State<AiRequestsScreen> createState() => _RequestsState();
}

class _RequestsState extends State<AiRequestsScreen> {
  final _requests = AiRequests.instance;
  final _tasks = GenerationTasks.instance;
  late Future<List<RequestUsage>> _usage;

  @override
  void initState() {
    super.initState();
    _usage = DatabaseHelper.instance.requestUsage();
    _requests.addListener(_refresh);
    _tasks.addListener(_progress);
  }

  void _progress() {
    if (mounted) setState(() {});
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _usage = DatabaseHelper.instance.requestUsage();
      });
    }
  }

  @override
  void dispose() {
    _requests.removeListener(_refresh);
    _tasks.removeListener(_progress);
    super.dispose();
  }

  String _feature(String type, AppLocalizations l) => switch (type) {
    'ai' => l.chatTitle,
    'community' => '${l.auxPromptSnsTitle} · ${l.auxTabSnsGenerate}',
    'sns_post_replies' => '${l.auxPromptSnsTitle} · ${l.auxTabSnsPostReplies}',
    'sns_comment_replies' =>
      '${l.auxPromptSnsTitle} · ${l.auxTabSnsCommentReplies}',
    'news' => '${l.auxPromptNewsTitle} · ${l.auxTabNewsGenerate}',
    'news_event' => '${l.auxPromptNewsTitle} · ${l.auxTabNewsEventGenerate}',
    'diary' => l.auxPromptDiaryTitle,
    'auto_summary' => l.autoSummaryTitle,
    'agent_summary' => l.auxPromptAgentSummaryTitle,
    'agent' => 'Flan Agent',
    'emotion' => l.emotionImageTitle,
    'prompt_translation' => l.auxPromptChatTranslationTitle,
    'aux_preview' => l.auxPreview,
    _ => type,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final running = _requests.active;
    // Network requests already have a row. Keep the same operation visible
    // while assembling the prompt, moving between articles, and saving.
    final between = _tasks.active.where(
      (task) =>
          task.request == null && task.phase != GenerationPhase.summarizing,
    );
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 10),
          Flexible(child: Text(value, textAlign: TextAlign.end)),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(l.aiRequests),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
            tooltip:
                MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l.aiRequestsRunning, style: theme.textTheme.titleMedium),
            if (running.isEmpty && between.isEmpty)
              Text(l.aiRequestsEmpty)
            else ...[
              Text(l.aiRequestStopNote, style: theme.textTheme.bodySmall),
              for (final task in between)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_feature(task.type, l)),
                  subtitle: Text(
                    [
                      '${l.logDetailChatRoomId} ${task.room}',
                      if (task.date != null) task.date!,
                      task.phase == GenerationPhase.saving
                          ? l.generationSaving
                          : l.generationPreparing,
                    ].join(' · '),
                  ),
                  trailing:
                      task.canStop
                          ? IconButton(
                            tooltip: l.aiRequestStop,
                            onPressed: task.cancel,
                            icon: const Icon(Icons.stop_circle_outlined),
                          )
                          : null,
                ),
              for (final request in running)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_feature(request.type, l)),
                  subtitle: Text(
                    [
                      if (request.roomId != null)
                        '${l.logDetailChatRoomId} ${request.roomId}',
                      request.model,
                      request.started.toLocal().toString().split('.').first,
                      if (request.retry > 0) l.chatRoomRetrying(request.retry),
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    tooltip: l.aiRequestStop,
                    onPressed: request.cancel,
                    icon: const Icon(Icons.stop_circle_outlined),
                  ),
                ),
            ],
            const Divider(height: 32),
            Text(l.aiRequestsUsage, style: theme.textTheme.titleMedium),
            Text(l.aiRequestsNote, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            FutureBuilder<List<RequestUsage>>(
              future: _usage,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: _refresh,
                    child: Text(l.commonRetry),
                  );
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                if (snapshot.data!.isEmpty) return Text(l.statisticsNoData);
                return Column(
                  children: [
                    for (final row in snapshot.data!)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                _feature(row.type, l),
                                style: theme.textTheme.titleSmall,
                              ),
                              line(l.aiRequestsCount, row.count.toString()),
                              if (row.failures > 0)
                                line(
                                  l.aiRequestFailures,
                                  row.failures.toString(),
                                ),
                              line(
                                l.chatRoomStatInputTokens,
                                row.input?.toString() ?? '-',
                              ),
                              line(
                                l.chatRoomStatOutputTokens,
                                row.output?.toString() ?? '-',
                              ),
                              line(
                                l.aiRequestsMean,
                                '${row.meanMs.round()} ms',
                              ),
                              line(
                                l.statisticsCost,
                                row.cost == null
                                    ? '-'
                                    : '\$${row.cost!.toStringAsFixed(6)}',
                              ),
                              if (row.partial)
                                Text(
                                  l.aiRequestsPartial,
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
