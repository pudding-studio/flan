import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'cbs/cbs_context.dart';
import 'cbs/cbs_parser.dart';
import 'risu_script.dart';

/// Render rules are separate from the bounded, card-local action interpreter.
class RisuDisplay {
  final List<_DisplayRule> _rules;
  final String styles;
  final Map<String, String> variables;

  final RisuScript script;
  RisuDisplay._(this._rules, this.styles, this.variables, this.script);

  String stylesFor(CbsContext context, double width) {
    if (!styles.contains('{{')) return styles;
    return CbsParser.render(
      styles,
      CbsRun(
        context.withKeywords({'screen_width': width.round().toString()}),
        displaying: true,
        rmVar: true,
      ),
    );
  }

  static final _style = RegExp(
    r'<style\b[^>]*>([\s\S]*?)</style\s*>',
    caseSensitive: false,
  );

  /// CHARX exports keep the regex list in an RPack module next to card.json.
  /// Read only its JSON record. Binary attachments follow the length prefix.
  static Future<Map?> readModule(Uint8List bytes) async {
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
      if (module is Map) return module;
    } on FormatException {
      // An optional malformed module should not prevent opening the card.
    }
    return null;
  }

  static Future<List?> moduleRules(Uint8List bytes) async {
    final rules = (await readModule(bytes))?['regex'];
    return rules is List ? rules : null;
  }

  static Iterable<Map> _effects(Object? triggers) sync* {
    if (triggers is! List) return;
    for (final trigger in triggers.whereType<Map>()) {
      final effects = trigger['effect'];
      final guards = trigger['conditions'];
      if (trigger['disabled'] == true ||
          effects is! List ||
          guards is List && guards.isNotEmpty) {
        continue;
      }
      yield* effects.whereType<Map>().where(
        (effect) => effect['disabled'] != true,
      );
    }
  }

  static const _events = {
    'start': 'onStart', 'input': 'onInput', 'output': 'onOutput',
  };

  static bool _assignment(Map e) => e['type']=='v2SetVar' &&
      (e['indent']??0)==0 && (e['valueType']??'value')=='value' &&
      e['var'] is String && RisuScript.identifier.hasMatch(e['var']) &&
      e['value'] is String && (e['value'] as String).length<=4096 &&
      const {'=', '+=','-=','*=','/='}.contains(e['operator']);

  static bool hasUnsupportedEffects(Object? triggers) {
    if(triggers is! List)return false;
    for(final t in triggers.whereType<Map>()){
      if(t['disabled']==true)continue;
      if(t['conditions'] is List && (t['conditions'] as List).isNotEmpty)return true;
      for(final e in _effects([t])){
        if(_assignment(e) && _events.containsKey(t['type']))continue;
        if(!const {'triggerlua','triggerjs','triggercode'}.contains(e['type']))return true;
      }
    }
    return false;
  }

  static String? encode(
    Map? ext, {
    List? moduleRules,
    List? moduleTriggers,
    Iterable<String> greetings = const [],
  }) {
    final rules =
        moduleRules?.isNotEmpty == true ? moduleRules : ext?['customScripts'];
    final background = ext?['backgroundHTML'];
    final defaults = ext?['defaultVariables'];
    final data = <String, dynamic>{};
    final actions = <Map<String, String>>[];
    int bytes = 0;
    void addCode(String type, Object? source) {
      if (source is! String ||
          source.isEmpty ||
          bytes + source.length > 131072 ||
          actions.length >= 24 ||
          (!source.contains('function') && !source.contains('=>'))) {
        return;
      }
      actions.add({'type': type, 'code': source});
      bytes += source.length;
    }

    for (final effect in _effects(
      moduleTriggers?.isNotEmpty == true
          ? moduleTriggers
          : ext?['triggerscript'],
    )) {
      final type = effect['type'];
      if (type == 'triggerlua' ||
          type == 'triggercode' ||
          type == 'triggerjs') {
        addCode(type as String, effect['code']);
      }
    }
    // Only collect declarations from the imported card. Script tags in live
    // chat messages are removed by the markup filter and are never registered.
    final scripts = RegExp(
      r'<script\b[^>]*>([\s\S]*?)</script\s*>',
      caseSensitive: false,
    );
    final handlers = RegExp(
      r'<button\b[^<>]*\bonclick\s*=',
      caseSensitive: false,
    );
    var inline = ext?['flanInlineControls'] == true;
    final seen = {for (final entry in actions) entry['code']};
    void declarations(String markup) {
      if (markup.length > 262144) return;
      if (handlers.hasMatch(markup)) inline = true;
      for (final tag in scripts.allMatches(markup)) {
        if (seen.add(tag[1])) addCode('triggercode', tag[1]);
      }
    }

    if (background is String) declarations(background);
    for (final greeting in greetings.take(64)) {
      declarations(greeting);
    }
    if (rules is List) {
      for (final rule in rules.whereType<Map>().take(64)) {
        if (rule['type'] == 'editdisplay' &&
            rule['disabled'] != true &&
            rule['out'] is String &&
            (rule['out'] as String).length <= 32768) {
          declarations(rule['out']);
        }
      }
    }
    if (inline && actions.isEmpty) data['flanInlineControls'] = true;
    if (actions.isNotEmpty) {
      data['triggerscript'] = [
        {'type': 'start', 'conditions': [], 'effect': actions},
      ];
    }
    final triggers=moduleTriggers?.isNotEmpty==true?moduleTriggers:ext?['triggerscript'];
    if(triggers is List){
      for(final trigger in triggers.whereType<Map>().take(64)){
        if(!_events.containsKey(trigger['type']))continue;
        final effects=_effects([trigger]).take(65).toList();
        if(effects.isEmpty||effects.length>64||!effects.every(_assignment))continue;
        final size=jsonEncode(effects).length;
        if(size+bytes>131072)break;
        bytes+=size;
        (data['triggerscript']??=<Map<String,dynamic>>[]).add({
          'type':trigger['type'],'conditions':[],'effect':effects,
        });
      }
    }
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
    final defaults = cbsParseKeyValue(data['defaultVariables']);
    return RisuDisplay._(
      rules,
      styles,
      defaults,
      RisuScript(defaults, [
        for(final trigger in (data['triggerscript'] as List? ?? const []))
          for(final effect in _effects([trigger]))
            if(_assignment(effect)) {...effect,'event':_events[trigger['type']]} else effect,
      ]),
    );
  }

  String apply(String input, CbsContext context, {int index = -1}) {
    if (input.isEmpty || input.length > 32768) return input;
    var text = input;
    for (final rule in _rules) {
      if (rule.anchor != null) {
        // A CBS pattern can choose an insertion point, never a dynamic regex.
        final anchor = CbsParser.render(
          rule.anchor!,
          CbsRun(context, chatId: index, displaying: true, rmVar: true),
        );
        if (anchor == r'$') {
          text += rule.replacement;
        } else if (anchor.isNotEmpty && anchor.length <= 64) {
          text = text.replaceFirst(anchor, rule.replacement);
        }
      } else {
        text = rule.apply(text);
      }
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

  final String? anchor;
  _DisplayRule(this.regex, this.replacement, this.global, {this.anchor});

  static final _capture = RegExp(r'\$(\$|&|\d{1,2})');

  static _DisplayRule? parse(Map data) {
    final pattern = data['in'] as String;
    final flags = (data['flag'] as String? ?? 'g').replaceAll(
      RegExp(r'<[^>]*>'),
      '',
    );
    final replacement = data['out'] as String;
    if (replacement.contains('{{button::') &&
        !RegExp(r'\{\{button::[^{}]*::[^{}]+\}\}').hasMatch(replacement)) {
      return null;
    }
    if (pattern.contains('{{') &&
        (data['flag'] as String? ?? '').contains('<cbs>')) {
      return _DisplayRule(RegExp(r'$'), replacement, false, anchor: pattern);
    }
    // No dynamic pattern evaluation, zero-length insertions, backreferences
    // in patterns, or repeated capture groups from imported cards.
    if (pattern.contains('{{') ||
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
