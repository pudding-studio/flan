import 'dart:convert';
import 'dart:typed_data';

import '../models/prompt/auxiliary_catalog.dart';
import '../models/prompt/auxiliary_prompt.dart';

/// Share only this draft. Do not include the model object, credentials,
/// version history, database identifiers, or character assignments.
class AuxiliaryPresetTransfer {
  static const _format = 'flan.auxiliary-preset';
  static Uint8List encode(String name, AuxiliaryPrompt prompt) =>
      Uint8List.fromList(
        utf8.encode(
          const JsonEncoder.withIndent('  ').convert({
            'format': _format,
            'version': 1,
            'name': name,
            'feature': prompt.key.storageKey,
            'useEnglish': prompt.useEnglish,
            'messages': [for (final m in prompt.messages) m.toMap()],
            'generation': prompt.generation.toJson(),
          }),
        ),
      );

  static NamedPrompt decode(Uint8List bytes, AuxiliaryPromptKey key) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic> ||
        data['format'] != _format ||
        data['version'] != 1 ||
        data['feature'] != key.storageKey ||
        data['useEnglish'] is! bool ||
        data['generation'] is! Map<String, dynamic> ||
        data['messages'] is! List ||
        data['name'] is! String ||
        (data['name'] as String).trim().isEmpty) {
      throw const FormatException('Invalid preset file');
    }
    final raw = data['messages'] as List;
    if (raw.isEmpty || raw.any((m) => m is! Map<String, dynamic>)) {
      throw const FormatException('Invalid message list');
    }
    final messages = raw.map((m) => AuxiliaryPromptMessage.fromMap(m)).toList();
    final first = messages.first;
    return (
      name: (data['name'] as String).trim(),
      prompt: AuxiliaryPrompt(
        key: key,
        contentNative: first.contentNative,
        contentEnglish: first.contentEnglish,
        role: first.role,
        isOutputFormat: first.isOutputFormat,
        additionalMessages: messages.skip(1).toList(),
        generation: AuxiliaryGeneration.fromJson(data['generation']),
        useEnglish: data['useEnglish'],
        updatedAt: DateTime.now(),
      ),
    );
  }
}
