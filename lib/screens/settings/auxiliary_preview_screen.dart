import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../database/database_helper.dart';
import '../../l10n/app_localizations.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../../providers/localization_provider.dart';
import '../../providers/tokenizer_provider.dart';
import '../../services/agent/agent_service.dart';
import '../../services/agent_summary_service.dart';
import '../../services/ai_service.dart';
import '../../services/ai_requests.dart';
import '../../widgets/common/request_controls.dart';
import '../../services/auxiliary_delivery.dart';
import '../../services/auxiliary_prompt_service.dart';
import '../../services/format_converter.dart';
import '../../utils/token_counter.dart';

class AuxiliaryPreviewScreen extends StatefulWidget {
  const AuxiliaryPreviewScreen({super.key, required this.prompt});
  final AuxiliaryPrompt prompt;

  @override
  State<AuxiliaryPreviewScreen> createState() => _PreviewState();
}

class _PreviewState extends State<AuxiliaryPreviewScreen> {
  late final _delivery = AuxiliaryDelivery.resolve(widget.prompt);
  final _ai = AiService();
  final _scroll = ScrollController();
  late final Map<String, String> _variables;
  String _mood = '';
  String _input = '';
  bool _running = false;
  String? _result;
  late final _sns = const {
    AuxiliaryPromptKey.snsGenerate,
    AuxiliaryPromptKey.snsCommentReplies,
    AuxiliaryPromptKey.snsPostReplies,
  }.contains(widget.prompt.key);

  @override
  void initState() {
    super.initState();
    final key = widget.prompt.key;
    _variables = {
      if (key != AuxiliaryPromptKey.agentSummary &&
          key != AuxiliaryPromptKey.chatTranslation)
        'output_language':
            context.read<LocalizationProvider?>()?.effectiveAiLanguageName ??
            LocalizationProvider.aiLanguageName(
              WidgetsBinding.instance.platformDispatcher.locale.languageCode,
            ),
      if (_sns) ...{'user': 'User', 'char': 'Character'},
      if (key == AuxiliaryPromptKey.flanAgentSystem)
        'tools': AgentService(DatabaseHelper.instance).toolDescriptions,
    };
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run(
    AuxiliaryDelivery delivery,
    AuxiliaryPromptRequest request,
  ) async {
    if (_running || _input.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final l = AppLocalizations.of(context);
    setState(() {
      _running = true;
      _result = null;
    });
    try {
      final response = await _ai.sendMessage(
        systemPrompt: request.systemPrompt,
        contents: request.withUser(_input),
        model: delivery.model,
        promptParameters: delivery.parameters,
        logType: 'aux_preview',
      );
      _result = response.text;
    } on RequestCancelled {
      _result = l.aiRequestStopped;
    } catch (_) {
      _result = l.auxPreviewFailed;
    } finally {
      if (mounted) {
        setState(() => _running = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    }
  }

  Widget _field(
    String label,
    String value,
    ValueChanged<String> update, {
    bool multiline = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      key: ValueKey(label),
      initialValue: value,
      enabled: !_running,
      maxLines: multiline ? 6 : 1,
      minLines: multiline ? 2 : 1,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
      ),
      onChanged:
          (v) => setState(() {
            update(v);
            _result = null;
          }),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokenizer = context.watch<TokenizerProvider?>()?.selectedTokenizer;
    final warnings = <String>{};
    if (widget.prompt.useEnglish) {
      for (final (i, m) in widget.prompt.messages.indexed) {
        if (m.contentEnglish.trim().isEmpty &&
            m.contentNative.trim().isNotEmpty) {
          warnings.add('#${i + 1} · ${l.auxPreviewNative}');
        }
      }
    }
    final request = AuxiliaryPromptRequest.fromPrompt(
      widget.prompt,
      variables: _variables,
      suffix: _mood.isEmpty ? '' : '\n- Community mood: $_mood',
      fallback:
          widget.prompt.key == AuxiliaryPromptKey.agentSummary
              ? AgentSummaryService.fallbackExtractionPrompt
              : '',
      onBlank: (i) => warnings.add('#$i · ${l.auxPreviewBlank}'),
      onUnresolved: (name) => warnings.add('${l.auxPreviewUnknown} · $name'),
    );
    final turns = FormatConverter.toOpenAIMessages(
      request.systemPrompt,
      request.withUser(_input),
    );
    final counts = [
      for (final t in turns)
        TokenCounter.estimateTokenCount(t['content'], tokenizer: tokenizer),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(l.auxPreview),
        actions: [RequestStop(owner: _ai)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.auxPreviewHelp),
              for (final entry in _variables.entries)
                if (entry.key != 'tools')
                  _field(
                    '{{${entry.key}}}',
                    entry.value,
                    (v) => _variables[entry.key] = v,
                  ),
              if (_sns) _field(l.auxPreviewMood, _mood, (v) => _mood = v),
              _field(
                l.auxPreviewInput,
                _input,
                (v) => _input = v,
                multiline: true,
              ),
              const SizedBox(height: 16),
              for (final warning in warnings)
                Text(warning, style: TextStyle(color: theme.colorScheme.error)),
              Text(
                '${l.auxPreviewTokens} ${counts.fold<int>(0, (a, b) => a + b)}',
                style: theme.textTheme.titleMedium,
              ),
              for (final (i, t) in turns.indexed)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + 1} · ${AuxiliaryPromptRole.parse(t['role']).label} · ${l.auxPreviewTokens} ${counts[i]}',
                          style: theme.textTheme.titleSmall,
                        ),
                        SelectableText(t['content']),
                      ],
                    ),
                  ),
                ),
              FutureBuilder<AuxiliaryDelivery>(
                future: _delivery,
                builder: (context, snapshot) {
                  final delivery = snapshot.data;
                  if (delivery == null) {
                    return snapshot.hasError
                        ? Text(l.auxPreviewMissing)
                        : const LinearProgressIndicator();
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        [
                          delivery.model.displayName,
                          delivery.model.isCustom
                              ? l.modelPresetCustom
                              : delivery.model.provider.displayName,
                          if (delivery.parameters?.temperature case final t?)
                            'T=$t',
                          if (delivery.parameters?.topP case final p?)
                            'Top P $p',
                          if (delivery.parameters?.topK case final k?)
                            'Top K $k',
                          if (delivery.parameters?.presencePenalty
                              case final p?)
                            '${l.autoSummaryPresencePenalty} $p',
                          if (delivery.parameters?.frequencyPenalty
                              case final f?)
                            '${l.autoSummaryFrequencyPenalty} $f',
                          if (delivery.parameters?.maxOutputTokens
                              case final limit?)
                            '${l.auxPresetLimit} $limit',
                        ].join(' · '),
                      ),
                      if (_running) const LinearProgressIndicator(),
                      FilledButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: Text(l.auxPreviewRun),
                        onPressed:
                            _running || _input.trim().isEmpty
                                ? null
                                : () => _run(delivery, request),
                      ),
                    ],
                  );
                },
              ),
              if (_result != null) ...[
                Text(l.auxPreviewResult, style: theme.textTheme.titleMedium),
                SelectableText(_result!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
