import 'dart:convert';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/utils/preset_file.dart';
import 'package:flan/database/database_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  Future<ChatPrompt> save(Map<String, dynamic> raw) async {
    final json =
        (await PresetFile.read('sample.json', utf8.encode(jsonEncode(raw))))!;
    final db = DatabaseHelper.instance;
    final id = await db.insertChatPromptFromJson(
      ChatPrompt.fromJson(json),
      json,
    );
    return (await db.readChatPrompt(id))!;
  }

  test(
    'ST keeps inactive conditions, user edits and markers without credentials',
    () async {
      final raw = {
        'prompts': [
          {
            'identifier': 'a',
            'content': 'A',
            'injection_trigger': ['continue'],
            'injection_depth': 2,
          },
          {'identifier': 'chatHistory', 'marker': true},
          {'identifier': 'charDescription', 'marker': true},
          {'identifier': 'extra', 'content': 'X {{customMacro}}'},
        ],
        'prompt_order': [
          {
            'character_id': 100001,
            'order': [
              {'identifier': 'a', 'enabled': true},
              {'identifier': 'chatHistory', 'enabled': true},
              {'identifier': 'charDescription', 'enabled': false},
            ],
          },
        ],
        'temperature': 0.7,
        'api_key': 'secret',
      };
      final parsed =
          (await PresetFile.read('test.json', utf8.encode(jsonEncode(raw))))!;
      expect(PresetFile.warnings(parsed).triggers, true);
      expect(PresetFile.warnings(parsed).macros, ['customMacro']);
      final p = await save(raw);
      expect(p.sourceData, isNot(contains('secret')));
      final exported =
          PresetFile.original(
            p.copyWith(
              items: [
                p.items.first.copyWith(content: 'changed'),
                ...p.items.skip(1),
              ],
            ),
          )!;
      expect(exported['temperature'], 0.7);
      expect(exported['prompts'][0]['content'], 'changed');
      expect(exported['prompts'][0]['injection_depth'], 2);
      expect(exported['prompts'][2]['marker'], true);
      expect(exported['prompt_order'], raw['prompt_order']);
      expect((await save(exported)).items.last.enabled, false);
    },
  );

  test(
    'Risu template preserves named slots, role, macros, range and original scale',
    () async {
      final raw = {
        'temperature': 80,
        'frequencyPenalty': -1000,
        'mainPrompt': 'hello',
        'globalNote': '',
        'apiKey': 'secret',
        'promptTemplate': [
          {'type': 'plain', 'role': 'system', 'text': '{{mainprompt}}'},
          {'type': 'description', 'innerFormat': 'A{{slot}}B'},
          {'type': 'chat', 'rangeStart': -3, 'rangeEnd': 'end'},
          {'type': 'plain', 'role': 'system', 'text': 'post'},
        ],
      };
      final p = await save(raw);
      final json = PresetFile.original(p)!;
      expect(json['temperature'], 80);
      expect(json['frequencyPenalty'], -1000);
      expect(jsonEncode(json), isNot(contains('secret')));
      final template = json['promptTemplate'] as List;
      expect(template, hasLength(4));
      expect(template[0]['text'], '{{mainprompt}}');
      expect(template[1]['innerFormat'], 'A{{slot}}B');
      expect(template[2]['rangeStart'], -3);
      expect(template[3]['role'], 'system');
      expect(template[3]['text'], 'post');
      expect((await save(json)).parameters!.temperature, 0.8);
    },
  );
}
