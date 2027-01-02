import 'dart:convert';
import 'dart:typed_data';

import '../models/prompt/chat_prompt.dart';
import '../models/prompt/prompt_item.dart';
import 'cbs/cbs_app_bridge.dart';
import 'cbs/cbs_functions.dart';
import 'card_fields.dart';
import 'risu_preset_converter.dart';
import 'risup_binary_decoder.dart';
import 'silly_tavern_preset_converter.dart';

/// Decode before starting a database transaction. Unsupported templates
/// (e.g. ST context and instruct files) must never create empty presets.
class PresetFile {
  static Future<JsonMap?> read(String name, Uint8List bytes) async {
    final lower = name.toLowerCase();
    final legacy = lower.endsWith('.risupreset');
    final binary = lower.endsWith('.risup');
    final json =
        binary ||
                (legacy &&
                    !utf8
                        .decode(bytes.take(64).toList(), allowMalformed: true)
                        .trimLeft()
                        .startsWith('{'))
            ? await RisupBinaryDecoder.decode(bytes, packed: !legacy)
            : asObject(jsonDecode(utf8.decode(bytes)));
    final stem = name.replaceAll(
      RegExp(r'\.(risup|risupreset|json)$', caseSensitive: false),
      '',
    );
    final JsonMap data;
    if (SillyTavernPresetConverter.isSillyTavernPreset(json)) {
      data = SillyTavernPresetConverter.convertToNativeFormat(
        json,
        fileName: stem,
      );
    } else if (RisuPresetConverter.isRisuPreset(json)) {
      data = RisuPresetConverter.convertToNativeFormat(json, fileName: stem);
    } else {
      data = json;
    }
    bool hasItems(dynamic items) =>
        items is List &&
        items.whereType<JsonMap>().any(
          (item) =>
              item['role'] == 'chat' ||
              textValue(item['content']).trim().isNotEmpty,
        );
    final folders = data['folders'];
    final grouped = folders != null || data['standaloneItems'] != null;
    if (hasItems(data[grouped ? 'standaloneItems' : 'items']) ||
        (folders is List &&
            folders.whereType<JsonMap>().any((f) => hasItems(f['items'])))) {
      return data;
    }
    return null;
  }

  /// Unsupported trigger values remain editable and are never silently sent
  /// during an ordinary turn. Show only macro names, never private arguments.
  static ({bool triggers, List<String> macros}) warnings(JsonMap data) {
    final unresolved = <String>{};
    var triggers = false;
    final items = data['standaloneItems'];
    if (items is List && data['sourceData'] != null) {
      for (final item in items.whereType<JsonMap>()) {
        final raw = readSource(item['sourceData']);
        if (textList(
          raw['injection_trigger'],
        ).any((t) => !const {'normal', 'regenerate'}.contains(t))) {
          triggers = true;
        }
        for (final m in RegExp(
          r'\{\{\s*([a-zA-Z_][\w-]*)',
        ).allMatches(textValue(item['content']))) {
          final key = m[1]!;
          if (!cbsFunctions.containsKey(key.toLowerCase()) &&
              !cbsParsedAppKeywords.contains(key) &&
              !const {
                'position',
                'outlet',
                'if',
                'else',
                'original',
                'charJailbreak',
                'chat_historys',
                'agent_context',
                'world_date',
                'output_language',
                'call',
              }.contains(key)) {
            unresolved.add(key);
          }
        }
      }
    }
    return (triggers: triggers, macros: unresolved.take(8).toList());
  }

  static JsonMap? original(ChatPrompt prompt) {
    final source = readSource(prompt.sourceData);
    final json = asObject(source['original']);
    final risu = source['kind'] == 'risu';
    if (json.isEmpty || !risu && source['kind'] != 'st') return null;
    final params = prompt.parameters?.toJson() ?? {};
    final map = {
      'temperature': 'temperature',
      'topP': 'top_p',
      'topK': 'top_k',
      'frequencyPenalty': risu ? 'frequencyPenalty' : 'frequency_penalty',
      'presencePenalty': risu ? 'PresensePenalty' : 'presence_penalty',
      'maxInputTokens': risu ? 'maxContext' : 'openai_max_context',
      'maxOutputTokens': risu ? 'maxResponse' : 'openai_max_tokens',
    };
    if (risu) json.remove('presencePenalty');
    for (final pair in map.entries) {
      final v = params[pair.key];
      if (v is num) {
        json[pair.value] =
            risu &&
                    const {
                      'temperature',
                      'frequencyPenalty',
                      'presencePenalty',
                    }.contains(pair.key)
                ? (v * 100).round()
                : v;
      } else if (json[pair.value] != -1000) {
        json.remove(pair.value);
      }
    }
    if (risu) {
      json['name'] = prompt.name;
      _risuItems(json, prompt.items);
    } else {
      _stItems(json, prompt.items);
    }
    return json;
  }

  static void _stItems(JsonMap json, List<PromptItem> items) {
    final prompts = json['prompts'] as List? ?? [];
    final byId = {
      for (final p in prompts.whereType<JsonMap>()) p['identifier']: p,
    };
    final order = <JsonMap>[];
    final definitions = <JsonMap>[];
    final seen = <String>{};
    final prior = SillyTavernPresetConverter.orderFor(json);
    final listed = prior.map((v) => v['identifier']).toSet();
    for (final item in items) {
      final meta = readSource(item.sourceData);
      var id = textValue(meta['identifier']);
      if (item.role == PromptRole.chat) id = 'chatHistory';
      if (id.isEmpty || seen.contains(id)) {
        id = 'flan-${item.id ?? order.length}';
      }
      seen.add(id);
      final src = asObject(byId[id]);
      final marker = SillyTavernPresetConverter.markers.containsKey(id);
      final enabled = item.enableMode != EnableMode.disabled;
      definitions.add({
        ...src,
        'identifier': id,
        'name': item.name ?? id,
        if (!marker) ...{'role': item.role.name, 'content': item.content},
        if (marker) 'marker': true,
        if (src.containsKey('enabled')) 'enabled': enabled,
      });
      if (enabled || listed.contains(id) || prior.isEmpty || src.isEmpty) {
        order.add({'identifier': id, 'enabled': enabled});
      }
    }
    // Empty, unsupported marker definitions had no editable counterpart.
    for (final p in prompts.whereType<JsonMap>()) {
      if (!seen.contains(p['identifier']) &&
          textValue(p['content']).isEmpty &&
          !SillyTavernPresetConverter.markers.containsKey(p['identifier'])) {
        definitions.add(p);
      }
    }
    final groups = json['prompt_order'];
    final nested =
        groups is List
            ? groups
                .whereType<JsonMap>()
                .where((v) => v['order'] is List)
                .toList()
            : <JsonMap>[];
    if (nested.isEmpty) {
      json['prompt_order'] = [
        {'character_id': 100001, 'order': order},
      ];
    } else {
      final selected =
          nested
              .where((v) => intValue(v['character_id']) == 100001)
              .firstOrNull ??
          nested.first;
      selected['order'] = order;
    }
    json['prompts'] = definitions;
  }

  static void _risuItems(JsonMap json, List<PromptItem> items) {
    final template = json['promptTemplate'];
    if (template is! List || template.isEmpty) return;
    final output = <JsonMap>[];
    final seen = <int>{};
    for (final item in items) {
      final meta = readSource(item.sourceData);
      final index = intValue(meta['index']);
      final known = index != null && index >= 0 && index < template.length;
      if (known && !seen.add(index)) continue;
      if (item.enableMode == EnableMode.disabled) continue;
      if (!known && meta['generated'] == true) continue;
      final raw = known ? asObject(template[index]) : <String, dynamic>{};
      final role = item.role == PromptRole.assistant ? 'bot' : item.role.name;
      if (item.role == PromptRole.chat) {
        output.add({
          ...raw,
          'type': 'chat',
          'name': item.name,
          'rangeStart': raw['rangeStart'] ?? 0,
          'rangeEnd': raw['rangeEnd'] ?? 'end',
        });
      } else if (!known ||
          const {'plain', 'jailbreak', 'cot'}.contains(raw['type'])) {
        final changed = meta['initial'] != item.content;
        output.add({
          ...raw,
          'name': item.name,
          'type': raw['type'] ?? 'plain',
          'role':
              meta['initialRole'] == item.role.name
                  ? raw['role'] ?? 'system'
                  : role,
          'text': changed ? item.content : raw['text'],
        });
      } else {
        output.add({...raw, 'name': item.name});
      }
    }
    for (final (i, e) in template.indexed) {
      if (!seen.contains(i) &&
          e is JsonMap &&
          !const {
            'plain',
            'jailbreak',
            'cot',
            'description',
            'chat',
            'persona',
            'lorebook',
            'authornote',
            'chatML',
          }.contains(e['type'])) {
        output.insert(i.clamp(0, output.length), e);
      }
    }
    json['promptTemplate'] = output;
  }
}
