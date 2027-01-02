import 'dart:convert';
import '../models/character/character.dart';
import 'card_fields.dart';
import 'card_pattern.dart';

enum CardStage { input, output, request, display }

/// Imported rules remain inert until this installation approves them.
/// The flag belongs only to the stored copy, never to a foreign card.
class CardRules {
  final List<_Rule> _rules = [];
  bool hasRules = false;
  int skipped = 0;

  CardRules(Character character) {
    _load(character.cardFields);
  }

  void addApprovedModule(JsonMap data) {
    _load({'extensions':{'risuai':data},'_flanRulesApproved':true});
  }

  void _load(JsonMap fields) {
    final ext = asObject(fields['extensions']);
    final risu = asObject(ext['risuai']);
    for (final list in [risu['customScripts'], ext['regex_scripts']]) {
      if (list is! List) continue;
      final st = identical(list, ext['regex_scripts']);
      for (final raw in list.whereType<JsonMap>().take(64)) {
        if (raw['disabled'] == true || (!st && raw['type'] == 'editdisplay')) {
          continue;
        }
        hasRules = true;
        final pattern = textValue(raw[st ? 'findRegex' : 'in']);
        final flags =
            st && pattern.startsWith('/') && pattern.lastIndexOf('/') > 0
                ? pattern.substring(pattern.lastIndexOf('/') + 1)
                : raw['ableFlag'] == true
                ? textValue(raw['flag'])
                : 'g';
        final regex = cardPattern(pattern, flags: flags);
        final replacement = raw[st ? 'replaceString' : 'out'];
        final placement = raw['placement'];
        final stages = <CardStage>{};
        if (st) {
          if (raw['markdownOnly'] == true) stages.add(CardStage.display);
          if (raw['promptOnly'] == true) stages.add(CardStage.request);
          if (stages.isEmpty) {
            stages.addAll([CardStage.input, CardStage.output]);
          }
        } else {
          switch (raw['type']) {
            case 'editinput':
              stages.add(CardStage.input);
            case 'editoutput':
              stages.add(CardStage.output);
            case 'editprocess':
              stages.add(CardStage.request);
          }
        }
        if (regex == null ||
            replacement is! String ||
            replacement.length > 8192 ||
            stages.isEmpty ||
            st &&
                (placement is! List ||
                    !placement.any((v) => v == 1 || v == 2)) ||
            replacement.startsWith('@@') ||
            raw['substituteRegex'] == 2) {
          skipped++;
          continue;
        }
        if (fields['_flanRulesApproved'] != true) continue;
        _rules.add(
          _Rule(
            regex,
            replacement,
            flags.contains('g'),
            stages,
            st ? List.of(placement as List) : null,
            intValue(raw['minDepth']),
            intValue(raw['maxDepth']),
          ),
        );
      }
    }
  }

  static Character approval(Character character, bool approved) {
    final data = character.cardFields..remove('_flanRulesApproved');
    if (approved) data['_flanRulesApproved'] = true;
    return character.copyWith(sourceData: jsonEncode(data));
  }

  String apply(
    String text,
    CardStage stage, {
    required String role,
    int depth = 0,
  }) {
    if (text.isEmpty || text.length > 32768) return text;
    for (final rule in _rules) {
      if (!rule.stages.contains(stage)) continue;
      if (rule.placement != null) {
        if (!rule.placement!.contains(switch (role) {
          'user' => 1,
          'model' => 2,
          _ => -1,
        })) {
          continue;
        }
        if (depth < (rule.min ?? 0) || depth > (rule.max ?? 0x7fffffff)) {
          continue;
        }
      }
      text = rule.replace(text);
    }
    return text;
  }

  void process(List<JsonMap> contents) {
    if (_rules.isEmpty) return;
    for (final (i, entry) in contents.indexed) {
      final parts = entry['parts'];
      if (parts is! List) continue;
      entry['parts'] = [
        for (final part in parts)
          if (part is JsonMap && part['text'] is String)
            {
              ...part,
              'text': apply(
                part['text'],
                CardStage.request,
                role: entry['role'],
                depth: contents.length - 1 - i,
              ),
            }
          else
            part,
      ];
    }
  }
}

class _Rule {
  final RegExp regex;
  final String replacement;
  final bool global;
  final Set<CardStage> stages;
  final List? placement;
  final int? min, max;
  _Rule(
    this.regex,
    this.replacement,
    this.global,
    this.stages,
    this.placement,
    this.min,
    this.max,
  );
  static final group = RegExp(r'\$(\$|&|\d{1,2})');
  String replace(String text) {
    final out = StringBuffer();
    var start = 0, n = 0;
    for (final match in regex.allMatches(text)) {
      if (++n > 256) return text;
      out.write(text.substring(start, match.start));
      var room = 65536 - out.length - replacement.length;
      out.write(
        replacement.replaceAllMapped(group, (m) {
          if (m[1] == r'$') return r'$';
          final index = int.tryParse(m[1]!) ?? 0;
          final value = index > match.groupCount ? '' : match[index] ?? '';
          room -= value.length;
          return room < 0 ? '' : value;
        }),
      );
      if (room < 0) return text;
      start = match.end;
      if (!global) break;
    }
    if (n == 0 || out.length + text.length - start > 65536) return text;
    out.write(text.substring(start));
    return out.toString();
  }
}
