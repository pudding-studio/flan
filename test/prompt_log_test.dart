import 'dart:convert';

import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/services/prompt_import_source.dart';
import 'package:flan/utils/log_redaction.dart';
import 'package:flan/utils/prompt_inline_conditions.dart';
import 'package:flan/utils/prompt_log_parser.dart';
import 'package:flan/widgets/settings/prompt_import_conditions.dart';
import 'package:flan/widgets/settings/prompt_log_import.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const system = AuxiliaryPromptRole.system;
const user = AuxiliaryPromptRole.user;
const assistant = AuxiliaryPromptRole.assistant;

void main() {
  test('a repeated plain system heading is read as a single role', () {
    final log = PromptLog.parse(
      'System: system: SYSTEM： rules\nUser: hi\nSystem: next\n'
      '```\nsystem: system: example\n```',
    );
    expect(log.messages, [
      (role: system, text: 'rules'),
      (role: user, text: 'hi'),
      (role: system, text: 'next\n```\nsystem: system: example\n```'),
    ]);
  });

  test('Flan HTTP request extracts only textual Gemini parts in order', () {
    final json = jsonEncode({
      'model': 'example',
      'systemInstruction': {
        'parts': [
          {'text': 'Rules {{char}}'},
          {'text': 'Two'},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'inlineData': {'data': 'xyz'},
            },
            {'text': 'First'},
          ],
        },
        {
          'role': 'model',
          'parts': [
            {'text': 'hidden', 'thought': true},
            {'text': 'Reply\nUser: embedded'},
          ],
        },
        {
          'role': 'user',
          'parts': [
            {'text': 'Next'},
          ],
        },
      ],
    });
    final request = LogRedaction.request(
      Uri.parse('https://example.invalid/chat'),
      {'Authorization': 'secret', 'Content-Type': 'application/json'},
      json,
    );
    final result = PromptLog.parse(request.replaceAll('\n', '\r\n'));
    expect(result.skipped, isTrue);
    expect(result.messages, [
      (role: system, text: 'Rules {{char}}\nTwo'),
      (role: user, text: 'First'),
      (role: assistant, text: 'Reply\nUser: embedded'),
      (role: user, text: 'Next'),
    ]);
  });
  test('Claude, OpenAI and wrapped JSON do not expose tool data', () {
    final messages = [
      {'role': 'developer', 'content': 's'},
      {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': 'a'},
          {'type': 'image_url', 'image_url': 'file'},
        ],
      },
      {'role': 'tool', 'content': 'hidden'},
      {'role': 'assistant', 'content': null},
      {'role': 'assistant', 'content': 'b'},
    ];
    final expected = [
      (role: system, text: 's'),
      (role: user, text: 'a'),
      (role: assistant, text: 'b'),
    ];
    for (final input in [
      messages,
      {
        'request': {
          'body': jsonEncode({'messages': messages}),
        },
      },
      {
        'system': [
          {'text': 's', 'type': 'text'},
        ],
        'messages': messages.sublist(1),
      },
    ]) {
      expect(
        PromptLog.parse('```json\n${jsonEncode(input)}\n```').messages,
        expected,
      );
    }
    expect(
      PromptLog.parse(
        '{"choices":[{"message":{"role":"assistant","content":"answer"}}]}',
      ).messages.single.text,
      'answer',
    );
  });
  test('text headers, Markdown, ChatML, localized labels and code fences', () {
    const expected = [
      (role: system, text: 's'),
      (role: user, text: 'a'),
      (role: assistant, text: 'b'),
    ];
    for (final input in [
      'System: s\nUser: a\nAssistant: b',
      'role: system\ncontent: s\nrole: user\ncontent: a\ntool: skip\nrole: assistant\ncontent: b',
      '[SYSTEM]\ns\n[User] a\n[Model] b',
      '시스템：s\n유저: a\n캐릭터: b',
      'システム：s\nユーザー：a\nアシスタント：b',
      '### System\ns\n**User:** a\n**Assistant**: b',
      '<|im_start|>system<|im_sep|>s<|im_end|>\n<|im_start|>user\na<|im_end|><|im_start|>assistant b<|im_end|>',
    ]) {
      expect(PromptLog.parse(input).messages, expected, reason: input);
    }
    final result = PromptLog.parse(
      'System: one\n\n```\nUser: private\n```\nUser: two',
    );
    expect(result.messages.first.text, 'one\n\n```\nUser: private\n```');
    expect(result.messages.last.text, 'two');
  });
  test('no role guessing or partial import on invalid content', () {
    for (final input in [
      '',
      'ordinary prose\nSystem: abc\nUser: def',
      'User requests an answer',
      '{"messages":[',
      'POST https://example.invalid\n\nAuthorization: credential',
      '{"messages":[{"role":"tool","content":"x"}]}',
    ]) {
      expect(PromptLog.parse(input).messages, isEmpty);
    }
  });
  test('nested IF and WHEN are selected without evaluating macros', () {
    const raw =
        'pre {{#if {{eq::{{flag}}::1}}}}A{{#when::toggle::x}}B{{:else}}C{{/}}{{else}}D{{/if}} post';
    final inline = PromptInlineConditions(raw);
    const first = '{{eq::{{flag}}::1}}';
    const second = 'toggle::x';
    expect(inline.expressions, [first, second]);
    expect(inline.resolve({}), raw);
    expect(
      inline.resolve({first: BranchChoice.yes, second: BranchChoice.no}),
      'pre AC post',
    );
    expect(
      inline.resolve({first: BranchChoice.no, second: BranchChoice.yes}),
      'pre D post',
    );
    expect(
      inline.resolve({second: BranchChoice.yes}),
      'pre {{#if {{eq::{{flag}}::1}}}}AB{{else}}D{{/if}} post',
    );
    const broken = '{{#if x}}a{{/when}}';
    expect(
      PromptInlineConditions(broken).resolve({'x': BranchChoice.no}),
      broken,
    );
  });

  testWidgets(
    'unlinked conditions show the selectable text and keep the raw key in details',
    (tester) async {
      final row =
          PromptImportRow.log(
            PromptLog.parse(
              'System: {{#when::toggle::weather}}비 오는 날{{:else}}맑은 날{{/when}}',
            ).messages,
            false,
          ).single;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 275,
              child: PromptImportConditions(row: row, onChanged: () {}),
            ),
          ),
        ),
      );
      expect(find.text('비 오는 날'), findsOneWidget);
      expect(find.text('맑은 날'), findsOneWidget);
      expect(find.textContaining('toggle::weather'), findsNothing);
      await tester.tap(find.text('맑은 날'));
      await tester.pumpAndSettle();
      expect(row.resolve()!.content, '맑은 날');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual paste, selection and role correction work on a narrow screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 520));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      PromptLogImport? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed: () async {
                      result = await PromptLogImport.open(
                        context,
                        english: false,
                      );
                    },
                    child: const Text('open'),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pumpAndSettle();
      final source = find.byKey(const ValueKey('prompt-log-source'));
      expect(find.text('로그 붙여넣기'), findsOneWidget);
      expect(source, findsOneWidget);
      await tester.enterText(source, 'Not a log');
      await tester.pumpAndSettle();
      expect(find.text('덮어쓰기'), findsNothing);
      await tester.enterText(
        source,
        'System: omit\nUser: first\nModel: second',
      );
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final check = find.descendant(
        of: find.byType(Card).first,
        matching: find.byType(Checkbox),
      );
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();
      final role = find.byType(DropdownButton<AuxiliaryPromptRole>).at(1);
      await tester.ensureVisible(role);
      await tester.pumpAndSettle();
      await tester.tap(role);
      await tester.pumpAndSettle();
      await tester.tap(find.text('System').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();
      expect(
        result?.messages.map(
          (m) => (
            role: AuxiliaryPromptRole.parse(m.role.name),
            text: m.content,
          ),
        ),
        [(role: system, text: 'first'), (role: assistant, text: 'second')],
      );
      expect(tester.takeException(), isNull);
    },
  );
}
