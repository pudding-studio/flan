import 'dart:convert';
import 'card_fields.dart';
import '../models/prompt/prompt_item.dart';

/// Converts SillyTavern Chat Completion preset JSON to native app format.
class SillyTavernPresetConverter {
  /// Detect if a JSON map is a SillyTavern preset format.
  static bool isSillyTavernPreset(Map<String, dynamic> json) {
    return json['prompts'] is List &&
        !json.containsKey('supportedModel') &&
        (json.containsKey('prompt_order') ||
            json.containsKey('chat_completion_source') ||
            json.containsKey('openai_max_context') ||
            json.containsKey('openai_max_tokens'));
  }

  /// Convert ST preset JSON to native import format compatible with
  /// ChatPrompt.fromJson().
  static Map<String, dynamic> convertToNativeFormat(
    Map<String, dynamic> stJson, {
    required String fileName,
  }) {
    final parameters = _extractParameters(stJson);
    final items = _convertPrompts(stJson);

    final source = stJson['chat_completion_source'] as String?;
    final description =
        source != null
            ? 'Imported from SillyTavern ($source)'
            : 'Imported from SillyTavern';

    return {
      'name': fileName,
      'description': description,
      'supportedModel': 'ALL',
      'parameters': {...parameters, 'userMessageInChatHistory': true},
      'sourceData': jsonEncode({
        'kind': 'st',
        'original': {
          for (final k in const [
            'name',
            'prompts',
            'prompt_order',
            'openai_max_context',
            'openai_max_tokens',
            'temperature',
            'top_p',
            'top_k',
            'frequency_penalty',
            'presence_penalty',
            'chat_completion_source',
            'wi_format',
            'scenario_format',
            'personality_format',
            'new_chat_prompt',
            'new_example_chat_prompt',
            'names_behavior',
            'squash_system_messages',
            'prefer_character_prompt',
            'prefer_character_jailbreak',
          ])
            if (stJson.containsKey(k)) k: stJson[k],
        },
      }),
      'standaloneItems': items,
    };
  }

  static Map<String, dynamic> _extractParameters(Map<String, dynamic> stJson) {
    final params = <String, dynamic>{};

    final temperature = stJson['temperature'];
    if (temperature != null) {
      params['temperature'] = (temperature as num).toDouble();
    }

    final topP = stJson['top_p'];
    if (topP != null) {
      params['topP'] = (topP as num).toDouble();
    }

    final topK = stJson['top_k'];
    if (topK != null && (topK as num).toInt() > 0) {
      params['topK'] = topK.toInt();
    }

    final freqPenalty = stJson['frequency_penalty'];
    if (freqPenalty != null) {
      params['frequencyPenalty'] = (freqPenalty as num).toDouble();
    }

    final presPenalty = stJson['presence_penalty'];
    if (presPenalty != null) {
      params['presencePenalty'] = (presPenalty as num).toDouble();
    }

    final maxTokens = stJson['openai_max_tokens'];
    if (maxTokens != null) {
      params['maxOutputTokens'] = (maxTokens as num).toInt();
    }

    final maxContext = stJson['openai_max_context'];
    if (maxContext != null) {
      params['maxInputTokens'] = (maxContext as num).toInt();
    }

    return params;
  }

  static const markers = <String, String>{
    'charDescription': '{{description}}',
    'charPersonality': '{{personality}}',
    'personaDescription': '{{persona}}',
    'scenario': '{{scenario}}',
    'dialogueExamples': '{{mesExamples}}',
    'worldInfoBefore': '{{worldInfoBefore}}',
    'worldInfoAfter': '{{worldInfoAfter}}',
    'chatHistory': '',
  };

  static List<JsonMap> orderFor(JsonMap preset) {
    final value = preset['prompt_order'];
    if (value is! List) return [];
    final groups = value.whereType<JsonMap>().where((e) => e['order'] is List);
    final group =
        groups
            .where((e) => intValue(e['character_id']) == 100001)
            .firstOrNull ??
        groups.firstOrNull;
    final order = group == null ? value : group['order'] as List;
    return [
      for (final entry in order)
        if (entry is String)
          {'identifier': entry, 'enabled': true}
        else if (entry is JsonMap)
          entry,
    ];
  }

  static List<JsonMap> _convertPrompts(JsonMap preset) {
    final prompts = (preset['prompts'] as List).whereType<JsonMap>();
    final byId = {
      for (final p in prompts)
        if (p['identifier'] is String) p['identifier'] as String: p,
    };
    final order = orderFor(preset);
    final ordered = <String, JsonMap>{
      for (final e in order) textValue(e['identifier']): e,
    };
    final items = <JsonMap>[];
    final explicit = preset['prompt_order'] is List;
    for (final id in {...ordered.keys, ...byId.keys}) {
      final raw = byId[id];
      if (raw == null) continue;
      final marker = markers.containsKey(id);
      final isChat = id == 'chatHistory';
      final enabled =
          explicit
              ? ordered.containsKey(id) &&
                  (ordered[id]?['enabled'] ?? raw['enabled']) != false
              : raw['enabled'] != false;
      final content = markers[id] ?? textValue(raw['content']);
      if (!marker && content.isEmpty && !{'main', 'jailbreak'}.contains(id)) {
        continue;
      }
      final role =
          isChat
              ? PromptRole.chat
              : switch (raw['role']) {
                'assistant' => PromptRole.assistant,
                'user' => PromptRole.user,
                _ => PromptRole.system,
              };
      final name = textValue(raw['name']);
      items.add({
        'role': role.name,
        'name': name.isEmpty ? id : name,
        'order': items.length,
        'content': content,
        'enabled': enabled,
        'enableMode': enabled ? 'enabled' : 'disabled',
        'sourceData': jsonEncode({
          for (final k in [
            'identifier',
            'injection_position',
            'injection_order',
            'injection_depth',
            'injection_trigger',
            'forbid_overrides',
          ])
            if (raw[k] != null) k: raw[k],
        }),
      });
    }
    return items;
  }
}
