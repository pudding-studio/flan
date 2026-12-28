import 'dart:convert';

import 'prompt_parameters.dart';

/// Identifies an auxiliary (non-chat) prompt stored in `auxiliary_prompts`.
/// Each key maps 1:1 to a default asset file and a specific feature that
/// previously loaded its system prompt directly from bundled text assets.
enum AuxiliaryPromptKey {
  flanAgentSystem,
  chatTranslation,
  agentSummary,
  snsGenerate,
  snsPostReplies,
  snsCommentReplies,
  diaryGenerate,
  newsGenerate,
  newsEventGenerate,
}

extension AuxiliaryPromptKeyX on AuxiliaryPromptKey {
  bool get supportsCharacter =>
      this != AuxiliaryPromptKey.chatTranslation &&
      this != AuxiliaryPromptKey.flanAgentSystem;

  String get storageKey {
    switch (this) {
      case AuxiliaryPromptKey.flanAgentSystem:
        return 'flan_agent_system';
      case AuxiliaryPromptKey.chatTranslation:
        return 'chat_translation';
      case AuxiliaryPromptKey.agentSummary:
        return 'agent_summary';
      case AuxiliaryPromptKey.snsGenerate:
        return 'sns_generate';
      case AuxiliaryPromptKey.snsPostReplies:
        return 'sns_post_replies';
      case AuxiliaryPromptKey.snsCommentReplies:
        return 'sns_comment_replies';
      case AuxiliaryPromptKey.diaryGenerate:
        return 'diary_generate';
      case AuxiliaryPromptKey.newsGenerate:
        return 'news_generate';
      case AuxiliaryPromptKey.newsEventGenerate:
        return 'news_event_generate';
    }
  }

  static AuxiliaryPromptKey? fromStorageKey(String key) {
    for (final value in AuxiliaryPromptKey.values) {
      if (value.storageKey == key) return value;
    }
    return null;
  }
}

enum AuxiliaryPromptRole {
  system('System'),
  user('User'),
  assistant('Assistant');

  const AuxiliaryPromptRole(this.label);
  final String label;

  static AuxiliaryPromptRole parse(Object? value) {
    if (value == null) return system;
    if (value == 'model') return assistant;
    return values.firstWhere(
      (role) => role.name == value,
      orElse:
          () => throw const FormatException('Invalid auxiliary message role'),
    );
  }
}

class AuxiliaryPromptMessage {
  final AuxiliaryPromptRole role;
  final bool isOutputFormat;
  final String contentNative;
  final String contentEnglish;

  const AuxiliaryPromptMessage({
    this.role = AuxiliaryPromptRole.system,
    this.isOutputFormat = false,
    this.contentNative = '',
    this.contentEnglish = '',
  });

  String text(bool useEnglish) =>
      useEnglish && contentEnglish.trim().isNotEmpty
          ? contentEnglish
          : contentNative;

  Map<String, Object> toMap() => {
    'role': role.name,
    'is_output_format': isOutputFormat ? 1 : 0,
    'content_native': contentNative,
    'content_english': contentEnglish,
  };

  factory AuxiliaryPromptMessage.fromMap(Map<String, dynamic> map) {
    final native = map['content_native'];
    final english = map['content_english'];
    if (native is! String || english is! String || map['role'] == null) {
      throw const FormatException('Invalid auxiliary message');
    }
    return AuxiliaryPromptMessage(
      role: AuxiliaryPromptRole.parse(map['role']),
      isOutputFormat: map['is_output_format'] == 1,
      contentNative: native,
      contentEnglish: english,
    );
  }
}

class AuxiliaryGeneration {
  final String? modelId;
  final double? temperature;
  final int? maxOutputTokens;
  const AuxiliaryGeneration({
    this.modelId,
    this.temperature,
    this.maxOutputTokens,
  });

  Map<String, dynamic> toJson() => {
    if (modelId != null) 'model': modelId,
    if (temperature != null) 'temperature': temperature,
    if (maxOutputTokens != null) 'maxOutputTokens': maxOutputTokens,
  };

  factory AuxiliaryGeneration.fromJson(Map<String, dynamic> data) {
    final id = data['model'];
    final t = data['temperature'];
    final limit = data['maxOutputTokens'];
    if (id != null && (id is! String || id.trim().isEmpty) ||
        t != null && (t is! num || !t.isFinite || t < 0 || t > 2) ||
        limit != null && (limit is! int || limit < 1 || limit > 2147483647)) {
      throw const FormatException('Invalid generation settings');
    }
    return AuxiliaryGeneration(
      modelId: id,
      temperature: (t as num?)?.toDouble(),
      maxOutputTokens: limit,
    );
  }

  PromptParameters? parameters([PromptParameters? defaults]) {
    if (temperature == null && maxOutputTokens == null) return defaults;
    return (defaults ?? const PromptParameters()).copyWith(
      temperature: temperature ?? defaults?.temperature,
      maxOutputTokens: maxOutputTokens ?? defaults?.maxOutputTokens,
    );
  }
}

class AuxiliaryPrompt {
  final AuxiliaryGeneration generation;
  final int? id;
  final AuxiliaryPromptKey key;
  final List<AuxiliaryPromptMessage> messages;
  final bool useEnglish;
  final DateTime updatedAt;

  AuxiliaryPrompt({
    this.id,
    this.generation = const AuxiliaryGeneration(),
    required this.key,
    required String contentNative,
    required String contentEnglish,
    AuxiliaryPromptRole role = AuxiliaryPromptRole.system,
    bool isOutputFormat = false,
    List<AuxiliaryPromptMessage> additionalMessages = const [],
    required this.useEnglish,
    required this.updatedAt,
  }) : messages = List.unmodifiable([
         AuxiliaryPromptMessage(
           role: role,
           isOutputFormat: isOutputFormat,
           contentNative: contentNative,
           contentEnglish: contentEnglish,
         ),
         ...additionalMessages,
       ]);

  String get contentNative => messages.first.contentNative;
  String get contentEnglish => messages.first.contentEnglish;
  AuxiliaryPromptRole get role => messages.first.role;

  AuxiliaryPrompt copyWith({
    int? id,
    AuxiliaryGeneration? generation,
    AuxiliaryPromptKey? key,
    String? contentNative,
    String? contentEnglish,
    AuxiliaryPromptRole? role,
    List<AuxiliaryPromptMessage>? additionalMessages,
    bool? useEnglish,
    DateTime? updatedAt,
  }) {
    return AuxiliaryPrompt(
      id: id ?? this.id,
      generation: generation ?? this.generation,
      key: key ?? this.key,
      contentNative: contentNative ?? this.contentNative,
      contentEnglish: contentEnglish ?? this.contentEnglish,
      role: role ?? this.role,
      isOutputFormat: messages.first.isOutputFormat,
      additionalMessages: additionalMessages ?? messages.skip(1).toList(),
      useEnglish: useEnglish ?? this.useEnglish,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  // Keep the first message in the existing language columns. The remaining
  // ordered messages share one row so a save is atomic.
  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'prompt_key': key.storageKey,
    'generation': jsonEncode(generation.toJson()),
    ...messages.first.toMap(),
    'additional_messages': jsonEncode([
      for (final m in messages.skip(1)) m.toMap(),
    ]),
    'use_english': useEnglish ? 1 : 0,
    'updated_at': updatedAt.toIso8601String(),
  };

  factory AuxiliaryPrompt.fromMap(Map<String, dynamic> map) {
    final rawKey = map['prompt_key'] as String;
    final key = AuxiliaryPromptKeyX.fromStorageKey(rawKey);
    if (key == null) {
      throw FormatException('Unknown auxiliary prompt key: $rawKey');
    }
    final extra = jsonDecode((map['additional_messages'] as String?) ?? '[]');
    if (extra is! List || extra.any((m) => m is! Map<String, dynamic>)) {
      throw const FormatException('Invalid auxiliary messages');
    }
    return AuxiliaryPrompt(
      id: map['id'] as int?,
      generation: AuxiliaryGeneration.fromJson(
        jsonDecode(map['generation'] as String? ?? '{}'),
      ),
      key: key,
      contentNative: map['content_native'] as String? ?? '',
      contentEnglish: map['content_english'] as String? ?? '',
      role: AuxiliaryPromptRole.parse(map['role']),
      isOutputFormat: map['is_output_format'] == 1,
      additionalMessages: [
        for (final message in extra)
          AuxiliaryPromptMessage.fromMap(message as Map<String, dynamic>),
      ],
      useEnglish: (map['use_english'] as int? ?? 0) == 1,
      updatedAt:
          DateTime.tryParse(map['updated_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
