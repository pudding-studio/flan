import 'dart:convert';

import 'auxiliary_prompt.dart';

/// Only the instructions are shared. The selected feature supplies the format,
/// language, generation parameters and the feature-specific input.
class SharedPrompt {
  final int? id;
  final String name;
  final List<AuxiliaryPromptMessage> messages;

  SharedPrompt({
    this.id,
    required this.name,
    required List<AuxiliaryPromptMessage> messages,
  }) : messages = List.unmodifiable(messages);

  static const slot = SharedPromptLink.slot;

  bool get valid {
    for (final english in [false, true]) {
      final count = messages.fold<int>(
        0,
        (n, m) => n + slot.allMatches(m.text(english)).length,
      );
      if (count != 1) return false;
    }
    return true;
  }

  AuxiliaryPrompt compose(AuxiliaryPrompt local) {
    final link = local.shared!;
    if (!local.key.supportsShared || link.id != id || !link.valid || !valid) {
      throw const FormatException('Invalid shared prompt link');
    }
    final english = link.english.trim().isEmpty ? link.native : link.english;
    // Substitute once, before runtime variables. user/char values are literal.
    final turns = [
      for (final m in messages)
        AuxiliaryPromptMessage(
          role: m.role,
          contentNative: m.contentNative.replaceFirst(slot, link.native),
          contentEnglish: m.text(true).replaceFirst(slot, english),
        ),
    ];
    return AuxiliaryPrompt(
      id: local.id,
      key: local.key,
      generation: local.generation,
      useEnglish: local.useEnglish,
      updatedAt: local.updatedAt,
      role: turns.first.role,
      contentNative: turns.first.contentNative,
      contentEnglish: turns.first.contentEnglish,
      additionalMessages: turns.skip(1).toList(),
    );
  }

  Map<String, Object> toMap() => {
    'name': name.trim(),
    'messages': jsonEncode([for (final message in messages) message.toMap()]),
  };

  factory SharedPrompt.fromMap(Map<String, dynamic> row) {
    final raw = jsonDecode(row['messages'] as String);
    if (row['id'] is! int ||
        (row['id'] as int) <= 0 ||
        row['name'] is! String ||
        (row['name'] as String).trim().isEmpty ||
        raw is! List ||
        raw.any((m) => m is! Map<String, dynamic>)) {
      throw const FormatException('Invalid shared prompt');
    }
    final result = SharedPrompt(
      id: row['id'],
      name: row['name'],
      messages: [
        for (final message in raw) AuxiliaryPromptMessage.fromMap(message),
      ],
    );
    if (!result.valid) throw const FormatException('Invalid format marker');
    return result;
  }
}
