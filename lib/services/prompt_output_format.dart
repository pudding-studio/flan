import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/chat/summary_prompt_item.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/prompt_item.dart';
import 'auxiliary_prompt_service.dart';

typedef _Message = AuxiliaryPromptMessage;
typedef _Parts = ({String body, String format});

/// A format is an ordinary editable item. Only log imports move it to the end.
/// Old prompts can have the instructions and the format in one System item.
class PromptOutputFormat {
  final AuxiliaryPromptKey? key;
  final String? name;
  final AuxiliaryPromptMessage fallback;

  final bool isSummary;
  PromptOutputFormat._(
    this.key,
    this.name,
    this.fallback, {
    this.isSummary = false,
  });

  static final _summary = RegExp(
    r'^(?:#{1,6}[ \t]*)?(?:요약 형식|요약 포맷|summary format|要約形式)[ \t]*[:：]?[ \t]*\r?$',
    multiLine: true,
    caseSensitive: false,
  );

  static Future<PromptOutputFormat> summary() async {
    final defaults = await SummaryPromptItem.loadDefaultItems();
    final item = defaults.firstWhere((i) => _summary.hasMatch(i.content));
    return PromptOutputFormat._(
      null,
      item.name,
      _Message(contentNative: item.content, isOutputFormat: true),
      isSummary: true,
    );
  }

  RegExp get _mainHeading => isSummary ? _summary : _status;

  static final _status = RegExp(
    r'^(?:#{1,6}[ \t]*)?(?:상태창|상태 창|status window|status panel|ステータスウィンドウ)[ \t]*[:：]?[ \t]*\r?$',
    multiLine: true,
    caseSensitive: false,
  );
  static final _format = RegExp(
    r'^(?:#{1,6}[ \t]*)?(?:output format|response format|format|출력 형식|응답 형식|형식|出力形式|形式)[ \t]*[:：]?[ \t]*\r?$',
    multiLine: true,
    caseSensitive: false,
  );

  static Future<PromptOutputFormat> main(String locale) async {
    Future<PromptItem> load(String lang) async {
      final data =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/defaults/chat_prompts/gemini_flan_$lang.json',
                ),
              )
              as Map;
      final items = data['standaloneItems'] as List;
      return items
          .cast<Map<String, dynamic>>()
          .map(PromptItem.fromJson)
          .firstWhere((item) => _status.hasMatch(item.content));
    }

    final en = await load('en');
    final native = locale == 'ko' || locale == 'ja' ? await load(locale) : en;
    return PromptOutputFormat._(
      null,
      native.name,
      _Message(
        contentNative: native.content,
        contentEnglish: en.content,
        isOutputFormat: true,
      ),
    );
  }

  static Future<PromptOutputFormat> auxiliary(AuxiliaryPromptKey key) async {
    final source = await AuxiliaryPromptService.instance.loadDefaults(key);
    final helper = PromptOutputFormat._(key, null, const _Message());
    String requiredPart(String text) {
      final part = helper._split(text).format;
      return part.isEmpty ? text : part;
    }

    return PromptOutputFormat._(
      key,
      null,
      _Message(
        isOutputFormat: true,
        contentNative: requiredPart(source.native),
        contentEnglish: requiredPart(source.english),
      ),
    );
  }

  _Parts _split(String text, {bool fromLog = false}) {
    int start;
    int end = text.length;
    void stopAt(Pattern boundary, int from) {
      final stop = text.indexOf(boundary, from);
      if (stop >= 0 && stop < end) end = stop;
    }

    switch (key) {
      case null:
        start = _mainHeading.firstMatch(text)?.start ?? -1;
        if (!isSummary &&
            start < 0 &&
            text.contains('【📍|') &&
            text.contains('【📅|YYYY')) {
          start = text.indexOf('【📍|');
        }
        if (start >= 0) stopAt(RegExp(r'\n#{1,2}[ \t]+'), start + 1);
        if (!isSummary && fromLog && start >= 0) {
          // A rendered status contains the actual user's name. Exact matching
          // won't find it, and the following paragraph may have no heading.
          final tags = text.indexOf('【📍|', start);
          if (tags >= 0) stopAt(RegExp(r'\r?\n[ \t]*\r?\n'), tags);
        }
      case AuxiliaryPromptKey.flanAgentSystem:
        start = text.indexOf('## Available Tools');
        if (start < 0) start = text.indexOf('## How to Use Tools');
        if (start >= 0) stopAt('\n## Language Rules', start);
      case AuxiliaryPromptKey.chatTranslation:
        start = text.indexOf('CRITICAL RULES:');
      case AuxiliaryPromptKey.agentSummary:
        start = _format.firstMatch(text)?.start ?? -1;
        if (start >= 0) stopAt('\n## Guidelines', start);
      default:
        start = _format.firstMatch(text)?.start ?? -1;
        final tag = switch (key) {
          AuxiliaryPromptKey.snsGenerate => '[Post]',
          AuxiliaryPromptKey.snsPostReplies ||
          AuxiliaryPromptKey.snsCommentReplies => '[Comment]',
          AuxiliaryPromptKey.diaryGenerate => '[Diary]',
          _ => '[Article]',
        };
        final example = text.indexOf(tag);
        if (start < 0 && example >= 0 && text.contains("|Content:")) {
          start = example;
        }
        if (start >= 0) {
          stopAt(RegExp(r'\n#{1,2}[ \t]+'), start + 1);
          // Bundled community prompts put the timestamp and output language
          // requirements in the rules paragraph immediately after the schema.
          if (example >= start) {
            final paragraph = RegExp(r'\r?\n[ \t]*\r?\n');
            final gap = text.indexOf(paragraph, example);
            if (gap >= 0) {
              final next = text.substring(gap).trimLeft();
              if (RegExp(
                r'^(Rules|규칙|ルール)[:：]',
                caseSensitive: false,
              ).hasMatch(next)) {
                stopAt(paragraph, text.length - next.length);
              } else if (gap < end) {
                end = gap;
              }
            }
          }
        }
    }
    if (start < 0) return (body: text, format: '');
    return (
      body: text.replaceRange(start, end, '').trim(),
      format: text.substring(start, end).trim(),
    );
  }

  ({AuxiliaryPromptMessage? body, AuxiliaryPromptMessage? format}) partition(
    AuxiliaryPromptMessage message, {
    String? itemName,
  }) {
    if (message.isOutputFormat ||
        key == null && _mainHeading.hasMatch(itemName?.trim() ?? '')) {
      return (body: null, format: message);
    }
    final a = _split(message.contentNative), b = _split(message.contentEnglish);
    if (a.format.isEmpty && b.format.isEmpty ||
        message.role != AuxiliaryPromptRole.system &&
            !_hasSchema(a.format) &&
            !_hasSchema(b.format)) {
      return (body: message, format: null);
    }
    final onlyFormat = a.body.trim().isEmpty && b.body.trim().isEmpty;
    return (
      body:
          onlyFormat
              ? null
              : _Message(
                role: message.role,
                contentNative: a.body,
                contentEnglish: b.body,
              ),
      format: _Message(
        role: message.role,
        isOutputFormat: true,
        contentNative: a.format.isEmpty ? fallback.contentNative : a.format,
        contentEnglish: b.format.isEmpty ? fallback.contentEnglish : b.format,
      ),
    );
  }

  /// A copied API request can contain the same format already merged into the
  /// system instruction. Prefer the current editor's version, including edits.
  List<PromptItem> incoming(
    List<PromptItem> messages,
    Iterable<AuxiliaryPromptMessage> kept,
  ) {
    final known = <String>{
      for (final m in [fallback, ...kept]) ...[
        m.contentNative.trim(),
        m.contentEnglish.trim(),
      ],
    }..remove('');
    final longestFirst =
        known.toList()..sort((a, b) => b.length.compareTo(a.length));
    String clean(PromptRole role, String text) {
      if (text.isEmpty) return text;
      if (role == PromptRole.system ||
          known.contains(text) && _hasSchema(text)) {
        for (final block in longestFirst) {
          if (text == block || block.contains('\n') && text.contains(block)) {
            text = text.replaceAll(block, '').trim();
          }
        }
        final part = _split(text, fromLog: true);
        if (part.format.isNotEmpty && _hasSchema(part.format)) text = part.body;
      }
      return text;
    }

    final result = <PromptItem>[];
    for (final item in messages) {
      final native = clean(item.role, item.content);
      final english = clean(item.role, item.contentEnglish ?? '');
      if (native.trim().isEmpty && english.trim().isEmpty) continue;
      // Copy only the chosen content. IDs, folder links and conditions belong
      // to the source prompt and must never leak into a different draft.
      result.add(
        PromptItem(
          role: item.role,
          name: item.name,
          content: native,
          contentEnglish: english,
        ),
      );
    }
    return result;
  }

  bool _hasSchema(String text) => switch (key) {
    null when isSummary =>
      _summary.hasMatch(text) && text.contains('<example>'),
    null => text.contains('【📍|') && text.contains('【📅|'),
    AuxiliaryPromptKey.snsGenerate =>
      text.contains('[Post]') && text.contains('[Comment]'),
    AuxiliaryPromptKey.snsPostReplies ||
    AuxiliaryPromptKey.snsCommentReplies => text.contains('[Comment]'),
    AuxiliaryPromptKey.diaryGenerate => text.contains('[Diary]'),
    AuxiliaryPromptKey.newsGenerate ||
    AuxiliaryPromptKey.newsEventGenerate => text.contains('[Article]'),
    AuxiliaryPromptKey.flanAgentSystem => text.contains('```tool_call'),
    AuxiliaryPromptKey.chatTranslation => text.contains(
      'Output ONLY the translated text',
    ),
    AuxiliaryPromptKey.agentSummary =>
      text.contains('"_action"') && text.contains('"episodes"'),
  };

  List<AuxiliaryPromptMessage> mergeAuxiliary({
    required List<AuxiliaryPromptMessage> existing,
    required List<PromptItem> messages,
    required bool english,
    required bool overwrite,
    int? at,
    bool insertAfter = false,
  }) {
    final before = <_Message>[], after = <_Message>[], kept = <_Message>[];
    for (final (index, m) in existing.indexed) {
      final parts = partition(m);
      if (parts.format case final f?) kept.add(f);
      if (!overwrite && parts.body != null && (at != index || insertAfter)) {
        (at == null || index <= at ? before : after).add(parts.body!);
      }
    }
    if (kept.isEmpty) kept.add(fallback);
    final added = [
      for (final item in incoming(messages, kept))
        _Message(
          role: AuxiliaryPromptRole.parse(item.role.name),
          contentNative: item.content,
          contentEnglish: item.contentEnglish ?? '',
        ),
    ];
    if (added.isEmpty) return existing;
    if (!overwrite && at != null && !insertAfter) {
      final previous = partition(existing[at]).body;
      if (previous != null) {
        final first = added.first;
        added[0] = _Message(
          role: first.role,
          contentNative: english ? previous.contentNative : first.contentNative,
          contentEnglish:
              english ? first.contentEnglish : previous.contentEnglish,
        );
      }
    }
    return [...before, ...added, ...after, ...kept];
  }
}
