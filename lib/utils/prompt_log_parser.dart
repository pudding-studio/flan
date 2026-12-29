import 'dart:convert';

import '../models/prompt/auxiliary_prompt.dart';
import 'risu_system_message.dart';

typedef LogMessage = ({AuxiliaryPromptRole role, String text});

/// Extract text turns only. Never put HTTP headers, request settings, tool
/// payloads or binary parts into the editable instructions.
class PromptLog {
  final List<LogMessage> messages = [];
  bool skipped = false;
  bool structured = false;

  static const _roles = {
    'system': AuxiliaryPromptRole.system,
    'developer': AuxiliaryPromptRole.system,
    '시스템': AuxiliaryPromptRole.system,
    'システム': AuxiliaryPromptRole.system,
    'user': AuxiliaryPromptRole.user,
    'human': AuxiliaryPromptRole.user,
    '사용자': AuxiliaryPromptRole.user,
    '유저': AuxiliaryPromptRole.user,
    'ユーザー': AuxiliaryPromptRole.user,
    'assistant': AuxiliaryPromptRole.assistant,
    'model': AuxiliaryPromptRole.assistant,
    'bot': AuxiliaryPromptRole.assistant,
    'char': AuxiliaryPromptRole.assistant,
    'ai': AuxiliaryPromptRole.assistant,
    '어시스턴트': AuxiliaryPromptRole.assistant,
    '모델': AuxiliaryPromptRole.assistant,
    '캐릭터': AuxiliaryPromptRole.assistant,
    'アシスタント': AuxiliaryPromptRole.assistant,
    'モデル': AuxiliaryPromptRole.assistant,
  };

  static final _heading = RegExp(
    r'^\s*(?:#{1,6}\s+)?(?:\*\*)?(?:role\s*[:：]\s*)?'
    r'(?:\[([^\]\n]{1,24})\]|([\w가-힣ァ-ヿ]{1,24}))'
    r'(?:\*\*)?\s*(?:[:：]\s*(?:\*\*)?\s*(.*)|\s+(.+))?$',
    caseSensitive: false,
  );
  static final _chatML = RegExp(
    r'<\|im_start\|>\s*([a-z]+)(?:<\|im_sep\|>|\s+)',
    caseSensitive: false,
  );

  static PromptLog parse(String raw) {
    final log = PromptLog();
    var text = raw.trim().replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (text.startsWith('```') && text.endsWith('```') && text.contains('\n')) {
      final i = text.indexOf('\n');
      if (i < text.length - 3) {
        text = text.substring(i + 1, text.length - 3).trim();
      }
    }
    // Flan copies POST, redacted request headers, then the JSON body.
    if (RegExp(r'^POST\s+', caseSensitive: false).hasMatch(text)) {
      final body = RegExp(r'^[ \t]*[\[{]', multiLine: true).firstMatch(text);
      if (body == null) return log;
      text = text.substring(body.start).trimLeft();
    }
    if (text.startsWith('{') || RegExp(r'^\[\s*[\{\[]').hasMatch(text)) {
      log.structured = true;
      try {
        log._json(jsonDecode(text), 0);
      } on FormatException {
        return PromptLog();
      }
    } else if (text.startsWith('<|im_start|>')) {
      log.structured = true;
      final headers = _chatML.allMatches(text).toList();
      for (final (i, m) in headers.indexed) {
        final end = i + 1 < headers.length ? headers[i + 1].start : text.length;
        final value = text
            .substring(m.end, end)
            .trim()
            .replaceFirst(RegExp(r'<\|im_end\|>$'), '');
        log._add(_roles[m[1]!.toLowerCase()], value);
      }
    } else {
      log._lines(text);
    }
    return log;
  }

  void _add(AuxiliaryPromptRole? role, String value) {
    if (role == null || value.trim().isEmpty) {
      skipped = true;
      return;
    }
    messages.add((role: role, text: value.trim()));
  }

  void _json(Object? value, int depth) {
    if (depth > 4) throw const FormatException();
    if (value is String) {
      _json(jsonDecode(value), depth + 1);
    } else if (value is List) {
      for (final item in value) {
        _turn(item);
      }
    } else if (value is Map) {
      final system =
          value['systemInstruction'] ??
          value['system_instruction'] ??
          value['system'] ??
          value['systemPrompt'];
      if (system != null) _add(AuxiliaryPromptRole.system, _text(system));
      final turns = value['messages'] ?? value['contents'] ?? value['input'];
      if (turns is List) {
        _json(turns, depth + 1);
      } else if (value.containsKey('role')) {
        _turn(value);
      } else if (value['body'] != null || value['request'] != null) {
        _json(value['body'] ?? value['request'], depth + 1);
      } else if (value['choices'] is List || value['candidates'] is List) {
        final candidates =
            value['choices'] is List
                ? value['choices'] as List
                : value['candidates'] as List;
        final first = candidates.firstOrNull;
        if (first is Map) _turn(first['message'] ?? first['content']);
        if (candidates.length > 1) skipped = true;
      }
    }
  }

  void _turn(Object? item) {
    if (item is! Map || item['role'] is! String) {
      skipped = true;
      return;
    }
    final role = _roles[(item['role'] as String).trim().toLowerCase()];
    _add(role, _text(item['content'] ?? item['parts'] ?? item['text']));
  }

  String _text(Object? data) {
    if (data is Map && data['parts'] is List) data = data['parts'];
    final result = <String>[];
    for (final part in data is List ? data : [data]) {
      if (part is String) {
        result.add(part);
      } else if (part is Map &&
          part['thought'] != true &&
          const {
            null,
            'text',
            'input_text',
            'output_text',
          }.contains(part['type']) &&
          part['text'] is String) {
        result.add(part['text'] as String);
      } else {
        skipped = true;
      }
    }
    return result.join('\n');
  }

  void _lines(String text) {
    AuxiliaryPromptRole? role;
    final lines = <String>[];
    String? fence;
    var skippingTool = false;
    var explicitRole = false;
    for (final line in text.split('\n')) {
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
        final marker = trimmed.substring(0, 3);
        fence = fence == marker ? null : fence ?? marker;
      }
      final m = fence == null ? _heading.firstMatch(line) : null;
      final name = (m?[1] ?? m?[2])?.trim().toLowerCase();
      final next = _roles[name];
      // A sentence starting with "User ..." is not a role label.
      final tool = name == 'tool' || name == 'function';
      if ((next != null || tool) && (m![4] == null || m[1] != null)) {
        if (role != null) _add(role, lines.join('\n'));
        skippingTool = tool;
        if (tool) skipped = true;
        explicitRole = trimmed.toLowerCase().startsWith('role:');
        role = next;
        lines.clear();
        final inline = m[3] ?? m[4] ?? '';
        final body =
            next == AuxiliaryPromptRole.system
                ? RisuSystemMessage.normalize(inline, hasSystemRole: true)
                : inline;
        if (body.isNotEmpty) lines.add(body);
      } else if (role != null) {
        if (explicitRole && lines.isEmpty) {
          lines.add(
            line.replaceFirst(
              RegExp(r'^\s*content[:：]\s*', caseSensitive: false),
              '',
            ),
          );
        } else {
          lines.add(line);
        }
      } else if (!skippingTool && trimmed.isNotEmpty) {
        // Do not accidentally split ordinary prose quoting a transcript.
        return;
      }
    }
    if (role != null) _add(role, lines.join('\n'));
  }
}
