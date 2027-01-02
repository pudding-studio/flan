import 'dart:convert';
import 'dart:typed_data';
import 'package:flan/database/database_helper.dart';
import 'package:flan/models/character/persona.dart';
import 'package:flan/models/chat/auto_summary_settings.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/services/character_bundle.dart';
import 'package:flan/services/chat_api_data_builder.dart';
import 'package:flan/providers/tokenizer_provider.dart';
import 'package:flan/utils/character_importer.dart';
import 'package:flan/utils/risu_preset_converter.dart';
import 'package:flan/utils/silly_tavern_preset_converter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_database.dart';
import 'package:flan/services/format_converter.dart';

typedef J = Map<String, dynamic>;
final db = DatabaseHelper.instance;
J entry(String name, J extra) => {
  'name': name,
  'comment': name,
  'keys': ['cat'],
  'enabled': true,
  'insertion_order': 1,
  'extensions': {},
  'use_regex': false,
  'content': '${name}_CONTENT',
  ...extra,
};
final card = <String, dynamic>{
  'spec': 'chara_card_v3',
  'spec_version': '3.0',
  'data': {
    'name': 'Anne',
    'description': 'DESC_X',
    'personality': 'PERSONALITY_X',
    'scenario': 'SCENARIO_X',
    'mes_example': '<START>\n{{user}}: test\n{{char}}: EXAMPLE_X',
    'first_mes': 'GREET_X',
    'alternate_greetings': ['SOLO_X'],
    'group_only_greetings': ['GROUP_X'],
    'system_prompt': 'SYS_X',
    'post_history_instructions': 'PHI_X',
    'creator_notes': 'Note',
    'creator': 'Creator X',
    'character_version': '0.9.2',
    'tags': ['tag'],
    'source': ['origin'],
    'nickname': 'An',
    'character_book': {
      'name': 'Lore',
      'extensions': {},
      'scan_depth': 8,
      'token_budget': 200,
      'recursive_scanning': true,
      'entries': [
        entry('ALWAYS', {'keys': [], 'constant': true}),
        entry('DISABLED', {'keys': [], 'enabled': false, 'constant': true}),
        entry('GATE', {
          'selective': true,
          'secondary_keys': ['gold'],
        }),
        entry('STRICT', {
          'keys': ['Cat'],
          'case_sensitive': true,
        }),
        entry('RX', {
          'keys': ['/ca[t]/i'],
          'use_regex': true,
        }),
        entry('SECOND', {
          'keys': ['ALWAYS_CONTENT'],
        }),
      ],
    },
  },
};
Future<CharacterBundle> parse(J data) => CharacterImporter.read(
  'bot.json',
  Uint8List.fromList(utf8.encode(jsonEncode(data))),
  'cover',
);
J st(J preset) =>
    SillyTavernPresetConverter.convertToNativeFormat(preset, fileName: 'ST');
J ri(J preset) => RisuPresetConverter.convertToNativeFormat({
  'mainPrompt': 'BASE',
  'globalNote': '',
  'formatingOrder': ['main', 'description', 'chats'],
  ...preset,
}, fileName: 'R');
Future<ChatApiData> build(
  J json, {
  bool history = false,
  bool justSaved = false,
  J? sourceCard,
  int? before,
}) async {
  if ((await db.getAutoSummarySettings(0)) == null) {
    await db.createAutoSummarySettings(
      AutoSummarySettings(chatRoomId: 0, isEnabled: false),
    );
  }
  final source = await parse(sourceCard ?? card);
  final cid = await source.insert();
  final persona = await db.createPersona(
    Persona(characterId: cid, name: 'Max', content: 'PERSONA_X', order: 0),
  );
  final pid = await db.insertChatPromptFromJson(
    ChatPrompt.fromJson(json),
    json,
  );
  final sid = (await db.readStartScenarios(cid)).first.id;
  final rid = await db.createChatRoom(
    ChatRoom(
      characterId: cid,
      name: 'r',
      selectedChatPromptId: pid,
      selectedPersonaId: persona,
      selectedStartScenarioId: sid,
    ),
  );
  final time = DateTime.utc(2026);
  if (history) {
    for (var i = 1; i <= 6; i++) {
      await db.createChatMessage(
        ChatMessage(
          chatRoomId: rid,
          role: i.isOdd ? MessageRole.user : MessageRole.assistant,
          content: 'HIST_$i',
          createdAt: time.add(Duration(seconds: i)),
        ),
      );
    }
  }
  final ids = <int>[];
  if (justSaved) {
    ids.add(
      await db.createChatMessage(
        ChatMessage(
          chatRoomId: rid,
          role: MessageRole.user,
          content: 'SEND_X cat',
          createdAt: time.add(const Duration(seconds: 7)),
        ),
      ),
    );
  }
  final data = await ChatApiDataBuilder().build(
    chatRoom: (await db.readChatRoom(rid))!,
    character: (await db.readCharacter(cid))!,
    chatRoomId: rid,
    messages: await db.readChatMessagesByChatRoom(rid),
    metadataMap: const {},
    userMessage: 'SEND_X cat',
    outputLanguage: 'ko',
    tokenizer: TokenizerType.values.first,
    promptLoadFailedMessage: (id) => 'missing',
    excludeMessageIds: ids,
    beforeMessageIndex: before,
  );
  expect(jsonEncode(data.contents), contains('SEND_X'));
  return data;
}

List<String> turns(ChatApiData data) =>
    FormatConverter.toOpenAIMessages(
      '',
      data.contents,
    ).map((e) => '${e["role"]}|${e["content"]}').toList();
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();

  test('markers resolve the current card, persona and examples once', () async {
    final ids = [
      'main',
      'worldInfoBefore',
      'personaDescription',
      'charDescription',
      'charPersonality',
      'scenario',
      'worldInfoAfter',
      'dialogueExamples',
      'chatHistory',
    ];
    final data = await build(
      st({
        'prompts': [
          {'identifier': 'main', 'content': '{{char}} and {{user}}'},
          for (final id in ids.skip(1)) {'identifier': id, 'marker': true},
        ],
        'prompt_order': [
          {
            'character_id': 100001,
            'order': [
              for (final id in ids) {'identifier': id, 'enabled': true},
            ],
          },
        ],
      }),
    );
    final full = data.systemPrompt + jsonEncode(data.contents);
    for (final word in [
      'DESC_X',
      'PERSONALITY_X',
      'PERSONA_X',
      'SCENARIO_X',
      'ALWAYS_CONTENT',
      'EXAMPLE_X',
      'GREET_X',
      'SEND_X',
    ]) {
      expect(word.allMatches(full), hasLength(1), reason: '$word in $full');
    }
    expect(
      turns(data),
      containsAllInOrder([
        'user|test',
        'assistant|EXAMPLE_X',
        'assistant|GREET_X',
        'user|SEND_X cat',
      ]),
    );
    expect(data.systemPrompt, contains('Anne and Max'));
    expect(full, isNot(contains('SYS_X')));
  });

  test(
    'depth, stable order and trigger after excluding the just-saved input',
    () async {
      final preset = st({
        'prompts': [
          {'identifier': 'chatHistory', 'marker': true},
          for (final id in ['a', 'b', 'c'])
            {
              'identifier': id,
              'content': id,
              'role': id == 'c' ? 'assistant' : 'system',
              'injection_position': 1,
              'injection_depth': id == 'c' ? 3 : 1,
              'injection_order': id == 'b' ? 300 : 100,
            },
          {
            'identifier': 'continue',
            'content': 'leak',
            'injection_trigger': ['continue'],
          },
          {'identifier': 'unlisted', 'content': 'leak'},
          {'identifier': 'off', 'content': 'leak'},
        ],
        'prompt_order': [
          for (final group in [100000, 100001])
            {
              'character_id': group,
              'order': [
                for (final id in [
                  'chatHistory',
                  'a',
                  'b',
                  'c',
                  'continue',
                  'off',
                  if (group == 100000) 'unlisted',
                ])
                  {'identifier': id, 'enabled': id != 'off'},
              ],
            },
        ],
      });
      final data = await build(preset, history: true, justSaved: true);
      expect(data.systemPrompt, isEmpty);
      expect(turns(data), [
        'assistant|GREET_X',
        'user|HIST_1',
        'assistant|HIST_2',
        'user|HIST_3',
        'assistant|HIST_4',
        'assistant|c',
        'user|HIST_5',
        'assistant|HIST_6',
        'system|b',
        'system|a',
        'user|SEND_X cat',
      ]);
      final claude = FormatConverter.toClaudeMessages('', data.contents);
      expect(claude.messages[8], {'role': 'user', 'content': 'system: b'});
      expect(
        FormatConverter.toGeminiContents(data.contents)[8]['role'],
        'user',
      );
      expect(data.contents[8]['role'], 'system');
    },
  );

  test('isolated writes, dynamic fields and conditional macros', () async {
    final data = await build(
      st({
        'openai_max_tokens': 50,
        'prompts': [
          {'identifier': 'a', 'content': '{{setvar::x::7}}A={{getvar::x}}'},
          {
            'identifier': 'b',
            'content':
                'B={{.x}} C={{mesExamples}} D={{charPrompt}} E={{if 1}}yes{{else}}no{{/if}} F={{persona}}',
          },
        ],
      }),
    );
    expect(data.systemPrompt, contains('A=7'));
    expect(data.systemPrompt, contains('B=7'));
    expect(
      data.systemPrompt,
      contains('Anne: EXAMPLE_X D=SYS_X E=yes F=PERSONA_X'),
    );
  });

  test(
    'Risu range endpoints count individual messages, independent of saved input',
    () async {
      final result = await build(
        ri({
          'promptTemplate': [
            {
              'type': 'plain',
              'role': 'system',
              'text':
                  '{{position::missing}} #{{personality}}#{{scenario}}#{{exampledialogue}}#',
            },
            {'type': 'chat', 'rangeStart': 0, 'rangeEnd': 2},
            {'type': 'plain', 'role': 'user', 'text': 'MID'},
            {'type': 'chat', 'rangeStart': -1, 'rangeEnd': 'end'},
          ],
        }),
        history: true,
        justSaved: true,
      );
      expect(
        result.systemPrompt,
        contains('#PERSONALITY_X#SCENARIO_X#<START>'),
      );
      expect(result.systemPrompt, isNot(contains('position::')));
      expect(turns(result), [
        'assistant|GREET_X',
        'user|HIST_1',
        'user|MID',
        'user|SEND_X cat',
      ]);
    },
  );

  test(
    'Risu named lore, activation and recursion applied to the outgoing turn',
    () async {
      final data = await build(
        ri({
          'promptTemplate': [
            {
              'type': 'plain',
              'role': 'system',
              'text': 'pre{{position::top}}post',
            },
            {'type': 'lorebook'},
            {'type': 'chat'},
          ],
        }),
        sourceCard: {
          ...card,
          'data': {
            ...card['data'] as J,
            'character_book': {
              ...card['data']['character_book'] as J,
              'entries': [
                ...card['data']['character_book']['entries'] as List,
                entry('NAMED', {'content': '@@position top\nACTIVATED'}),
              ],
            },
          },
        },
      );
      for (final name in ['ALWAYS', 'SECOND', 'RX']) {
        expect(data.systemPrompt, contains('${name}_CONTENT'));
      }
      for (final name in ['STRICT', 'DISABLED', 'GATE']) {
        expect(data.systemPrompt, isNot(contains('${name}_CONTENT')));
      }
      expect(data.systemPrompt, contains('preACTIVATEDpost'));
      expect('ACTIVATED'.allMatches(data.systemPrompt), hasLength(1));
    },
  );

  test(
    'regeneration cuts off the original reply, later lore and normal triggers',
    () async {
      final data = await build(
        st({
          'openai_max_context': 500,
          'prompts': [
            {
              'identifier': 'normal',
              'injection_trigger': ['normal'],
              'content': 'no',
            },
            {
              'identifier': 'regen',
              'injection_trigger': ['regenerate'],
              'content': 'yes',
            },
            {'identifier': 'chatHistory', 'marker': true},
          ],
        }),
        history: true,
        before: 2,
      );
      expect(data.systemPrompt, 'yes');
      expect(turns(data), [
        'assistant|GREET_X',
        'user|HIST_1',
        'assistant|HIST_2',
        'user|SEND_X cat',
      ]);
    },
  );
  test(
    'budget counts fixed instructions and turns once and preserves the newest input',
    () async {
      final data = await build(
        st({
          'openai_max_context': 6,
          'prompts': [
            {'identifier': 'chatHistory', 'marker': true},
            {
              'identifier': 'pin',
              'content': 'abcdef',
              'injection_position': 1,
              'injection_depth': 1,
            },
          ],
        }),
        history: true,
        justSaved: true,
      );
      expect(turns(data), ['system|abcdef', 'user|SEND_X cat']);
    },
  );
}
