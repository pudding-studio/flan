import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/providers/community_model_provider.dart';
import 'package:flan/providers/diary_model_provider.dart';
import 'package:flan/providers/localization_provider.dart';
import 'package:flan/screens/community/community_screen.dart';
import 'package:flan/screens/diary/diary_screen.dart';
import 'package:flan/screens/news/news_screen.dart';
import 'package:flan/services/agent_summary_service.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 250; i++) {
    await tester.pump(const Duration(milliseconds: 60));
    if (ready() && !tester.binding.hasScheduledFrame) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Screen did not finish loading: ${find.byType(SnackBar)}');
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 930));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        // The app reads this at startup, before navigating to feature screens.
        ChangeNotifierProvider(
          lazy: false,
          create: (_) => LocalizationProvider(),
        ),
        ChangeNotifierProvider(create: (_) => ChatModelSettingsProvider()),
        ChangeNotifierProvider(create: (_) => CommunityModelProvider()),
        ChangeNotifierProvider(create: (_) => DiaryModelProvider()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: screen,
      ),
    ),
  );
  await _waitFor(
    tester,
    () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
  );
}

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  final service = AuxiliaryPromptService.instance;
  final calls = <List<dynamic>>[];
  late ChatFixture chat;
  late String answer;

  MockClient client() => MockClient((request) async {
    calls.add(jsonDecode(request.body)['messages']);
    return http.Response(
      jsonEncode({
        'choices': [
          {
            'message': {'content': answer},
          },
        ],
      }),
      200,
    );
  });

  setUp(() async {
    calls.clear();
    final db = await helper.database;
    chat = await seedChat(db, 'Test');
    await db.update('characters', {
      'description': 'A world',
      'community_language': 'French',
      'community_mood': 'lively',
    });
    final prefs = await SharedPreferences.getInstance();
    final model = UnifiedModel.fromChatModel(ChatModel.gpt6Astra);
    await prefs.setString('chat_model', ChatModel.gpt6Astra.name);
    await prefs.setString('sub_model', ChatModel.gpt6Astra.name);
    await prefs.setString('api_key_${model.apiKeyType}', 'test-only');
    await prefs.setString('ai_response_locale', 'ja');
  });

  Future<void> configure(AuxiliaryPromptKey key, {bool sns = false}) =>
      service.upsert(
        key: key,
        contentNative: key.name,
        contentEnglish: '',
        useEnglish: true,
        additionalMessages: [
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.user,
            contentNative:
                sns
                    ? '{{user}} {{char}} {{output_language}}'
                    : key == AuxiliaryPromptKey.agentSummary
                    ? 'summary example'
                    : '{{output_language}}',
          ),
          const AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.assistant,
            contentEnglish: 'sample reply',
          ),
        ],
      );

  void checkCall(
    int index,
    AuxiliaryPromptKey key,
    String input, {
    bool sns = false,
  }) {
    final turns = calls[index];
    expect(turns, hasLength(4));
    expect(turns[0], {
      'role': 'system',
      'content': sns ? '${key.name}\n- Community mood: lively' : key.name,
    });
    expect(turns[1], {
      'role': 'user',
      'content':
          sns
              ? 'P Test French'
              : key == AuxiliaryPromptKey.agentSummary
              ? 'summary example'
              : 'Japanese',
    });
    expect(turns[2], {'role': 'assistant', 'content': 'sample reply'});
    expect(turns[3]['role'], 'user');
    expect(turns[3]['content'], contains(input));
  }

  Future<void> refresh(WidgetTester tester) async {
    final button = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    await tester.runAsync(() => http.runWithClient(button.onRefresh, client));
    await tester.pumpAndSettle();
  }

  testWidgets('SNS generation applies world overrides to the selected roles', (
    tester,
  ) async {
    await tester.runAsync(
      () => configure(AuxiliaryPromptKey.snsGenerate, sns: true),
    );
    await _open(
      tester,
      CommunityScreen(characterId: chat.character, chatRoomId: chat.room),
    );
    answer =
        "[Post]Auther:'A'|Title:'Generated'|Time:'203004011000'|Content:'x'";
    await refresh(tester);
    expect(calls, hasLength(1));
    checkCall(
      0,
      AuxiliaryPromptKey.snsGenerate,
      'generate community posts',
      sns: true,
    );
    expect(find.text('Generated'), findsOneWidget);
  });

  for (final comment in [false, true]) {
    final key =
        comment
            ? AuxiliaryPromptKey.snsCommentReplies
            : AuxiliaryPromptKey.snsPostReplies;
    testWidgets('SNS ${key.name} uses its own tab on submit', (tester) async {
      await tester.runAsync(() => configure(key, sns: true));
      await _open(
        tester,
        CommunityScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      answer = "[Comment]Auther:'A'|Time:'203004011000'|Content:'answer'";
      await http.runWithClient(() async {
        if (comment) {
          await tester.tap(find.byIcon(Icons.comment_outlined).first);
        } else {
          await tester.tap(find.text('Write Post'));
        }
        await tester.pumpAndSettle();
        final fields = find.byType(TextField);
        await tester.enterText(fields.first, 'author');
        if (!comment) await tester.enterText(fields.at(1), 'title');
        await tester.enterText(fields.last, 'my text');
        await tester.tap(find.byType(FilledButton).last);
        await _waitFor(
          tester,
          () =>
              calls.isNotEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
      }, client);
      expect(calls, hasLength(1));
      checkCall(0, key, 'my text', sns: true);
    });
  }

  testWidgets(
    'news and multiple event articles use distinct templates without accumulating prior examples',
    (tester) async {
      await tester.runAsync(() async {
        await configure(AuxiliaryPromptKey.newsGenerate);
        await configure(AuxiliaryPromptKey.newsEventGenerate);
        final db = await helper.database;
        final now = DateTime.utc(2025).toIso8601String();
        for (final name in ['Event1', 'Event2']) {
          await db.insert('agent_entries', {
            'chat_room_id': chat.room,
            'entry_type': 'event',
            'name': name,
            'data': '{}',
            'created_at': now,
            'updated_at': now,
          });
        }
      });
      await _open(
        tester,
        NewsScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      answer =
          "[Article]Author:'writer'|Title:'Article'|Time:'203004011000'|Content:'x'";
      await refresh(tester);
      expect(calls, hasLength(3));
      checkCall(0, AuxiliaryPromptKey.newsGenerate, 'Current time');
      for (final i in [1, 2]) {
        checkCall(i, AuxiliaryPromptKey.newsEventGenerate, '## Event');
      }
      expect(calls[1].last['content'], isNot(calls[2].last['content']));
      final ids = await tester.runAsync(
        () => helper.getNewsArticleAgentEntryIds(chat.room),
      );
      expect(ids, hasLength(3));
    },
  );

  testWidgets(
    'diary generation appends the selected day after the configured example',
    (tester) async {
      await tester.runAsync(() async {
        await configure(AuxiliaryPromptKey.diaryGenerate);
        final db = await helper.database;
        await db.update(
          'chat_messages',
          {'content': 'hello【👤|】【👤|Test】'},
          where: 'id=?',
          whereArgs: [chat.messages.first],
        );
        await db.delete('diary_entries');
      });
      await _open(
        tester,
        DiaryScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      answer = "[Diary]Author:'writer'|Title:'New diary'|Content:'x'";
      await http.runWithClient(() async {
        await tester.tap(find.text('1'));
        await _waitFor(tester, () => find.text('OK').evaluate().isNotEmpty);
        await tester.tap(find.text('OK'));
        await _waitFor(
          tester,
          () => find.text('New diary').evaluate().isNotEmpty,
        );
      }, client);
      expect(calls, hasLength(1));
      checkCall(0, AuxiliaryPromptKey.diaryGenerate, 'Target date: 2025.01.01');
    },
  );

  test(
    'agent summary sends an example before pin context and marks the pin',
    () async {
      final db = await helper.database;
      await db.update('auto_summary_settings', {
        'chat_room_id': 0,
        'use_sub_model': 1,
      });
      await configure(AuxiliaryPromptKey.agentSummary);
      answer = '{"persons":[],"locations":[],"events":[]}';
      await http.runWithClient(
        () => AgentSummaryService().summarizeUpTo(
          chatRoomId: chat.room,
          pinMessageId: chat.messages.last,
        ),
        client,
      );
      expect(calls, hasLength(1));
      checkCall(0, AuxiliaryPromptKey.agentSummary, 'Test 2');
      expect(
        (await db.query(
          'chat_message_metadata',
          where: 'chat_message_id=?',
          whereArgs: [chat.messages.last],
        )).single['agent_summarized'],
        1,
      );
    },
  );
}
