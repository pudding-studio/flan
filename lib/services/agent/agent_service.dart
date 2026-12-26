import 'package:flutter/foundation.dart';

import '../../database/database_helper.dart';
import '../../models/chat/chat_message.dart';
import '../../models/chat/unified_model.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../ai_service.dart';
import '../auxiliary_prompt_service.dart';
import '../chat_model_resolver.dart';
import 'agent_executor.dart';
import 'agent_tool.dart';

class AgentMessage {
  final String text;
  final List<AgentToolResult> toolResults;
  final UsageMetadata? usageMetadata;

  const AgentMessage({
    required this.text,
    this.toolResults = const [],
    this.usageMetadata,
  });
}

class AgentService {
  static const int maxToolIterations = 5;

  Object get requestOwner => _aiService;
  final AiService _aiService = AiService();
  final AgentExecutor _executor;

  AgentService(DatabaseHelper db) : _executor = AgentExecutor(db);

  String get toolDescriptions => _executor.toolSchemas.map((schema) {
      final params = (schema['parameters'] as List)
          .map((p) {
            final req = p['required'] == true ? ' (required)' : ' (optional)';
            return '    - ${p['name']} (${p['type']}): ${p['description']}$req';
          })
          .join('\n');
      final paramSection = params.isNotEmpty ? '\n  Parameters:\n$params' : '';
      return '- ${schema['name']}: ${schema['description']}$paramSection';
    }).join('\n\n');

  Future<AuxiliaryPromptRequest> buildPrompt(String outputLanguage) {
    return AuxiliaryPromptService.instance.prepare(
      AuxiliaryPromptKey.flanAgentSystem,
      variables: {'tools': toolDescriptions, 'output_language': outputLanguage},
    );
  }

  Future<AgentMessage> sendMessage({
    required String userText,
    required List<ChatMessage> chatHistory,
    required UnifiedModel model,
    String outputLanguage = 'English',
    AuxiliaryPromptRequest? prepared,
  }) async {
    final contents = _buildContents(chatHistory, userText);
    final prompt = prepared ?? await buildPrompt(outputLanguage);
    final id = prompt.generation.modelId;
    return _executeLoop(contents, id != null && id != model.id ?
      await ChatModelResolver.loadStored(id) : model, prompt);
  }

  List<Map<String, dynamic>> _buildContents(
    List<ChatMessage> history,
    String userText,
  ) {
    final contents = <Map<String, dynamic>>[];

    for (final msg in history) {
      final role = msg.role == MessageRole.user ? 'user' : 'model';
      contents.add({
        'role': role,
        'parts': [{'text': msg.content}],
      });
    }

    contents.add({
      'role': 'user',
      'parts': [{'text': userText}],
    });

    return contents;
  }

  Future<AgentMessage> _executeLoop(
    List<Map<String, dynamic>> contents,
    UnifiedModel model, AuxiliaryPromptRequest prompt,
  ) async {
    final allToolResults = <AgentToolResult>[];
    UsageMetadata? lastUsage;

    for (int i = 0; i < maxToolIterations; i++) {
      final response = await _aiService.sendMessage(
        systemPrompt: prompt.systemPrompt,
        contents: prompt.withHistory(contents),
        model: model,
        promptParameters: prompt.generation.parameters(),
        logType: 'agent',
      );

      lastUsage = response.usageMetadata;
      final parsed = _executor.parseResponse(response.text);

      if (!parsed.hasToolCalls) {
        return AgentMessage(
          text: parsed.conversationText.isNotEmpty
              ? parsed.conversationText
              : response.text,
          toolResults: allToolResults,
          usageMetadata: lastUsage,
        );
      }

      // Execute tool calls and build results
      final resultTexts = <String>[];
      for (final call in parsed.toolCalls) {
        final result = await _executor.executeToolCall(call);
        allToolResults.add(result);
        resultTexts.add(
          '[Tool: ${call.toolName}] ${result.toJsonString()}',
        );
      }

      // Append AI response (with tool calls) as model turn
      contents.add({
        'role': 'model',
        'parts': [{'text': response.text}],
      });

      // Append tool results as user turn
      contents.add({
        'role': 'user',
        'parts': [{'text': 'Tool execution results:\n${resultTexts.join('\n')}'}],
      });
    }

    // Max iterations reached
    debugPrint('Agent reached max tool iterations ($maxToolIterations)');
    return AgentMessage(
      text: '도구 실행 횟수가 최대치에 도달했습니다. 요청을 다시 시도해 주세요.',
      toolResults: allToolResults,
      usageMetadata: lastUsage,
    );
  }
}
