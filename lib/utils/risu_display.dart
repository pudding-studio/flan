import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'cbs/cbs_context.dart';
import 'cbs/cbs_parser.dart';

/// Only presentation data crosses the character-card boundary. Imported
/// triggers, input/output rewrites and executable scripts are never run.
class RisuDisplay {
  final List<_DisplayRule> _rules;
  final String styles;
  final Map<String, String> variables;

  RisuDisplay._(this._rules, this.styles, this.variables);

  static final _style = RegExp(
    r'<style\b[^>]*>([\s\S]*?)</style\s*>',
    caseSensitive: false,
  );

  /// CHARX exports keep the regex list in an RPack module next to card.json.
  /// Read only its JSON record. Binary attachments follow the length prefix.
  static Future<List?> moduleRules(Uint8List bytes) async {
    if (bytes.length < 6 || bytes[0] != 111 || bytes[1] != 0) return null;
    final n = ByteData.sublistView(bytes).getUint32(2, Endian.little);
    if (n > 4 * 1024 * 1024 || n > bytes.length - 6) return null;
    final table = await rootBundle.load('assets/risu/rpack_map.bin');
    final json = Uint8List(n);
    for (int i = 0; i < n; i++) {
      json[i] = table.getUint8(256 + bytes[i + 6]);
    }
    try {
      final decoded = jsonDecode(utf8.decode(json));
      if (decoded is! Map || decoded['type'] != 'risuModule') return null;
      final module = decoded['module'];
      if (module is Map && module['regex'] is List) {
        return module['regex'] as List;
      }
    } on FormatException {
      // An optional malformed module should not prevent opening the card.
    }
    return null;
  }

  static String? encode(Map? ext, {List? moduleRules}) {
    final rules =
        moduleRules?.isNotEmpty == true ? moduleRules : ext?['customScripts'];
    final background = ext?['backgroundHTML'];
    final defaults = ext?['defaultVariables'];
    final data = <String, dynamic>{};
    if (defaults is String && defaults.isNotEmpty && defaults.length <= 65536) {
      data['defaultVariables'] = defaults;
    }
    if (background is String && background.length <= 262144) {
      final css = _style.allMatches(background).map((m) => m[0]!).join('\n');
      if (css.isNotEmpty) data['backgroundHTML'] = css;
    }
    if (rules is List) {
      final display = <Map<String, dynamic>>[];
      int size = 0;
      for (final r in rules.whereType<Map>()) {
        if (r['type'] != 'editdisplay' || r['disabled'] == true) continue;
        final pattern = r['in'], replacement = r['out'];
        if (pattern is! String ||
            replacement is! String ||
            pattern.isEmpty ||
            pattern.length > 4096 ||
            replacement.length > 32768) {
          continue;
        }
        if (display.length >= 64 ||
            size + pattern.length + replacement.length > 262144) {
          break;
        }
        final flag = r['flag'];
        display.add({
          'type': 'editdisplay',
          'in': pattern,
          'out': replacement,
          if (flag is String &&
              flag.length <= 128 &&
              r['ableFlag'] != false) ...{
            'ableFlag': true,
            'flag': flag,
          },
        });
        size += pattern.length + replacement.length;
      }
      if (display.isNotEmpty) data['customScripts'] = display;
    }
    return data.isEmpty ? null : jsonEncode(data);
  }

  static Map<String, dynamic> extension(String? json) {
    if (json == null || json.length > 1024 * 1024) return {};
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map) {
        final filtered = encode(decoded);
        if (filtered != null) {
          return jsonDecode(filtered) as Map<String, dynamic>;
        }
      }
    } on FormatException {
      // Older or malformed metadata has no effect on normal chat.
    }
    return {};
  }

  factory RisuDisplay.parse(String? json) {
    final data = extension(json);
    final rules = <_DisplayRule>[];
    var styles = _style
        .allMatches(data['backgroundHTML'] ?? '')
        .map((m) => m[1])
        .join('\n');
    for (final script in data['customScripts'] as List? ?? const []) {
      final rule = _DisplayRule.parse(script);
      if (rule == null) continue;
      rules.add(rule);
      // Card CSS often uses {color} or <<Font>> constants. Resolve literal
      // substitutions only. Message-matching patterns never run over CSS.
      final pattern = script['in'] as String;
      if (RegExp(r'^(?:\{[\w-]+\}|<<[\w-]+>>)$').hasMatch(pattern) &&
          rule.replacement.length <= 96 &&
          !rule.replacement.contains(pattern)) {
        final hits = pattern.allMatches(styles).length;
        if (styles.length + hits * rule.replacement.length <= 262144) {
          styles = styles.replaceAll(pattern, rule.replacement);
        }
      }
    }
    return RisuDisplay._(
      rules,
      styles,
      cbsParseKeyValue(data['defaultVariables']),
    );
  }

  String apply(String input, CbsContext context, {int index = -1}) {
    if (input.isEmpty || input.length > 32768) return input;
    var text = input;
    for (final rule in _rules) {
      text = rule.apply(text);
      if (text.length > 65536) return input;
    }
    if (!text.contains('{{')) return text;
    try {
      final result = CbsParser.render(
        text,
        CbsRun(context, chatId: index, displaying: true, rmVar: true),
      );
      return result.length <= 65536 ? result : input;
    } on Exception {
      return input;
    }
  }
}

class _DisplayRule {
  final RegExp regex;
  final String replacement;
  final bool global;

  _DisplayRule(this.regex, this.replacement, this.global);

  static final _capture = RegExp(r'\$(\$|&|\d{1,2})');

  static _DisplayRule? parse(Map data) {
    final pattern = data['in'] as String;
    final flags = (data['flag'] as String? ?? 'g').replaceAll(
      RegExp(r'<[^>]*>'),
      '',
    );
    final replacement = data['out'] as String;
    // No dynamic pattern evaluation, zero-length insertions, backreferences
    // in patterns, or repeated capture groups from imported cards.
    if (pattern.contains('{{') ||
        replacement.contains('{{button::') ||
        RegExp(r'\\[1-9]|\\k<|\)[+*{]|\{\d|\(\?(?!:)|\(\*').hasMatch(pattern)) {
      return null;
    }
    // Bound optional and ambiguous runs. Exclude common delimited fields
    // such as ([^|]*) \|, where the next separator terminates the field.
    final shape = pattern
        .replaceAll(r'(?:', '(')
        .replaceAll(RegExp(r'\(\[\^([|/])\]\*\)\s*\\?\1'), 'field')
        .replaceAll(RegExp(r'\\s[*+](?=[A-Za-z$(<])'), ' ')
        .replaceAll(RegExp(r'\\.'), 'x');
    if (RegExp(r'[+*]').allMatches(shape).length > 3 ||
        '?'.allMatches(shape).length > 12 ||
        RegExp(r'([^\s])[+*]\??\1[+*]').hasMatch(shape)) {
      return null;
    }
    try {
      final regex = RegExp(
        pattern,
        caseSensitive: !flags.contains('i'),
        multiLine: flags.contains('m'),
        dotAll: flags.contains('s'),
        unicode: flags.contains('u'),
      );
      if (regex.hasMatch('')) return null;
      return _DisplayRule(regex, replacement, flags.contains('g'));
    } on FormatException {
      return null;
    }
  }

  String apply(String text) {
    final moveTop = replacement.startsWith('@@move_top ');
    final moveBottom = replacement.startsWith('@@move_bottom ');
    if (replacement.startsWith('@@') && !moveTop && !moveBottom) return text;
    final template = replacement.replaceFirst(
      RegExp(r'^@@move_(top|bottom) '),
      '',
    );
    final output = StringBuffer();
    var start = 0;
    var count = 0;
    for (final match in regex.allMatches(text)) {
      if (match.start == match.end || ++count > 256) return text;
      var remaining = 65536 - output.length - template.length;
      final value = template.replaceAllMapped(_capture, (part) {
        final code = part[1]!;
        if (code == r'$') return r'$';
        if (remaining < 0) return '';
        final group = code == '&' ? 0 : int.parse(code);
        final capture =
            group <= match.groupCount ? match[group] ?? '' : part[0]!;
        remaining -= capture.length;
        return capture;
      });
      if (remaining < 0) return text;
      if (moveTop || moveBottom) {
        final rest = text.replaceRange(match.start, match.end, '');
        return moveTop ? '$value\n$rest' : '$rest\n$value';
      }
      output
        ..write(text.substring(start, match.start))
        ..write(value);
      if (output.length > 65536) return text;
      start = match.end;
      if (!global) break;
    }
    if (count == 0) return text;
    return (output..write(text.substring(start))).toString();
  }
}
