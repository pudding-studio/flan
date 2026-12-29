import 'package:flutter/services.dart';
import '../database/database_helper.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/auxiliary_catalog.dart';
import '../providers/localization_provider.dart';
import '../utils/risu_system_message.dart';
import 'shared_prompt_service.dart';

/// Source metadata that tells the service how to seed a given prompt key
/// from bundled defaults. Assets follow the `<base>_<lang>.<ext>` convention
/// (with `_en`, `_ko`, `_ja`, and a no-suffix fallback). When [assetBasePath]
/// is null, [fallbackNative] / [fallbackEnglish] are used verbatim.
class _AuxiliaryPromptDefaults {
  final String? assetBasePath;
  final String fallbackNative;
  final String fallbackEnglish;

  const _AuxiliaryPromptDefaults({
    this.assetBasePath,
    this.fallbackNative = '',
    this.fallbackEnglish = '',
  });
}

/// Default translation-system prompt used before a user overrides it. Kept
/// in-code because no asset file exists for this prompt yet; the translator
/// service historically inlined it.
const String _defaultTranslationSystemPrompt =
    'You are a professional translator. Translate the user message into natural, '
    'fluent English that preserves the original meaning, tone, and formatting. '
    'CRITICAL RULES:\n'
    '- Output ONLY the translated text. No preamble, no explanation, no quotes.\n'
    '- Preserve every placeholder like {{name}}, {{user}}, {{char}}, {{agent_context}} EXACTLY as-is.\n'
    '- Preserve all markdown, XML-like tags, line breaks, and whitespace structure.\n'
    '- If the input is already in English, return it unchanged.';

/// Prepared instructions and turns in the same internal format as chat.
/// A feature always appends its own input after the editable messages.
class AuxiliaryPromptRequest {
  static final _placeholder = RegExp(r'\{\{([^{}\n]*)\}\}');
  final String systemPrompt;
  final AuxiliaryGeneration generation;
  final List<Map<String, dynamic>> _turns;

  const AuxiliaryPromptRequest.system(this.systemPrompt)
    : generation = const AuxiliaryGeneration(),
      _turns = const [];

  AuxiliaryPromptRequest._(this.systemPrompt, this._turns, this.generation);

  factory AuxiliaryPromptRequest.fromPrompt(
    AuxiliaryPrompt prompt, {
    Map<String, String> variables = const {},
    String suffix = '',
    String fallback = '',
    void Function(int index)? onBlank,
    void Function(String variable)? onUnresolved,
  }) {
    final system = <String>[];
    final turns = <Map<String, dynamic>>[];
    for (final (index, message) in prompt.messages.indexed) {
      var text = message.text(prompt.useEnglish);
      if (message.role == AuxiliaryPromptRole.user) {
        text = RisuSystemMessage.normalize(text);
      }
      if (index == 0) text += suffix;
      // Resolve the template once. User-provided values are literal text.
      text = text.replaceAllMapped(_placeholder, (match) {
        final key = match[1]!;
        final value = variables[key];
        if ((value == null || value.trim().isEmpty) &&
            !(prompt.key == AuxiliaryPromptKey.chatTranslation &&
                const {
                  'name',
                  'user',
                  'char',
                  'agent_context',
                }.contains(key))) {
          onUnresolved?.call(match[0]!);
        }
        return value ?? match[0]!;
      });
      if (text.trim().isEmpty) {
        onBlank?.call(index + 1);
        continue;
      }
      if (message.role == AuxiliaryPromptRole.system) {
        system.add(text);
      } else {
        turns.add(
          _turn(
            message.role == AuxiliaryPromptRole.assistant ? 'model' : 'user',
            text,
          ),
        );
      }
    }
    if (system.isEmpty && turns.isEmpty) {
      return AuxiliaryPromptRequest._(fallback, const [], prompt.generation);
    }
    return AuxiliaryPromptRequest._(
      system.join('\n\n'),
      turns,
      prompt.generation,
    );
  }

  static Map<String, dynamic> _turn(String role, String text) => {
    'role': role,
    'parts': [
      {'text': text},
    ],
  };

  List<Map<String, dynamic>> withUser(String text) => [
    ..._turns,
    _turn('user', text),
  ];

  List<Map<String, dynamic>> withHistory(List<Map<String, dynamic>> history) =>
      [..._turns, ...history];
}

class AuxiliaryPromptService {
  static final AuxiliaryPromptService instance = AuxiliaryPromptService._();
  AuxiliaryPromptService._();

  final DatabaseHelper _db = DatabaseHelper.instance;

  static const Map<AuxiliaryPromptKey, _AuxiliaryPromptDefaults> _defaults = {
    AuxiliaryPromptKey.flanAgentSystem: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/agent_prompts/system_prompt',
    ),
    AuxiliaryPromptKey.chatTranslation: _AuxiliaryPromptDefaults(
      fallbackNative: _defaultTranslationSystemPrompt,
      fallbackEnglish: _defaultTranslationSystemPrompt,
    ),
    AuxiliaryPromptKey.agentSummary: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/agent_summary_prompts/extraction_prompt',
    ),
    AuxiliaryPromptKey.snsGenerate: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/community_prompts/community_generate',
    ),
    AuxiliaryPromptKey.snsPostReplies: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/community_prompts/post_replies',
    ),
    AuxiliaryPromptKey.snsCommentReplies: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/community_prompts/comment_replies',
    ),
    AuxiliaryPromptKey.diaryGenerate: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/diary_prompts/diary_generate',
    ),
    AuxiliaryPromptKey.newsGenerate: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/news_prompts/news_generate',
    ),
    AuxiliaryPromptKey.newsEventGenerate: _AuxiliaryPromptDefaults(
      assetBasePath: 'assets/defaults/news_prompts/news_event_generate',
    ),
  };

  /// Load the prompt for [key], seeding from defaults on first access.
  // Read on each request. Restoring a backup can replace all rows in place.
  Future<AuxiliaryCatalog> catalog(AuxiliaryPromptKey key) async {
    final existing = await _db.readCatalog(key);
    if (existing != null) return existing;
    await _db.seedAuxiliaryPrompt(await defaultPrompt(key));
    return (await _db.readCatalog(key))!;
  }

  Future<AuxiliaryPrompt> get(
    AuxiliaryPromptKey key, {
    int? characterId,
  }) async {
    final prompt = (await catalog(key)).resolve(characterId);
    if (prompt.shared == null) return prompt;
    return SharedPromptService.resolve(prompt);
  }

  Future<AuxiliaryCatalog> edit(
    AuxiliaryPromptKey key,
    void Function(AuxiliaryCatalog) change,
  ) async {
    await catalog(key);
    return _db.updateCatalog(key, change);
  }

  Future<void> save(AuxiliaryPrompt prompt, {int presetId = 0}) async {
    if (presetId == 0) {
      await _db.upsertAuxiliaryPrompt(prompt);
    } else {
      await edit(prompt.key, (catalog) => catalog.replace(presetId, prompt));
    }
  }

  /// A direct choice from the SNS drawer creates a reusable local preset
  /// the first time. It must not switch other characters or the global preset.
  Future<AuxiliaryCatalog> assignShared(
    AuxiliaryPromptKey key,
    int characterId,
    int sharedId,
  ) async {
    final shared = (await SharedPromptService.all()).singleWhere(
      (s) => s.id == sharedId,
    );
    final source = (await catalog(key)).resolve(characterId);
    final link = await SharedPromptService.link(source, sharedId);
    return edit(key, (catalog) {
      final existing =
          [0, ...catalog.named.keys]
              .where((id) => catalog.prompt(id).shared?.id == sharedId)
              .firstOrNull;
      var name = shared.name;
      final taken =
          catalog.named.values.map((p) => p.name.toLowerCase()).toSet();
      for (var n = 2; taken.contains(name.toLowerCase()); n++) {
        name = '${shared.name} ($n)';
      }
      final id = existing ?? catalog.add(name, source.withShared(link));
      catalog.assign(id, characterId: characterId);
    });
  }

  Future<AuxiliaryPromptRequest> prepare(
    AuxiliaryPromptKey key, {
    int? characterId,
    Map<String, String> variables = const {},
    String suffix = '',
    String fallback = '',
  }) async => AuxiliaryPromptRequest.fromPrompt(
    await get(key, characterId: characterId),
    variables: variables,
    suffix: suffix,
    fallback: fallback,
  );

  Future<AuxiliaryPrompt> upsert({
    required AuxiliaryPromptKey key,
    required String contentNative,
    required String contentEnglish,
    required bool useEnglish,
    AuxiliaryPromptRole role = AuxiliaryPromptRole.system,
    List<AuxiliaryPromptMessage> additionalMessages = const [],
  }) async {
    final prompt = AuxiliaryPrompt(
      key: key,
      contentNative: contentNative,
      contentEnglish: contentEnglish,
      useEnglish: useEnglish,
      role: role,
      additionalMessages: additionalMessages,
      updatedAt: DateTime.now(),
    );
    final id = await _db.upsertAuxiliaryPrompt(prompt);
    return prompt.copyWith(id: id);
  }

  Future<AuxiliaryPrompt> resetToDefaults(AuxiliaryPromptKey key) async {
    final prompt = await defaultPrompt(key);
    final id = await _db.upsertAuxiliaryPrompt(prompt);
    return prompt.copyWith(id: id);
  }

  Future<void> resetAllToDefaults() async {
    final prompts = await Future.wait(
      AuxiliaryPromptKey.values.map(defaultPrompt),
    );
    await _db.saveAuxiliaryPrompts(prompts, clearSelections: true);
  }

  Future<AuxiliaryPrompt> defaultPrompt(AuxiliaryPromptKey key) async {
    final defaults = await loadDefaults(key);
    if (defaults.native.isEmpty && defaults.english.isEmpty) {
      throw StateError('Missing prompt asset: ${key.storageKey}');
    }
    return AuxiliaryPrompt(
      key: key,
      contentNative: defaults.native,
      contentEnglish: defaults.english,
      useEnglish: false,
      updatedAt: DateTime.now(),
    );
  }

  /// Load the default native/english bodies for [key] without touching the
  /// database. Used by the edit UI to show the built-in reference text.
  Future<({String native, String english})> loadDefaults(
    AuxiliaryPromptKey key,
  ) async {
    final defaults = _defaults[key]!;
    final native = await _loadNativeDefault(defaults);
    final english = await _loadEnglishDefault(defaults);
    return (native: native, english: english);
  }

  Future<String> _loadNativeDefault(_AuxiliaryPromptDefaults defaults) async {
    final base = defaults.assetBasePath;
    if (base == null) return defaults.fallbackNative;

    final locale =
        (await LocalizationProvider.loadEffectiveLocale()).languageCode;
    final suffixes = <String>[];
    if (locale == 'ko') {
      suffixes.addAll(['_ko', '', '_en']);
    } else if (locale == 'ja') {
      suffixes.addAll(['_ja', '', '_en']);
    } else {
      suffixes.addAll(['_en', '']);
    }
    return _loadFirstAvailable(base, suffixes, defaults.fallbackNative);
  }

  Future<String> _loadEnglishDefault(_AuxiliaryPromptDefaults defaults) async {
    final base = defaults.assetBasePath;
    if (base == null) return defaults.fallbackEnglish;
    return _loadFirstAvailable(base, ['_en', ''], defaults.fallbackEnglish);
  }

  Future<String> _loadFirstAvailable(
    String basePath,
    List<String> suffixes,
    String fallback,
  ) async {
    for (final suffix in suffixes) {
      try {
        return await rootBundle.loadString(
          '$basePath$suffix.txt',
          cache: false,
        );
      } catch (_) {
        continue;
      }
    }
    return fallback;
  }
}
