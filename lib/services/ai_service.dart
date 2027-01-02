import 'dart:convert';
import '../utils/log_redaction.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/chat/chat_log.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/chat_model.dart';
import '../models/chat/custom_provider.dart';
import '../models/chat/unified_model.dart';
import '../models/prompt/prompt_parameters.dart';
import '../database/database_helper.dart';
import '../utils/context_pdf.dart';
import '../utils/retry_runner.dart';
import 'format_converter.dart';
import 'ai_requests.dart';
import 'provider_retry_settings.dart';
import 'vertex_auth_service.dart';

class AiResponse {
  final String text;
  final UsageMetadata? usageMetadata;
  final String? modelId;

  const AiResponse({
    required this.text,
    this.usageMetadata,
    this.modelId,
  });
}

class AiService {
  static const String _geminiBaseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';
  static const String _openaiBaseUrl = 'https://api.openai.com/v1';
  static const String _claudeBaseUrl = 'https://api.anthropic.com/v1';

  final DatabaseHelper _db = DatabaseHelper.instance;

  /// Wait before re-sending a failed request; [attempt] starts at 1.
  final Duration Function(int attempt) retryDelay;

  AiService({Duration Function(int attempt)? retryDelay})
      : retryDelay = retryDelay ?? _defaultRetryDelay;

  static Duration _defaultRetryDelay(int attempt) =>
      Duration(seconds: attempt < 5 ? attempt : 5);

  /// Retries for [model]: a custom provider's own count, otherwise the
  /// count set for the built-in provider on the API key screen.
  static Future<int> retryCountFor(UnifiedModel model) async =>
      model.isCustom
          ? model.retryCount.clamp(0, ProviderRetrySettings.maxRetries)
          : await ProviderRetrySettings.read(model.apiKeyType);

  static const List<Map<String, String>> _geminiSafetySettings = [
    {'category': 'HARM_CATEGORY_HARASSMENT', 'threshold': 'BLOCK_NONE'},
    {'category': 'HARM_CATEGORY_HATE_SPEECH', 'threshold': 'BLOCK_NONE'},
    {'category': 'HARM_CATEGORY_SEXUALLY_EXPLICIT', 'threshold': 'BLOCK_NONE'},
    {'category': 'HARM_CATEGORY_DANGEROUS_CONTENT', 'threshold': 'BLOCK_NONE'},
    {'category': 'HARM_CATEGORY_CIVIC_INTEGRITY', 'threshold': 'BLOCK_NONE'},
  ];

  /// Validate API key by sending a minimal test request.
  /// Returns null on success, or an error message string on failure.
  static Future<String?> validateApiKey(String apiKeyType, String apiKey) async {
    try {
      switch (apiKeyType) {
        case 'google':
          return await _validateGeminiKey(apiKey);
        case 'openai':
          return await _validateOpenAIKey(apiKey);
        case 'anthropic':
          return await _validateClaudeKey(apiKey);
        case 'vertex_ai':
          return await VertexAuthService.validateServiceAccountJson(apiKey);
        default:
          return null;
      }
    } catch (e) {
      return LogRedaction.clean('API 키 검증 실패: $e', secret: apiKey);
    }
  }

  // Append to the path so provider-specific query arguments stay intact.
  static Uri _endpoint(Uri base, String route) {
    final path = base.path.replaceFirst(RegExp(r'/+$'), '');
    return base.replace(path: '$path/$route');
  }

  static Uri _geminiEndpoint(Uri base, String modelId, String key) {
    final model = modelId.replaceFirst(RegExp(r'^models/'), '');
    final prefix = RegExp(r'/models/*$').hasMatch(base.path) ? '' : 'models/';
    return _endpoint(base, '$prefix$model:generateContent').replace(
      queryParameters: {...base.queryParametersAll, 'key': key},
    );
  }

  static Future<String?> _validateGeminiKey(String apiKey) async {
    final url = _geminiEndpoint(
      Uri.parse(_geminiBaseUrl), 'gemini-2.5-pro', apiKey,
    );
    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': 'hi'}
            ]
          }
        ],
        'generationConfig': {
          'maxOutputTokens': 5,
          'thinkingConfig': {'thinkingBudget': 0},
        },
      }),
    ).timeout(const Duration(seconds: 30));

    if (response.statusCode == 200) return null;

    final body = jsonDecode(response.body);
    final error = body['error'];
    if (error != null) {
      final status = error['status'] ?? '';
      final message = error['message'] ?? '';

      // thinkingBudget related errors mean the key itself is valid
      if (message.toString().contains('thinking') ||
          message.toString().contains('Budget')) {
        return null;
      }

      if (status == 'RESOURCE_EXHAUSTED' ||
          message.toString().contains('quota') ||
          message.toString().contains('rate limit')) {
        return '사용량 초과: API 키의 할당량이 초과되었습니다';
      }
      if (status == 'PERMISSION_DENIED' ||
          response.statusCode == 403) {
        return '권한 없음: 유효하지 않은 API 키입니다';
      }
      if (response.statusCode == 400 &&
          message.toString().contains('API_KEY_INVALID')) {
        return '유효하지 않은 API 키입니다';
      }
      return LogRedaction.clean('키 검증 실패: $message', secret: apiKey);
    }
    return '키 검증 실패: HTTP ${response.statusCode}';
  }

  static Future<String?> _validateOpenAIKey(String apiKey) async {
    final url = Uri.parse('$_openaiBaseUrl/models');
    final response = await http.get(
      url,
      headers: {'Authorization': 'Bearer $apiKey'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode == 200) return null;
    if (response.statusCode == 401) return '유효하지 않은 API 키입니다';
    if (response.statusCode == 429) return '사용량 초과: API 키의 할당량이 초과되었습니다';
    return '키 검증 실패: HTTP ${response.statusCode}';
  }

  static Future<String?> _validateClaudeKey(String apiKey) async {
    final url = Uri.parse('$_claudeBaseUrl/messages');
    final response = await http.post(
      url,
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
      },
      body: jsonEncode({
        'model': 'claude-haiku-4-5-20251001',
        'max_tokens': 5,
        'messages': [
          {'role': 'user', 'content': 'hi'}
        ],
      }),
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode == 200) return null;
    if (response.statusCode == 401) return '유효하지 않은 API 키입니다';
    if (response.statusCode == 429) return '사용량 초과: API 키의 할당량이 초과되었습니다';

    final body = jsonDecode(response.body);
    final error = body['error'];
    if (error != null) {
      // 'credit_balance' error means key is valid but no credits
      final type = error['type'] ?? '';
      if (type == 'authentication_error') return '유효하지 않은 API 키입니다';
      if (type == 'rate_limit_error') return '사용량 초과: API 키의 할당량이 초과되었습니다';
    }
    return '키 검증 실패: HTTP ${response.statusCode}';
  }

  Future<String> getApiKey(String apiKeyType) async {
    final prefs = await SharedPreferences.getInstance();

    // Migration: old single 'api_key' → 'api_key_google'
    final legacyKey = prefs.getString('api_key');
    if (legacyKey != null && legacyKey.isNotEmpty) {
      final googleKey = prefs.getString('api_key_google');
      if (googleKey == null || googleKey.isEmpty) {
        await prefs.setString('api_key_google', legacyKey);
      }
    }

    // Try multi-key storage first
    final multiKeys = prefs.getString('api_keys_$apiKeyType');
    if (multiKeys != null) {
      final List<dynamic> keys = jsonDecode(multiKeys);
      if (keys.isNotEmpty) {
        final activeIndex =
            (prefs.getInt('api_key_active_$apiKeyType') ?? 0)
                .clamp(0, keys.length - 1);
        return keys[activeIndex] as String;
      }
    }

    // Fallback to single key storage
    final key = prefs.getString('api_key_$apiKeyType');
    if (key == null || key.isEmpty) {
      throw Exception('API 키가 설정되지 않았습니다 ($apiKeyType)');
    }
    return key;
  }

  Future<AiResponse> sendMessage({
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required UnifiedModel model,
    PromptParameters? promptParameters,
    int? chatRoomId,
    int? characterId,
    String logType = 'ai',
    void Function(int attempt)? onRetry,
  }) {
    final request = AiRequest(owner: this, type: logType, model: model.displayName,
        pricing: model.pricing, roomId: chatRoomId);
    return AiRequests.instance.run(request, () => _sendManaged(
      request: request,
      systemPrompt: systemPrompt,
      contents: contents,
      model: model,
      promptParameters: promptParameters,
      chatRoomId: chatRoomId,
      characterId: characterId,
      logType: logType,
      onRetry: onRetry,
    ));
  }

  Future<AiResponse> _sendManaged({
    required AiRequest request,
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required UnifiedModel model,
    PromptParameters? promptParameters,
    int? chatRoomId,
    int? characterId,
    required String logType,
    void Function(int attempt)? onRetry,
  }) async {
    // Resolved once: a missing key is not worth re-sending for.
    if (model.isCustom) {
      if (CustomProvider.parseBaseUrl(model.baseUrl) == null) {
        throw const FormatException('Invalid custom provider URL');
      }
      if (model.apiKey == null || model.apiKey!.trim().isEmpty) {
        throw Exception('API 키가 설정되지 않았습니다 (custom)');
      }
    }
    final apiKey = (model.apiKey != null && model.apiKey!.isNotEmpty)
        ? model.apiKey!
        : await getApiKey(model.apiKeyType);

    return RetryRunner.run<AiResponse>(
      maxRetries: await retryCountFor(model),
      tag: 'ai request (${model.displayName})',
      delayBeforeRetry: retryDelay,
      wait: request.wait,
      shouldRetry: (e) => !request.cancelled && e is! RequestCancelled,
      onRetry: (i) {
        request.retrying(i);
        onRetry?.call(i);
      },
      attempt: (_) {
        request.beginAttempt();
        return sendOnce(
          systemPrompt: systemPrompt,
          contents: contents,
          model: model,
          apiKey: apiKey,
          promptParameters: promptParameters,
          chatRoomId: chatRoomId,
          characterId: characterId,
          logType: logType,
        );
      },
    );
  }

  /// A single request to [model]'s API, without retries.
  @protected
  Future<AiResponse> sendOnce({
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required UnifiedModel model,
    required String apiKey,
    PromptParameters? promptParameters,
    int? chatRoomId,
    int? characterId,
    required String logType,
  }) async {
    // Route Vertex AI separately (same Gemini format but different auth/endpoint)
    if (model.provider == ChatModelProvider.vertexAi) {
      return _sendVertexAi(
        systemPrompt: systemPrompt,
        contents: contents,
        modelId: model.modelId,
        modelName: model.displayName,
        serviceAccountJson: apiKey,
        promptParameters: promptParameters,
        chatRoomId: chatRoomId,
        characterId: characterId,
        logType: logType,
      );
    }

    final base = model.isCustom
        ? Uri.parse(model.baseUrl!.trim())
        : Uri.parse(switch (model.apiFormat) {
            ApiFormat.gemini => _geminiBaseUrl,
            ApiFormat.openai => _openaiBaseUrl,
            ApiFormat.claude => _claudeBaseUrl,
          });
    switch (model.apiFormat) {
      case ApiFormat.gemini:
        return _sendGemini(
          url: _geminiEndpoint(base, model.modelId, apiKey),
          systemPrompt: systemPrompt,
          contents: contents,
          modelId: model.modelId,
          modelName: model.displayName,
          apiKey: apiKey,
          promptParameters: promptParameters,
          chatRoomId: chatRoomId,
          characterId: characterId,
          logType: logType,
        );
      case ApiFormat.openai:
        return _sendOpenAI(
          systemPrompt: systemPrompt,
          contents: contents,
          modelId: model.modelId,
          modelName: model.displayName,
          apiKey: apiKey,
          url: _endpoint(base, 'chat/completions'),
          promptParameters: promptParameters,
          chatRoomId: chatRoomId,
          characterId: characterId,
          logType: logType,
        );
      case ApiFormat.claude:
        return _sendClaude(
          systemPrompt: systemPrompt,
          contents: contents,
          modelId: model.modelId,
          modelName: model.displayName,
          apiKey: apiKey,
          url: _endpoint(base, 'messages'),
          useBearerAuth: model.isCustom,
          promptParameters: promptParameters,
          chatRoomId: chatRoomId,
          characterId: characterId,
          logType: logType,
        );
    }
  }

  // ── Gemini ──

  Future<AiResponse> _sendGemini({
    required Uri url,
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required String modelId,
    required String apiKey,
    String? modelName,
    PromptParameters? promptParameters,
    int? chatRoomId,
    int? characterId,
    String logType = 'gemini',
  }) async {
    final generationConfig =
        _withContextPdfResolution(_buildGeminiGenerationConfig(promptParameters), contents);

    final requestBody = {
      'model': modelId,
      if (systemPrompt.isNotEmpty)
        'systemInstruction': {
          'parts': [
            {'text': systemPrompt}
          ]
        },
      if (generationConfig != null) 'generationConfig': generationConfig,
      'safetySettings': _geminiSafetySettings,
      'contents': FormatConverter.toGeminiContents(contents),
    };

    final requestJson = jsonEncode(requestBody);
    final startTime = DateTime.now();
    final reqHeaders = {'Content-Type': 'application/json'};
    final fullRequest = LogRedaction.request(
      url, reqHeaders, jsonEncode(ContextPdf.redactForLog(requestBody)),
      secret: apiKey,
    );

    try {
      final response = await AiRequest.post(
        url,
        headers: reqHeaders,
        body: requestJson,
      );

      if (response.statusCode != 200) {
        throw Exception(
            'API 요청 실패: ${response.statusCode} - ${response.body}');
      }

      final responseData = jsonDecode(response.body);
      final text = _extractGeminiText(responseData);
      final usageMetadata = _extractGeminiUsageMetadata(responseData);

      if (text.isEmpty) {
        debugPrint(
            'Empty AI response - status: ${response.statusCode}');
        await _saveChatLog(
          request: fullRequest,
          response: LogRedaction.clean(response.body, secret: apiKey),
          usage: usageMetadata,
          timestamp: startTime,
          chatRoomId: chatRoomId,
          characterId: characterId,
          type: logType,
          modelName: modelName,
        );
        final blockReason =
            responseData['promptFeedback']?['blockReason'] as String?;
        if (blockReason != null) {
          throw Exception('AI 응답이 차단되었습니다 (사유: $blockReason)');
        }
        throw Exception('AI 응답을 받지 못했습니다');
      }

      await _saveChatLog(
        request: fullRequest,
        response: LogRedaction.clean(response.body, secret: apiKey),
        usage: usageMetadata,
        success: true,
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );

      return AiResponse(
          text: text, usageMetadata: usageMetadata, modelId: modelId);
    } catch (e) {
      if (e is RequestCancelled) rethrow;
      final diagnostic = LogRedaction.clean(e.toString(), secret: apiKey);
      await _saveChatLog(
        request: fullRequest,
        response: 'Error: $diagnostic',
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );
      if (diagnostic != e.toString()) throw Exception(diagnostic);
      rethrow;
    }
  }

  /// A context PDF is billed per page at the media resolution, and its native
  /// text layer is what the model reads, so the lowest resolution keeps the
  /// full content at the smallest per-page cost.
  Map<String, dynamic>? _withContextPdfResolution(
    Map<String, dynamic>? config,
    List<Map<String, dynamic>> contents,
  ) {
    if (!ContextPdf.containsPdf(contents)) return config;
    return {...?config, 'mediaResolution': 'MEDIA_RESOLUTION_LOW'};
  }

  Map<String, dynamic>? _buildGeminiGenerationConfig(
      PromptParameters? parameters) {
    if (parameters == null) return null;

    final config = <String, dynamic>{};

    if (parameters.maxOutputTokens != null) {
      config['maxOutputTokens'] = parameters.maxOutputTokens;
    }
    if (parameters.temperature != null) {
      config['temperature'] = parameters.temperature;
    }
    if (parameters.topP != null) {
      config['topP'] = parameters.topP;
    }
    if (parameters.topK != null) {
      config['topK'] = parameters.topK;
    }
    if (parameters.presencePenalty != null &&
        parameters.presencePenalty != 0.0) {
      config['presencePenalty'] = parameters.presencePenalty;
    }
    if (parameters.frequencyPenalty != null &&
        parameters.frequencyPenalty != 0.0) {
      config['frequencyPenalty'] = parameters.frequencyPenalty;
    }
    if (parameters.includeThoughts != null) {
      config['includeThoughts'] = parameters.includeThoughts;
    }
    if (parameters.thinkingMaxTokens != null ||
        parameters.thinkingLevel != null) {
      final thinkingConfig = <String, dynamic>{};
      if (parameters.thinkingMaxTokens != null) {
        thinkingConfig['thinkingMaxTokens'] = parameters.thinkingMaxTokens;
      }
      if (parameters.thinkingLevel != null) {
        thinkingConfig['thinkingLevel'] = parameters.thinkingLevel!.apiValue;
      }
      if (thinkingConfig.isNotEmpty) {
        config['thinkingConfig'] = thinkingConfig;
      }
    }

    return config.isEmpty ? null : config;
  }

  String _extractGeminiText(Map<String, dynamic> response) {
    try {
      final candidates = response['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) return '';
      final content = candidates[0]['content'];
      final parts = content['parts'] as List<dynamic>?;
      if (parts == null || parts.isEmpty) return '';

      final buffer = StringBuffer();
      for (final part in parts) {
        if (part is Map<String, dynamic>) {
          final isThought = part['thought'] as bool? ?? false;
          if (!isThought) {
            final text = part['text'] as String?;
            if (text != null && text.isNotEmpty) buffer.write(text);
          }
        }
      }
      return buffer.toString();
    } catch (e) {
      return '';
    }
  }

  UsageMetadata? _extractGeminiUsageMetadata(Map<String, dynamic> response) {
    try {
      final usage = response['usageMetadata'] as Map<String, dynamic>?;
      if (usage == null) return null;
      return UsageMetadata.fromJson(usage);
    } catch (e) {
      return null;
    }
  }

  // ── Vertex AI ──

  final VertexAuthService _vertexAuth = VertexAuthService();

  Future<AiResponse> _sendVertexAi({
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required String modelId,
    required String serviceAccountJson,
    String? modelName,
    PromptParameters? promptParameters,
    int? chatRoomId,
    int? characterId,
    String logType = 'vertex_ai',
  }) async {
    final generationConfig =
        _withContextPdfResolution(_buildGeminiGenerationConfig(promptParameters), contents);

    final requestBody = {
      'model': modelId,
      if (systemPrompt.isNotEmpty)
        'systemInstruction': {
          'parts': [
            {'text': systemPrompt}
          ]
        },
      if (generationConfig != null) 'generationConfig': generationConfig,
      'safetySettings': _geminiSafetySettings,
      'contents': FormatConverter.toGeminiContents(contents),
    };

    final requestJson = jsonEncode(requestBody);
    final startTime = DateTime.now();
    final logJson = jsonEncode(ContextPdf.redactForLog(requestBody));
    String fullRequest = logJson;

    String? accessToken;
    try {
      accessToken =
          await _vertexAuth.getAccessToken(serviceAccountJson);
      final projectId =
          VertexAuthService.extractProjectId(serviceAccountJson);
      if (projectId == null) {
        throw Exception('서비스 계정 JSON에 project_id가 없습니다');
      }

      final endpoint = VertexAuthService.buildEndpoint(
        projectId: projectId,
        modelId: modelId,
      );

      final url = Uri.parse(endpoint);
      final reqHeaders = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $accessToken',
      };
      fullRequest = LogRedaction.request(url, reqHeaders, logJson);

      final response = await AiRequest.post(
        url,
        headers: reqHeaders,
        body: requestJson,
      );

      if (response.statusCode != 200) {
        throw Exception(
            'API 요청 실패: ${response.statusCode} - ${response.body}');
      }

      final responseData = jsonDecode(response.body);
      final text = _extractGeminiText(responseData);
      final usageMetadata = _extractGeminiUsageMetadata(responseData);

      if (text.isEmpty) {
        debugPrint(
            'Empty AI response - status: ${response.statusCode}');
        await _saveChatLog(
          request: fullRequest,
          response: LogRedaction.clean(response.body, secret: accessToken),
          usage: usageMetadata,
          timestamp: startTime,
          chatRoomId: chatRoomId,
          characterId: characterId,
          type: logType,
          modelName: modelName,
        );
        final blockReason =
            responseData['promptFeedback']?['blockReason'] as String?;
        if (blockReason != null) {
          throw Exception('AI 응답이 차단되었습니다 (사유: $blockReason)');
        }
        throw Exception('AI 응답을 받지 못했습니다');
      }

      await _saveChatLog(
        request: fullRequest,
        response: LogRedaction.clean(response.body, secret: accessToken),
        usage: usageMetadata,
        success: true,
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );

      return AiResponse(
          text: text, usageMetadata: usageMetadata, modelId: modelId);
    } catch (e) {
      if (e is RequestCancelled) rethrow;
      final diagnostic = LogRedaction.clean(e.toString(), secret: accessToken);
      await _saveChatLog(
        request: fullRequest,
        response: 'Error: $diagnostic',
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );
      if (diagnostic != e.toString()) throw Exception(diagnostic);
      rethrow;
    }
  }

  // ── OpenAI ──

  Future<AiResponse> _sendOpenAI({
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required String modelId,
    required String apiKey,
    required Uri url,
    String? modelName,
    PromptParameters? promptParameters,
    int? chatRoomId,
    int? characterId,
    String logType = 'openai',
  }) async {
    final messages =
        FormatConverter.toOpenAIMessages(systemPrompt, contents);

    final requestBody = <String, dynamic>{
      'model': modelId,
      'messages': messages,
    };

    if (promptParameters != null) {
      if (promptParameters.maxOutputTokens != null) {
        requestBody['max_tokens'] = promptParameters.maxOutputTokens;
      }
      if (promptParameters.temperature != null) {
        requestBody['temperature'] = promptParameters.temperature;
      }
      if (promptParameters.topP != null) {
        requestBody['top_p'] = promptParameters.topP;
      }
      if (promptParameters.presencePenalty != null &&
          promptParameters.presencePenalty != 0.0) {
        requestBody['presence_penalty'] = promptParameters.presencePenalty;
      }
      if (promptParameters.frequencyPenalty != null &&
          promptParameters.frequencyPenalty != 0.0) {
        requestBody['frequency_penalty'] = promptParameters.frequencyPenalty;
      }
      if (promptParameters.stopSequences != null &&
          promptParameters.stopSequences!.isNotEmpty) {
        requestBody['stop'] = promptParameters.stopSequences;
      }
    }

    final requestJson = jsonEncode(requestBody);
    final startTime = DateTime.now();
    final reqHeaders = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $apiKey',
    };
    final fullRequest = LogRedaction.request(
      url, reqHeaders, requestJson, secret: apiKey,
    );

    try {
      final response = await AiRequest.post(
        url,
        headers: reqHeaders,
        body: requestJson,
      );

      if (response.statusCode != 200) {
        throw Exception(
            'API 요청 실패: ${response.statusCode} - ${response.body}');
      }

      final responseData = jsonDecode(response.body);
      final text = _extractOpenAIText(responseData);
      final usageMetadata = _extractOpenAIUsageMetadata(responseData);

      if (text.isEmpty) {
        debugPrint(
            'Empty AI response - status: ${response.statusCode}');
        await _saveChatLog(
          request: fullRequest,
          response: LogRedaction.clean(response.body, secret: apiKey),
          usage: usageMetadata,
          timestamp: startTime,
          chatRoomId: chatRoomId,
          characterId: characterId,
          type: logType,
          modelName: modelName,
        );
        throw Exception('AI 응답을 받지 못했습니다');
      }

      await _saveChatLog(
        request: fullRequest,
        response: LogRedaction.clean(response.body, secret: apiKey),
        usage: usageMetadata,
        success: true,
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );

      return AiResponse(
          text: text, usageMetadata: usageMetadata, modelId: modelId);
    } catch (e) {
      if (e is RequestCancelled) rethrow;
      final diagnostic = LogRedaction.clean(e.toString(), secret: apiKey);
      await _saveChatLog(
        request: fullRequest,
        response: 'Error: $diagnostic',
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );
      if (diagnostic != e.toString()) throw Exception(diagnostic);
      rethrow;
    }
  }

  String _extractOpenAIText(Map<String, dynamic> response) {
    try {
      final choices = response['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) return '';
      final message = choices[0]['message'] as Map<String, dynamic>?;
      return message?['content'] as String? ?? '';
    } catch (e) {
      return '';
    }
  }

  UsageMetadata? _extractOpenAIUsageMetadata(Map<String, dynamic> response) {
    try {
      final usage = response['usage'] as Map<String, dynamic>?;
      if (usage == null) return null;
      final promptTokens = usage['prompt_tokens'] as int? ?? 0;
      final completionTokens = usage['completion_tokens'] as int? ?? 0;
      final totalTokens = usage['total_tokens'] as int? ?? 0;
      return UsageMetadata(
        promptTokenCount: promptTokens,
        candidatesTokenCount: completionTokens,
        totalTokenCount: totalTokens,
        cachedContentTokenCount: usage['prompt_tokens_details'] is Map
            ? usage['prompt_tokens_details']['cached_tokens'] as int?
            : null,
      );
    } catch (e) {
      return null;
    }
  }

  // ── Claude ──

  // Claude 4.7+ (and the Fable/Mythos lines) answer HTTP 400 to any
  // non-default temperature/top_p/top_k, which imported presets always set.
  // The 1-2 digit minor group keeps dated IDs like "-4-20250514" at 4.0.
  static final RegExp _claudeVersionPattern =
      RegExp(r'claude-(?:opus|sonnet|haiku)-(\d+)(?:[-.](\d{1,2}))?(?!\d)');

  static bool _claudeRejectsSamplingParams(String modelId) {
    final id = modelId.toLowerCase();
    if (id.contains('claude-fable') || id.contains('claude-mythos')) {
      return true;
    }
    final match = _claudeVersionPattern.firstMatch(id);
    if (match == null) return false;
    final major = int.parse(match.group(1)!);
    final minor = int.tryParse(match.group(2) ?? '') ?? 0;
    return major > 4 || (major == 4 && minor >= 7);
  }

  Future<AiResponse> _sendClaude({
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required String modelId,
    required String apiKey,
    required Uri url,
    bool useBearerAuth = false,
    String? modelName,
    PromptParameters? promptParameters,
    int? chatRoomId,
    int? characterId,
    String logType = 'claude',
  }) async {
    final converted =
        FormatConverter.toClaudeMessages(systemPrompt, contents);

    final requestBody = <String, dynamic>{
      'model': modelId,
      'messages': converted.messages,
      'max_tokens': promptParameters?.maxOutputTokens ?? 4096,
    };

    if (converted.systemPrompt.isNotEmpty) {
      requestBody['system'] = converted.systemPrompt;
    }

    if (promptParameters != null) {
      if (!_claudeRejectsSamplingParams(modelId)) {
        if (promptParameters.temperature != null) {
          requestBody['temperature'] = promptParameters.temperature;
        }
        if (promptParameters.topP != null) {
          requestBody['top_p'] = promptParameters.topP;
        }
        if (promptParameters.topK != null) {
          requestBody['top_k'] = promptParameters.topK;
        }
      }
      if (promptParameters.stopSequences != null &&
          promptParameters.stopSequences!.isNotEmpty) {
        requestBody['stop_sequences'] = promptParameters.stopSequences;
      }
    }

    final requestJson = jsonEncode(requestBody);
    final startTime = DateTime.now();
    final reqHeaders = <String, String>{
      'Content-Type': 'application/json',
    };
    if (useBearerAuth) {
      reqHeaders['Authorization'] = 'Bearer $apiKey';
    } else {
      reqHeaders['x-api-key'] = apiKey;
      reqHeaders['anthropic-version'] = '2023-06-01';
    }
    final fullRequest = LogRedaction.request(
      url, reqHeaders, requestJson, secret: apiKey,
    );

    try {
      final response = await AiRequest.post(
        url,
        headers: reqHeaders,
        body: requestJson,
      );

      if (response.statusCode != 200) {
        throw Exception(
            'API 요청 실패: ${response.statusCode} - ${response.body}');
      }

      final responseData = jsonDecode(response.body);
      final text = _extractClaudeText(responseData);
      final usageMetadata = _extractClaudeUsageMetadata(responseData);

      if (text.isEmpty) {
        debugPrint(
            'Empty AI response - status: ${response.statusCode}');
        await _saveChatLog(
          request: fullRequest,
          response: LogRedaction.clean(response.body, secret: apiKey),
          usage: usageMetadata,
          timestamp: startTime,
          chatRoomId: chatRoomId,
          characterId: characterId,
          type: logType,
          modelName: modelName,
        );
        throw Exception('AI 응답을 받지 못했습니다');
      }

      await _saveChatLog(
        request: fullRequest,
        response: LogRedaction.clean(response.body, secret: apiKey),
        usage: usageMetadata,
        success: true,
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );

      return AiResponse(
          text: text, usageMetadata: usageMetadata, modelId: modelId);
    } catch (e) {
      if (e is RequestCancelled) rethrow;
      final diagnostic = LogRedaction.clean(e.toString(), secret: apiKey);
      await _saveChatLog(
        request: fullRequest,
        response: 'Error: $diagnostic',
        timestamp: startTime,
        chatRoomId: chatRoomId,
        characterId: characterId,
        type: logType,
        modelName: modelName,
      );
      if (diagnostic != e.toString()) throw Exception(diagnostic);
      rethrow;
    }
  }

  String _extractClaudeText(Map<String, dynamic> response) {
    try {
      final content = response['content'] as List<dynamic>?;
      if (content == null || content.isEmpty) return '';
      final buffer = StringBuffer();
      for (final block in content) {
        if (block is Map<String, dynamic> && block['type'] == 'text') {
          if (buffer.isNotEmpty) buffer.write('\n');
          buffer.write(block['text'] as String? ?? '');
        }
      }
      return buffer.toString();
    } catch (e) {
      return '';
    }
  }

  UsageMetadata? _extractClaudeUsageMetadata(Map<String, dynamic> response) {
    try {
      final usage = response['usage'] as Map<String, dynamic>?;
      if (usage == null) return null;
      final cached = usage['cache_read_input_tokens'] as int? ?? 0;
      final written = usage['cache_creation_input_tokens'] as int? ?? 0;
      final inputTokens = (usage['input_tokens'] as int? ?? 0) + cached + written;
      final outputTokens = usage['output_tokens'] as int? ?? 0;
      return UsageMetadata(
        promptTokenCount: inputTokens,
        cachedContentTokenCount: cached,
        candidatesTokenCount: outputTokens,
        totalTokenCount: inputTokens + outputTokens,
      );
    } catch (e) {
      return null;
    }
  }

  // ── Chat log ──

  Future<void> _saveChatLog({
    UsageMetadata? usage,
    bool success = false,
    required String request,
    required String response,
    required DateTime timestamp,
    int? chatRoomId,
    int? characterId,
    String type = 'ai',
    String? modelName,
  }) async {
    try {
      final log = ChatLog(
        timestamp: timestamp,
        type: type,
        request: request,
        response: response,
        chatRoomId: chatRoomId,
        characterId: characterId,
        modelName: modelName,
      );
      await _db.createChatLog(log,
          measurement: AiRequests.current?.measure(usage, success));
    } catch (e) {
      // Log save failure is non-critical
    }
  }
}
