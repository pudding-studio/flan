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
  bool get supportsShared => switch (this) {
    AuxiliaryPromptKey.snsGenerate ||
    AuxiliaryPromptKey.snsPostReplies ||
    AuxiliaryPromptKey.snsCommentReplies ||
    AuxiliaryPromptKey.newsGenerate ||
    AuxiliaryPromptKey.newsEventGenerate ||
    AuxiliaryPromptKey.diaryGenerate => true,
    _ => false,
  };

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
  final double? topP;
  final int? topK;
  final double? presencePenalty;
  final double? frequencyPenalty;
  const AuxiliaryGeneration({
    this.modelId,
    this.temperature,
    this.maxOutputTokens,
    this.topP,
    this.topK,
    this.presencePenalty,
    this.frequencyPenalty,
  });

  Map<String, dynamic> toJson() => {
    if (modelId != null) 'model': modelId,
    if (temperature != null) 'temperature': temperature,
    if (maxOutputTokens != null) 'maxOutputTokens': maxOutputTokens,
    if (topP != null) 'topP': topP,
    if (topK != null) 'topK': topK,
    if (presencePenalty != null) 'presencePenalty': presencePenalty,
    if (frequencyPenalty != null) 'frequencyPenalty': frequencyPenalty,
  };

  factory AuxiliaryGeneration.fromJson(Map<String, dynamic> data) {
    final id = data['model'];
    final t = data['temperature'];
    final limit = data['maxOutputTokens'];
    final k = data['topK'];
    double? number(String key, num min, num max) {
      final value = data[key];
      if (value == null) return null;
      if (value is! num || !value.isFinite || value < min || value > max) {
        throw FormatException('Invalid generation setting $key');
      }
      return value.toDouble();
    }

    if (id != null && (id is! String || id.trim().isEmpty) ||
        t != null && (t is! num || !t.isFinite || t < 0 || t > 2) ||
        k != null && (k is! int || k < 1 || k > 100) ||
        limit != null && (limit is! int || limit < 1 || limit > 2147483647)) {
      throw const FormatException('Invalid generation settings');
    }
    return AuxiliaryGeneration(
      modelId: id,
      temperature: (t as num?)?.toDouble(),
      maxOutputTokens: limit,
      topP: number('topP', 0, 1),
      topK: k,
      presencePenalty: number('presencePenalty', -2, 2),
      frequencyPenalty: number('frequencyPenalty', -2, 2),
    );
  }

  PromptParameters? parameters([PromptParameters? defaults]) {
    if (temperature == null &&
        maxOutputTokens == null &&
        topP == null &&
        topK == null &&
        presencePenalty == null &&
        frequencyPenalty == null) {
      return defaults;
    }
    return (defaults ?? const PromptParameters()).copyWith(
      temperature: temperature ?? defaults?.temperature,
      maxOutputTokens: maxOutputTokens ?? defaults?.maxOutputTokens,
      topP: topP ?? defaults?.topP,
      topK: topK ?? defaults?.topK,
      presencePenalty: presencePenalty ?? defaults?.presencePenalty,
      frequencyPenalty: frequencyPenalty ?? defaults?.frequencyPenalty,
    );
  }
}

/// The original messages stay in the feature preset. Removing the link
/// restores them without modifying any of the other presets.
class SharedPromptLink {
  final int id;
  final String native;
  final String english;

  const SharedPromptLink(this.id, this.native, this.english);

  bool get valid =>
      id > 0 &&
      native.trim().isNotEmpty &&
      !native.contains(slot) &&
      !english.contains(slot);

  static const slot = '{{format}}';

  String encode() {
    if (!valid) throw const FormatException('Invalid shared format');
    return jsonEncode({'id': id, 'native': native, 'english': english});
  }

  factory SharedPromptLink.decode(String raw) {
    final value = jsonDecode(raw);
    if (value is! Map ||
        value['id'] is! int ||
        value['native'] is! String ||
        value['english'] is! String) {
      throw const FormatException('Invalid shared prompt');
    }
    final link = SharedPromptLink(
      value['id'],
      value['native'],
      value['english'],
    );
    if (!link.valid) throw const FormatException('Invalid shared format');
    return link;
  }
}

class AuxiliaryPrompt {
  final SharedPromptLink? shared;
  final AuxiliaryGeneration generation;
  final int? id;
  final AuxiliaryPromptKey key;
  final List<AuxiliaryPromptMessage> messages;
  final bool useEnglish;
  final DateTime updatedAt;

  AuxiliaryPrompt({
    this.id,
    this.shared,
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
      shared: shared,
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

  AuxiliaryPrompt withShared(SharedPromptLink? link) => AuxiliaryPrompt(
    id: id,
    key: key,
    shared: link,
    role: role,
    isOutputFormat: messages.first.isOutputFormat,
    contentNative: contentNative,
    contentEnglish: contentEnglish,
    additionalMessages: messages.skip(1).toList(),
    generation: generation,
    useEnglish: useEnglish,
    updatedAt: DateTime.now(),
  );

  // Keep the first message in the existing language columns. The remaining
  // ordered messages share one row so a save is atomic.
  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'prompt_key': key.storageKey,
    'shared_prompt': shared?.encode(),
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
    if (map['shared_prompt'] != null &&
        (!key.supportsShared || map['shared_prompt'] is! String)) {
      throw const FormatException('Invalid feature for shared prompt');
    }
    final extra = jsonDecode((map['additional_messages'] as String?) ?? '[]');
    if (extra is! List || extra.any((m) => m is! Map<String, dynamic>)) {
      throw const FormatException('Invalid auxiliary messages');
    }
    return AuxiliaryPrompt(
      id: map['id'] as int?,
      shared:
          map['shared_prompt'] == null
              ? null
              : SharedPromptLink.decode(map['shared_prompt'] as String),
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
