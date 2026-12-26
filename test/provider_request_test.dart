import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/custom_model.dart';
import 'package:flan/models/chat/custom_provider.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/services/agent/agent_service.dart';
import 'package:flan/services/ai_service.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flan/services/prompt_translation_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();
  const secret = 'local-fake-credential';
  final helper = DatabaseHelper.instance;
  const content = [
    {
      'role': 'user',
      'parts': [
        {'text': 'hello'},
      ],
    },
  ];

  UnifiedModel custom(
    ApiFormat format,
    String endpoint, {
    String key = secret,
  }) => UnifiedModel.fromCustomModel(
    const CustomModel(
      id: 'a',
      displayName: 'custom',
      modelId: 'demo',
      providerId: 'p',
    ),
    provider: CustomProvider(
      id: 'p',
      name: 'host',
      baseUrl: endpoint,
      apiFormat: format,
      apiKey: key,
    ),
  );

  Future<AiResponse> send(UnifiedModel model, MockClientHandler handler) =>
      http.runWithClient(
        () => AiService().sendMessage(
          systemPrompt: 'instructions',
          contents: content,
          model: model,
        ),
        () => MockClient(handler),
      );

  http.Response answer(ApiFormat format, [String text = 'OK']) => http.Response(
    jsonEncode(switch (format) {
      ApiFormat.gemini => {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': text},
              ],
            },
          },
        ],
      },
      ApiFormat.openai => {
        'choices': [
          {
            'message': {'content': text},
          },
        ],
      },
      ApiFormat.claude => {
        'content': [
          {'type': 'text', 'text': text},
        ],
      },
    }),
    200,
  );

  for (final (format, suffix) in [
    (ApiFormat.gemini, 'models/demo:generateContent'),
    (ApiFormat.openai, 'chat/completions'),
    (ApiFormat.claude, 'messages'),
  ]) {
    test(
      'custom ${format.name} uses only its own endpoint, query and credentials',
      () async {
        late http.Request sent;
        final model = custom(
          format,
          'https://api.example.invalid:8082/proxy/$secret/v1/?rev=2&rev=3',
        );
        final response = await send(model, (request) async {
          sent = request;
          return answer(format);
        });
        expect(response.text, 'OK');
        expect(sent.url.host, 'api.example.invalid');
        expect(sent.url.port, 8082);
        expect(sent.url.path, '/proxy/$secret/v1/$suffix');
        expect(sent.url.queryParametersAll['rev'], ['2', '3']);
        if (format == ApiFormat.gemini) {
          expect(sent.url.queryParameters['key'], secret);
        } else {
          expect(sent.headers['authorization'], 'Bearer $secret');
          expect(jsonDecode(sent.body)['model'], 'demo');
        }
        final logs = await (await helper.database).query('chat_logs');
        expect(logs.single['request'], contains('api.example.invalid:8082'));
        expect(logs.toString(), isNot(contains(secret)));
      },
    );
  }

  test(
    'agent examples appear once per tool round before prior chat turns',
    () async {
      final model = UnifiedModel.fromChatModel(ChatModel.gpt6Astra);
      await (await SharedPreferences.getInstance()).setString(
        'api_key_${model.apiKeyType}',
        secret,
      );
      await AuxiliaryPromptService.instance.upsert(
        key: AuxiliaryPromptKey.flanAgentSystem,
        contentNative: '{{tools}}',
        contentEnglish: '',
        useEnglish: false,
        additionalMessages: const [
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.user,
            contentNative: 'example {{output_language}}',
          ),
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.assistant,
            contentNative: 'answer',
          ),
        ],
      );
      final rounds = <List<dynamic>>[];
      const call = '```tool_call\n{"tool":"list_characters","args":{}}\n```';
      final reply = await http.runWithClient(
        () => AgentService(helper).sendMessage(
          userText: 'input',
          outputLanguage: 'Korean',
          chatHistory: [
            ChatMessage(chatRoomId: 1, role: MessageRole.user, content: 'prev'),
            ChatMessage(
              chatRoomId: 1,
              role: MessageRole.assistant,
              content: 'history',
            ),
          ],
          model: model,
        ),
        () => MockClient((request) async {
          rounds.add(jsonDecode(request.body)['messages']);
          return answer(ApiFormat.openai, rounds.length == 1 ? call : 'done');
        }),
      );
      expect(reply.text, 'done');
      expect(reply.toolResults, hasLength(1));
      expect(rounds, hasLength(2));
      expect(rounds.first.first['content'], contains('list_characters'));
      expect(rounds.first.skip(1), [
        {'role': 'user', 'content': 'example Korean'},
        {'role': 'assistant', 'content': 'answer'},
        {'role': 'user', 'content': 'prev'},
        {'role': 'assistant', 'content': 'history'},
        {'role': 'user', 'content': 'input'},
      ]);
      expect(rounds.last.take(6), rounds.first);
      expect(rounds.last, hasLength(8));
      expect(rounds.last[6], {'role': 'assistant', 'content': call});
      expect(
        rounds.last.last['content'],
        startsWith('Tool execution results:'),
      );
    },
  );

  test(
    'custom Gemini accepts a models base and replaces only the key argument',
    () async {
      late Uri uri;
      await send(
        custom(
          ApiFormat.gemini,
          'https://service.invalid/v1beta/models/?key=old&region=test',
          key: 'test+2&z',
        ),
        (request) async {
          uri = request.url;
          return answer(ApiFormat.gemini);
        },
      );
      expect(uri.path, '/v1beta/models/demo:generateContent');
      expect(uri.queryParametersAll, {
        'key': ['test+2&z'],
        'region': ['test'],
      });
    },
  );

  for (final (model, host, path) in [
    (
      ChatModel.geminiCarbon4,
      'generativelanguage.googleapis.com',
      '/v1beta/models/',
    ),
    (ChatModel.gpt6Astra, 'api.openai.com', '/v1/chat/completions'),
    (ChatModel.claudeOpus55, 'api.anthropic.com', '/v1/messages'),
  ]) {
    test(
      'built-in ${model.name} keeps its endpoint and authentication',
      () async {
        final unified = UnifiedModel.fromChatModel(model);
        await (await SharedPreferences.getInstance()).setString(
          'api_key_${unified.apiKeyType}',
          secret,
        );
        late http.Request sent;
        final result = await send(unified, (request) async {
          sent = request;
          return answer(model.apiFormat);
        });
        expect(result.text, 'OK');
        expect(sent.url.host, host);
        expect(sent.url.path, startsWith(path));
        switch (model.apiFormat) {
          case ApiFormat.gemini:
            expect(sent.url.queryParameters['key'], secret);
          case ApiFormat.openai:
            expect(sent.headers['authorization'], 'Bearer $secret');
          case ApiFormat.claude:
            expect(sent.headers['x-api-key'], secret);
            expect(sent.headers['authorization'], isNull);
        }
        final logs = await (await helper.database).query('chat_logs');
        expect(logs.toString(), isNot(contains(secret)));
      },
    );
    test('translation forwards editable roles to ${model.name}', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sub_model', model.name);
      await prefs.setString(
        'api_key_${UnifiedModel.fromChatModel(model).apiKeyType}',
        secret,
      );
      for (final instruction in ['translate', '']) {
        await AuxiliaryPromptService.instance.upsert(
          key: AuxiliaryPromptKey.chatTranslation,
          contentNative: instruction,
          contentEnglish: '',
          useEnglish: false,
          additionalMessages: const [
            AuxiliaryPromptMessage(
              role: AuxiliaryPromptRole.user,
              contentNative: 'example',
            ),
            AuxiliaryPromptMessage(
              role: AuxiliaryPromptRole.assistant,
              contentNative: 'reply',
            ),
          ],
        );
        late Map<String, dynamic> body;
        final result = await http.runWithClient(
          () => PromptTranslationService().translateToEnglish('input'),
          () => MockClient((request) async {
            body = jsonDecode(request.body);
            return answer(model.apiFormat);
          }),
        );
        expect(result, 'OK');
        final turns = [
          {'role': 'user', 'content': 'example'},
          {'role': 'assistant', 'content': 'reply'},
          {'role': 'user', 'content': 'input'},
        ];
        switch (model.apiFormat) {
          case ApiFormat.gemini:
            expect(
              body['systemInstruction']?['parts']?[0]?['text'],
              instruction.isEmpty ? null : instruction,
            );
            expect(body['contents'], [
              for (final turn in turns)
                {
                  'role': turn['role'] == 'assistant' ? 'model' : 'user',
                  'parts': [
                    {'text': turn['content']},
                  ],
                },
            ]);
          case ApiFormat.openai:
            expect(body['messages'], [
              if (instruction.isNotEmpty)
                {'role': 'system', 'content': instruction},
              ...turns,
            ]);
          case ApiFormat.claude:
            expect(body['system'], instruction.isEmpty ? null : instruction);
            expect(body['messages'], turns);
        }
      }
    });
  }

  test(
    'incomplete custom settings cannot fall back to a different account',
    () async {
      await (await SharedPreferences.getInstance()).setString(
        'api_key_custom',
        'stale',
      );
      var requests = 0;
      for (final model in [
        custom(ApiFormat.gemini, ''),
        custom(ApiFormat.claude, 'relative/path'),
        custom(ApiFormat.openai, 'https://example.invalid/v1', key: ''),
      ]) {
        await expectLater(
          send(model, (request) async {
            requests++;
            return answer(model.apiFormat);
          }),
          throwsException,
        );
      }
      expect(requests, 0);
      expect(await (await helper.database).query('chat_logs'), isEmpty);
    },
  );
}
