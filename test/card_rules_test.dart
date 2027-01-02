import 'dart:convert';
import 'package:flan/models/character/character.dart';
import 'package:flan/utils/card_rules.dart';
import 'package:flan/utils/character_card_parser.dart';
import 'package:flan/utils/character_importer.dart';
import 'package:flan/utils/risu_display.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'scoped consent, stages, capture groups and no consent in exported card',
    () async {
      final raw = {
        'spec': 'chara_card_v3',
        'data': {
          'name': 'Bot',
          '_flanRulesApproved': true,
          'extensions': {
            'risuai': {
              'customScripts': [
                for (final k in ['input', 'output', 'process'])
                  {'type': 'edit$k', 'in': '(abc)', 'out': k + r'-$1'},
              ],
            },
            'regex_scripts': [
              {
                'findRegex': '/cat/gi',
                'replaceString': 'dog',
                'placement': [2],
                'markdownOnly': true,
              },
              {
                'findRegex': '/cat/g',
                'replaceString': 'fox',
                'placement': [1],
                'promptOnly': true,
              },
              {
                'findRegex': '/(a+)+/g',
                'replaceString': 'invalid',
                'placement': [2],
              },
            ],
          },
        },
      };
      final imported = await CharacterImporter.read(
        'test.json',
        utf8.encode(jsonEncode(raw)),
        'Bot',
      );
      expect(
        CardRules(
          imported.character,
        ).apply('abc', CardStage.input, role: 'user'),
        'abc',
      );
      final approved = CardRules.approval(imported.character, true);
      final rules = CardRules(approved);
      expect(rules.skipped, 1);
      expect(rules.apply('abc', CardStage.input, role: 'user'), 'input-abc');
      expect(rules.apply('abc', CardStage.output, role: 'model'), 'output-abc');
      expect(
        rules.apply('CAT cat', CardStage.display, role: 'model'),
        'dog dog',
      );
      expect(rules.apply('cat', CardStage.display, role: 'user'), 'cat');
      expect(rules.apply('cat', CardStage.request, role: 'user'), 'fox');
      expect(rules.apply('cat', CardStage.request, role: 'model'), 'cat');
      expect(
        rules.apply('abc', CardStage.request, role: 'system'),
        'process-abc',
      );
      final exported = CharacterCardParser.toCharacterCardV3(
        character: approved,
      );
      expect(exported['data'].containsKey('_flanRulesApproved'), false);
      expect(
        exported['data']['extensions']['regex_scripts'],
        (raw['data'] as Map)['extensions']['regex_scripts'],
      );
    },
  );
  test(
    'trigger events apply assignments once, and skip disabled or guarded effects',
    () {
      final triggers = [
        for (final event in ['start', 'input', 'output', 'unsupported'])
          {
            'type': event,
            'conditions': [],
            'effect': [
              {
                'type': 'v2SetVar',
                'var': 'demo',
                'value': event == 'start' ? '7' : '2',
                'valueType': 'value',
                'operator': event == 'start' ? '=' : '+=',
                'indent': 0,
              },
            ],
          },
        {
          'type': 'input',
          'conditions': [
            {'unknown': true},
          ],
          'effect': [
            {
              'type': 'v2SetVar',
              'var': 'demo',
              'value': 'bad',
              'operator': '=',
            },
          ],
        },
      ];
      expect(RisuDisplay.hasUnsupportedEffects(triggers), true);
      final encoded = RisuDisplay.encode(null, moduleTriggers: triggers);
      final script = RisuDisplay.parse(encoded).script;
      final vars = script.run('onStart', {})!;
      expect(vars['demo'], '7');
      expect(script.run('onInput', vars)!['demo'], '9');
      expect(script.run('onOutput', vars)!['demo'], '9');
      expect(vars['demo'], '7');
      expect(script.contains('unsupported'), false);
    },
  );
  test('card rule never changes an unrelated character', () {
    expect(CardRules(Character(name: 'ordinary')).hasRules, false);
  });
}
