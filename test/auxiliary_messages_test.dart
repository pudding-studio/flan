import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/models/prompt/shared_prompt.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flan/services/format_converter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final prompt = AuxiliaryPrompt(
    key: AuxiliaryPromptKey.snsGenerate,
    contentNative: '한국어',
    contentEnglish: 'Language {{output_language}}',
    useEnglish: true,
    updatedAt: DateTime.utc(2026),
    additionalMessages: const [
      AuxiliaryPromptMessage(
        role: AuxiliaryPromptRole.user,
        contentNative: '{{user}} 질문',
        contentEnglish: '   ',
      ),
      AuxiliaryPromptMessage(contentNative: '   '),
      AuxiliaryPromptMessage(
        role: AuxiliaryPromptRole.assistant,
        contentNative: '응답',
        contentEnglish: '{{char}} replies',
      ),
      AuxiliaryPromptMessage(contentNative: 'format {{output_language}}'),
    ],
  );

  test(
    'a shared template inserts the selected language at the original role',
    () {
      final shared = SharedPrompt(
        id: 7,
        name: 'test',
        messages: const [
          AuxiliaryPromptMessage(contentNative: 'always'),
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.user,
            contentNative: 'A{{format}}B',
          ),
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.assistant,
            contentNative: 'ok',
          ),
        ],
      );
      final local = prompt.withShared(
        const SharedPromptLink(7, '한글', 'article {{user}}'),
      );
      final fromStorage = SharedPrompt.fromMap({'id': 7, ...shared.toMap()});
      final draft = fromStorage.compose(AuxiliaryPrompt.fromMap(local.toMap()));
      final request = AuxiliaryPromptRequest.fromPrompt(
        draft,
        variables: const {'user': '{{format}}'},
      );
      expect(request.systemPrompt, 'always');
      final turns = request.withUser('typed');
      expect(turns.map((t) => t['role']), ['user', 'model', 'user']);
      expect(turns.first['parts'][0]['text'], 'Aarticle {{format}}B');
      expect(draft.messages[1].contentNative, 'A한글B');
      expect(local.contentNative, '한국어');
    },
  );

  test('generation settings validate the same ranges as the sliders', () {
    for (final values in [
      {'topK': 0},
      {'topK': 1.2},
      {'topP': -0.1},
      {'topP': 1.01},
      {'frequencyPenalty': 3},
      {'presencePenalty': -3},
    ]) {
      expect(() => AuxiliaryGeneration.fromJson(values), throwsFormatException);
    }
    final generation = AuxiliaryGeneration.fromJson({
      'topK': 12,
      'topP': 0.1,
      'presencePenalty': 0.6,
      'frequencyPenalty': -0.6,
    });
    expect(generation.parameters()!.toJson(), generation.toJson());
  });

  test('filter old Risu labels before inserting literal SNS data', () {
    final draft = prompt.copyWith(
      role: AuxiliaryPromptRole.user,
      contentEnglish: 'system: system: note',
      additionalMessages: const [
        AuxiliaryPromptMessage(
          role: AuxiliaryPromptRole.user,
          contentNative: 'system: ',
        ),
        AuxiliaryPromptMessage(
          role: AuxiliaryPromptRole.user,
          contentNative: '{{user}}',
        ),
      ],
    );
    final request = AuxiliaryPromptRequest.fromPrompt(
      draft,
      variables: const {'user': 'system: system: literal'},
    );
    expect(
      request
          .withUser('system: system: input')
          .map((t) => t['parts'][0]['text']),
      ['system: note', 'system: system: literal', 'system: system: input'],
    );
    expect(draft.contentEnglish, 'system: system: note');
  });

  test('legacy rows are System and both languages survive serialization', () {
    final legacy = AuxiliaryPrompt.fromMap(
      prompt.toMap()
        ..remove('role')
        ..remove('additional_messages'),
    );
    expect(legacy.role, AuxiliaryPromptRole.system);
    expect(legacy.messages, hasLength(1));
    expect(legacy.messages.single.text(false), '한국어');
    expect(legacy.messages.single.text(true), 'Language {{output_language}}');
    final restored = AuxiliaryPrompt.fromMap(prompt.toMap());
    expect(restored.copyWith().toMap(), prompt.toMap());
    expect(
      restored
          .copyWith(role: AuxiliaryPromptRole.user)
          .messages
          .last
          .contentNative,
      'format {{output_language}}',
    );
    expect(AuxiliaryPromptRole.parse('model'), AuxiliaryPromptRole.assistant);
    expect(() => AuxiliaryPromptRole.parse('invalid'), throwsFormatException);
  });

  test(
    'System instructions combine and each turn uses its own English fallback',
    () {
      final request = AuxiliaryPromptRequest.fromPrompt(
        prompt,
        variables: const {'output_language': '한국어', 'user': '나', 'char': 'C'},
        suffix: '\nMood {{char}}',
      );
      expect(request.systemPrompt, 'Language 한국어\nMood C\n\nformat 한국어');
      final contents = request.withUser('input');
      expect(contents.map((m) => m['role']), ['user', 'model', 'user']);
      expect(contents.map((m) => m['parts'][0]['text']), [
        '나 질문',
        'C replies',
        'input',
      ]);
      final openAI = FormatConverter.toOpenAIMessages(
        request.systemPrompt,
        contents,
      );
      expect(openAI, [
        {'role': 'system', 'content': request.systemPrompt},
        {'role': 'user', 'content': '나 질문'},
        {'role': 'assistant', 'content': 'C replies'},
        {'role': 'user', 'content': 'input'},
      ]);
      final claude = FormatConverter.toClaudeMessages(
        request.systemPrompt,
        contents,
      );
      expect(claude.systemPrompt, request.systemPrompt);
      expect(claude.messages, openAI.skip(1));
    },
  );

  for (final role in AuxiliaryPromptRole.values) {
    test('a single ${role.label} preserves its role before the input', () {
      final request = AuxiliaryPromptRequest.fromPrompt(
        prompt.copyWith(role: role, useEnglish: false, additionalMessages: []),
        fallback: 'fallback',
      );
      final messages = FormatConverter.toOpenAIMessages(
        request.systemPrompt,
        request.withUser('input'),
      );
      expect(messages, [
        {'role': role.name, 'content': '한국어'},
        {'role': 'user', 'content': 'input'},
      ]);
      expect(
        request.systemPrompt,
        role == AuxiliaryPromptRole.system ? '한국어' : '',
      );
    });
  }

  test(
    'empty turns do not suppress fallback or alter subsequent histories',
    () {
      final empty = AuxiliaryPromptRequest.fromPrompt(
        prompt.copyWith(
          contentEnglish: ' ',
          contentNative: '',
          additionalMessages: [],
        ),
        fallback: 'builtin',
      );
      expect(empty.systemPrompt, 'builtin');
      expect(empty.withUser('input'), hasLength(1));
      final request = AuxiliaryPromptRequest.fromPrompt(prompt);
      final history = empty.withUser('first');
      final first = request.withHistory(history);
      history.addAll(empty.withUser('next'));
      expect(first, hasLength(3));
      expect(request.withHistory(history), hasLength(4));
      expect(history, hasLength(2));
      expect(request.withUser('next'), hasLength(3));
    },
  );
}
