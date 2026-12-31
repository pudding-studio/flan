import 'dart:async';
import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/models/diary/diary_entry.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/models/prompt/shared_prompt.dart';
import 'package:flan/services/shared_prompt_service.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/providers/community_model_provider.dart';
import 'package:flan/providers/diary_model_provider.dart';
import 'package:flan/providers/localization_provider.dart';
import 'package:flan/providers/sound_notification_provider.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flan/screens/community/community_screen.dart';
import 'package:flan/screens/diary/diary_screen.dart';
import 'package:flan/screens/news/news_screen.dart';
import 'package:flan/screens/settings/auxiliary_prompt_edit_screen.dart';
import 'package:flan/screens/settings/ai_requests_screen.dart';
import 'package:flan/services/agent_summary_service.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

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

class _Notifications extends SoundNotificationProvider {
  int count = 0;
  @override
  Future<void> notifyReply() async {
    count++;
  }
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 250 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(ready(), isTrue);
}

Future<void> _open(
  WidgetTester tester,
  Widget screen, {
  _Notifications? alerts,
}) async {
  await tester.binding.setSurfaceSize(const Size(430, 930));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        if (alerts != null)
          ChangeNotifierProvider<SoundNotificationProvider>.value(
            value: alerts,
          ),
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
  tearDown(rootBundle.clear);
  final helper = DatabaseHelper.instance;
  final service = AuxiliaryPromptService.instance;
  final calls = <List<dynamic>>[];
  final requests = <Map<String, dynamic>>[];
  late ChatFixture chat;
  late String answer;

  MockClient client() => MockClient((request) async {
    requests.add(jsonDecode(request.body));
    calls.add(requests.last['messages']);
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
    requests.clear();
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

  for (final key in [
    AuxiliaryPromptKey.snsGenerate,
    AuxiliaryPromptKey.snsPostReplies,
    AuxiliaryPromptKey.snsCommentReplies,
    AuxiliaryPromptKey.newsGenerate,
    AuxiliaryPromptKey.diaryGenerate,
  ]) {
    for (final scenario in [
      'reopen before completion',
      'reopen after completion',
      if (key == AuxiliaryPromptKey.snsCommentReplies)
        'restore deleted post after completion',
    ]) {
      final reopen = scenario == 'reopen before completion';
      final trashPost = scenario == 'restore deleted post after completion';
      testWidgets('${key.name} survives pop, $scenario', (tester) async {
        final diary = key == AuxiliaryPromptKey.diaryGenerate;
        final news = key == AuxiliaryPromptKey.newsGenerate;
        final comment = key == AuxiliaryPromptKey.snsCommentReplies;
        final submit = comment || key == AuxiliaryPromptKey.snsPostReplies;
        await tester.runAsync(() async {
          await configure(key, sns: !news && !diary);
          if (diary) {
            final db = await helper.database;
            await db.update(
              'chat_messages',
              {'content': 'hello【👤|】【👤|Test】'},
              where: 'id=?',
              whereArgs: [chat.messages.first],
            );
            await db.delete('diary_entries');
          }
        });
        final area =
            diary
                ? GenerationArea.diary
                : news
                ? GenerationArea.news
                : GenerationArea.community;
        final taskKey = (chat.room, area);
        Widget screen() => switch (key) {
          AuxiliaryPromptKey.diaryGenerate => DiaryScreen(
            characterId: chat.character,
            chatRoomId: chat.room,
          ),
          AuxiliaryPromptKey.newsGenerate => NewsScreen(
            characterId: chat.character,
            chatRoomId: chat.room,
          ),
          _ => CommunityScreen(
            characterId: chat.character,
            chatRoomId: chat.room,
          ),
        };
        answer = switch (key) {
          AuxiliaryPromptKey.newsGenerate =>
            "[Article]Author:'writer'|Title:'Probe'|Time:'203004011000'|Content:'fromMock'",
          AuxiliaryPromptKey.diaryGenerate =>
            "[Diary]Author:'writer'|Title:'Probe'|Content:'fromMock'",
          AuxiliaryPromptKey.snsGenerate =>
            "[Post]Auther:'A'|Title:'Probe'|Time:'203004011000'|Content:'fromMock'",
          _ => "[Comment]Auther:'A'|Time:'203004011000'|Content:'fromMock'",
        };
        final alerts = _Notifications();
        addTearDown(alerts.dispose);
        await _open(tester, const Scaffold(body: Text('base')), alerts: alerts);
        final nav = Navigator.of(tester.element(find.text('base')));
        Future<void> show() async {
          nav.push(MaterialPageRoute<void>(builder: (_) => screen()));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }

        await show();
        await _waitFor(
          tester,
          () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
        final source = tester.element(find.byType(screen().runtimeType));
        final release = Completer<void>();
        var sent = 0;
        await http.runWithClient(
          () async {
            if (!diary && !submit) {
              unawaited(
                tester
                    .widget<RefreshIndicator>(find.byType(RefreshIndicator))
                    .onRefresh(),
              );
            } else if (diary) {
              await tester.tap(find.text('1'));
              await _waitFor(
                tester,
                () => find.text('OK').evaluate().isNotEmpty,
              );
              await tester.tap(find.text('OK'));
            } else {
              await tester.tap(
                comment
                    ? find.byIcon(Icons.comment_outlined).first
                    : find.text('Write Post'),
              );
              await tester.pumpAndSettle();
              final fields = find.byType(TextField);
              await tester.enterText(fields.first, 'author');
              if (!comment) await tester.enterText(fields.at(1), 'probe title');
              await tester.enterText(fields.last, 'my probe');
              await tester.pump();
              await tester.tap(find.byType(FilledButton).last);
            }
            await _pumpUntil(tester, () => sent > 0);
            await tester.pump(const Duration(milliseconds: 600));
            nav.pop();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 700));
            await tester.pump();
            expect(source.mounted, isFalse);
            if (trashPost) {
              await tester.runAsync(
                () => TrashStore.move(TrashKind.post, [chat.post]),
              );
            }
            if (reopen) {
              await show();
              await _pumpUntil(
                tester,
                () => find.byTooltip('Stop generation').evaluate().isNotEmpty,
              );
              if (!diary) {
                await _pumpUntil(
                  tester,
                  () => find.byType(RefreshIndicator).evaluate().isNotEmpty,
                );
                await tester
                    .widget<RefreshIndicator>(find.byType(RefreshIndicator))
                    .onRefresh();
              }
            }
            expect(alerts.count, 0);
            release.complete();
            await _pumpUntil(
              tester,
              () => GenerationTasks.instance.current(taskKey) == null,
            );
            if (trashPost) {
              await tester.runAsync(() async {
                expect(await helper.readCommunityPosts(chat.room), isEmpty);
                await TrashStore.restore((await TrashStore.list()).single.id);
              });
            }
            if (!reopen) await show();
            await _waitFor(
              tester,
              () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
            );
          },
          () => MockClient((req) async {
            sent++;
            await release.future;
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
          }),
        );
        expect(sent, 1);
        expect(alerts.count, 1);
        expect(find.byTooltip('Stop generation'), findsNothing);
        final table = switch (key) {
          AuxiliaryPromptKey.snsGenerate => 'community_posts',
          AuxiliaryPromptKey.newsGenerate => 'news_articles',
          AuxiliaryPromptKey.diaryGenerate => 'diary_entries',
          _ => 'community_comments',
        };
        final saved = await tester.runAsync(() async {
          final db = await helper.database;
          return (await db.query(
            table,
            where: "content LIKE '%fromMock%'",
          )).length;
        });
        expect(saved, 1);
        if (!reopen && diary) {
          await tester.tap(find.text('1'));
          await _waitFor(
            tester,
            () => find.text('Probe').evaluate().isNotEmpty,
          );
        }
        expect(
          find.text(submit ? 'fromMock' : 'Probe', findRichText: true),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final cancel in [false, true]) {
    testWidgets(
      'SNS detached request ${cancel ? "stopped from monitor" : "retries on return"}',
      (tester) async {
        await tester.runAsync(
          () => configure(AuxiliaryPromptKey.snsGenerate, sns: true),
        );
        final alerts = _Notifications();
        addTearDown(alerts.dispose);
        await _open(tester, const Scaffold(body: Text('base')), alerts: alerts);
        final nav = Navigator.of(tester.element(find.text('base')));
        Future<void> enter(Widget screen) async {
          nav.push(MaterialPageRoute<void>(builder: (_) => screen));
          await tester.pump();
          await _waitFor(
            tester,
            () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
          );
        }

        Widget sns() =>
            CommunityScreen(characterId: chat.character, chatRoomId: chat.room);
        await enter(sns());
        final gate = Completer<void>();
        var sent = false;
        final key = (chat.room, GenerationArea.community);
        const valid =
            "[Post]Auther:'A'|Title:'Late'|Time:'203004011000'|Content:'late'";
        await http.runWithClient(
          () async {
            unawaited(
              tester
                  .widget<RefreshIndicator>(find.byType(RefreshIndicator))
                  .onRefresh(),
            );
            await _pumpUntil(tester, () => sent);
            nav.pop();
            await tester.pumpAndSettle();
            if (cancel) {
              await enter(const AiRequestsScreen());
              expect(find.byTooltip('Stop generation'), findsOneWidget);
              await tester.tap(find.byTooltip('Stop generation'));
              await _pumpUntil(
                tester,
                () => GenerationTasks.instance.current(key) == null,
              );
              await tester.pump();
              expect(find.text('No active requests.'), findsOneWidget);
            }
            gate.complete();
            await _pumpUntil(
              tester,
              () => GenerationTasks.instance.current(key) == null,
            );
            await _waitFor(
              tester,
              () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
            );
          },
          () => MockClient((req) async {
            sent = true;
            await gate.future;
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': cancel ? valid : 'broken'},
                  },
                ],
              }),
              200,
            );
          }),
        );
        expect(alerts.count, 0);
        final initial = await tester.runAsync(
          () => helper.readCommunityPosts(chat.room),
        );
        expect(initial, hasLength(1));
        if (cancel) {
          expect(GenerationTasks.instance.failed(key), isNull);
          nav.pop();
          await tester.pumpAndSettle();
          await enter(sns());
          expect(find.text('Late'), findsNothing);
          expect(find.text('Retry'), findsNothing);
        } else {
          await enter(sns());
          expect(find.text('Retry'), findsOneWidget);
          answer = valid;
          await http.runWithClient(() async {
            await tester.tap(find.text('Retry'));
            await _waitFor(
              tester,
              () => find.text('Late').evaluate().isNotEmpty,
            );
          }, client);
          expect(alerts.count, 1);
          expect(calls, hasLength(1));
          expect(GenerationTasks.instance.failed(key), isNull);
        }
      },
    );
  }

  testWidgets('a failed SNS post keeps the draft for one retry after reopening', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await configure(AuxiliaryPromptKey.snsPostReplies, sns: true);
      await (await helper.database).execute(
        "CREATE TRIGGER reject BEFORE INSERT ON community_comments BEGIN SELECT RAISE(ABORT,'test'); END",
      );
    });
    final alerts = _Notifications();
    addTearDown(alerts.dispose);
    Widget sns() =>
        CommunityScreen(characterId: chat.character, chatRoomId: chat.room);
    await _open(tester, sns(), alerts: alerts);
    answer = "[Comment]Auther:'writer'|Time:'203004011000'|Content:'one reply'";
    await http.runWithClient(() async {
      await tester.tap(find.text('Write Post'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.first, 'author');
      await tester.enterText(fields.at(1), 'post title');
      await tester.enterText(fields.last, 'untouched draft');
      await tester.pump();
      await tester.tap(find.byType(FilledButton).last);
      await _waitFor(tester, () => find.text('Retry').evaluate().isNotEmpty);
    }, client);
    expect(alerts.count, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final db = await helper.database;
      await db.execute('DROP TRIGGER reject');
      expect((await helper.readCommunityPosts(chat.room)), hasLength(1));
    });
    await _open(tester, sns(), alerts: alerts);
    expect(find.text('Retry'), findsOneWidget);
    await http.runWithClient(() async {
      await tester.tap(find.text('Retry'));
      await _waitFor(
        tester,
        () => find.text('one reply').evaluate().isNotEmpty,
      );
    }, client);
    expect(find.text('untouched draft'), findsOneWidget);
    expect(alerts.count, 1);
    expect(calls, hasLength(2));
    final saved = await tester.runAsync(
      () => helper.readCommunityPosts(chat.room),
    );
    expect(saved, hasLength(2));
    await tester.tap(find.text('Write Post'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller?.text,
      isEmpty,
    );
  });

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

  testWidgets('preview tests unsaved messages without changing the preset', (
    tester,
  ) async {
    const key = AuxiliaryPromptKey.snsGenerate;
    await tester.runAsync(() async {
      await configure(key, sns: true);
      await service.save(
        (await service.get(key)).copyWith(
          generation: AuxiliaryGeneration(
            modelId: ChatModel.gpt62Astra.name,
            temperature: 0.15,
            maxOutputTokens: 222,
          ),
        ),
      );
    });
    await _open(
      tester,
      const AuxiliaryPromptEditScreen(promptKey: key, title: 'SNS'),
    );
    await tester.enterText(
      find.byKey(const ValueKey('aux-text-0-false')),
      'Draft {{char}} {{unknown}}',
    );
    await tester.tap(find.byTooltip('Preview request'));
    await _waitFor(tester, () => find.text('Run test').evaluate().isNotEmpty);
    expect(find.text('Draft Character {{unknown}}'), findsOneWidget);
    expect(
      find.textContaining('Missing or unsupported variable'),
      findsOneWidget,
    );
    expect(find.textContaining('Estimated tokens'), findsNWidgets(5));
    expect(
      find.textContaining('OpenAI · T=0.15 · Maximum output tokens 222'),
      findsOneWidget,
    );
    expect(
      find.textContaining('3 · Assistant · Estimated tokens'),
      findsOneWidget,
    );
    expect(calls, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('Sample input')),
      'one test',
    );
    await tester.pump();
    final run = find.text('Run test');
    await tester.ensureVisible(run);
    await tester.pumpAndSettle();
    answer = 'preview only';
    await http.runWithClient(() async {
      await tester.tap(run);
      await _waitFor(tester, () => find.text(answer).evaluate().isNotEmpty);
    }, client);
    expect(requests.single['model'], ChatModel.gpt62Astra.modelId);
    expect(requests.single['temperature'], 0.15);
    expect(requests.single['max_tokens'], 222);
    expect(calls.single.map((m) => m['content']), [
      'Draft Character {{unknown}}',
      'User Character Japanese',
      'sample reply',
      'one test',
    ]);
    expect(
      (await tester.runAsync(() => service.get(key)))!.contentNative,
      key.name,
    );
  });

  test(
    'preview reports skipped blanks and treats substituted values literally',
    () {
      final skipped = <int>[];
      final missing = <String>[];
      final draft = AuxiliaryPrompt(
        key: AuxiliaryPromptKey.snsGenerate,
        contentNative: '   ',
        contentEnglish: '',
        useEnglish: false,
        updatedAt: DateTime.now(),
        additionalMessages: const [
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.user,
            contentNative: '{{user}} {{char}} {{missing}}',
          ),
        ],
      );
      final payload = AuxiliaryPromptRequest.fromPrompt(
        draft,
        variables: {'user': '{{char}}', 'char': ''},
        onBlank: skipped.add,
        onUnresolved: missing.add,
      );
      expect(skipped, [1]);
      expect(missing, ['{{char}}', '{{missing}}']);
      expect(
        payload.withHistory([]).single['parts'].first['text'],
        '{{char}}  {{missing}}',
      );
    },
  );

  testWidgets(
    'character overrides send the preset model and parameters, missing models fail closed',
    (tester) async {
      const key = AuxiliaryPromptKey.snsGenerate;
      final model = ChatModel.gpt62Astra;
      late int id;
      await tester.runAsync(() async {
        final base = await service.get(key);
        await service.edit(key, (c) {
          id = c.add(
            'alt',
            base.copyWith(
              contentNative: 'character override',
              useEnglish: false,
              generation: AuxiliaryGeneration(
                modelId: model.name,
                temperature: 0.23,
                maxOutputTokens: 456,
              ),
            ),
          );
          c.assign(id, characterId: chat.character);
        });
      });
      await _open(
        tester,
        CommunityScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      answer =
          "[Post]Auther:'A'|Title:'Variant'|Time:'203004011000'|Content:'x'";
      await refresh(tester);
      expect(requests.single['model'], model.modelId);
      expect(requests.single['temperature'], 0.23);
      expect(requests.single['max_tokens'], 456);
      expect(calls.single.first['content'], contains('character override'));
      await tester.runAsync(() async {
        final original = await service.get(key, characterId: chat.character);
        await service.save(
          original.copyWith(
            generation: const AuxiliaryGeneration(modelId: 'custom:missing'),
          ),
          presetId: id,
        );
      });
      await refresh(tester);
      expect(calls, hasLength(1));
    },
  );

  testWidgets(
    'SNS drawer selects a shared preset for one character and uses local parameters',
    (tester) async {
      const key = AuxiliaryPromptKey.snsGenerate;
      await tester.runAsync(() async {
        final original = await service.get(key);
        await service.save(
          original.copyWith(
            generation: const AuxiliaryGeneration(
              temperature: .4,
              topP: .65,
              presencePenalty: .7,
              frequencyPenalty: -.1,
            ),
          ),
        );
        await SharedPromptService.save(
          SharedPrompt(
            name: 'Daily',
            messages: const [
              AuxiliaryPromptMessage(
                contentNative: 'Shared {{format}} 끝 {{output_language}}',
              ),
            ],
          ),
        );
      });
      await _open(
        tester,
        CommunityScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      final picker = find.byKey(const ValueKey('sns-prompt-snsGenerate'));
      Future<void> drawer() async {
        await tester.tap(find.byIcon(Icons.menu));
        await _waitFor(tester, () => picker.evaluate().isNotEmpty);
        await tester.ensureVisible(picker);
        await tester.pumpAndSettle();
      }

      Future<void> select(Finder label) async {
        await tester.tap(picker);
        await tester.pumpAndSettle();
        await tester.tap(label.last);
        await _waitFor(
          tester,
          () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
        );
        tester
            .state<ScaffoldState>(find.byType(Scaffold).first)
            .closeEndDrawer();
        await tester.pumpAndSettle();
      }

      await drawer();
      expect(
        find.byKey(const ValueKey('sns-prompt-snsPostReplies')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sns-prompt-snsCommentReplies')),
        findsOneWidget,
      );
      await select(find.text('Shared preset · Daily'));
      answer =
          "[Post]Auther:'A'|Title:'Shared title'|Time:'203004011000'|Content:'x'";
      // The drawer initializes the model provider in the widget clock.
      await http.runWithClient(() async {
        final refresh = tester.widget<RefreshIndicator>(
          find.byType(RefreshIndicator),
        );
        unawaited(refresh.onRefresh());
        await _waitFor(
          tester,
          () => find.text('Shared title').evaluate().isNotEmpty,
        );
      }, client);
      final sent = calls.single.first['content'] as String;
      expect(sent, startsWith('Shared '));
      expect(sent, contains('[Post]'));
      expect(sent, contains('끝 French'));
      expect(sent, isNot(contains('{{format}}')));
      expect(requests.single['temperature'], .4);
      expect(requests.single['top_p'], .65);
      expect(requests.single['presence_penalty'], .7);
      expect(requests.single['frequency_penalty'], -.1);
      final global = await tester.runAsync(() => service.get(key));
      expect(global!.contentNative, isNot(startsWith('Shared ')));
      await drawer();
      await select(find.textContaining('Follow global setting'));
      expect(
        (await tester.runAsync(() => service.catalog(key)))!.assignments,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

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
        await tester.pump();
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

  testWidgets('SNS stop button releases the spinner and ignores late content', (
    tester,
  ) async {
    await tester.runAsync(
      () => configure(AuxiliaryPromptKey.snsGenerate, sns: true),
    );
    await _open(
      tester,
      CommunityScreen(characterId: chat.character, chatRoomId: chat.room),
    );
    late Completer<void> release;
    late Future<void> sending;
    final run =
        tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .onRefresh;
    await tester.runAsync(() async {
      final started = Completer<void>();
      release = Completer<void>();
      sending = http.runWithClient(
        run,
        () => MockClient((request) async {
          started.complete();
          await release.future;
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content':
                        "[Post]Auther:'A'|Title:'Late'|Time:'203004011000'|Content:'x'",
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      await started.future.timeout(const Duration(seconds: 5));
    });
    await tester.pump();
    await tester.tap(find.byTooltip('Stop generation'));
    await tester.pump();
    await tester.runAsync(() => sending.timeout(const Duration(seconds: 3)));
    release.complete();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Stop generation'), findsNothing);
    expect(find.text('Generation stopped.'), findsOneWidget);
    expect(find.text('Late'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    answer = "[Post]Auther:'A'|Title:'New'|Time:'203004011000'|Content:'x'";
    await refresh(tester);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Late'), findsNothing);
  });

  testWidgets('failed SNS refresh offers a single working retry', (
    tester,
  ) async {
    await tester.runAsync(
      () => configure(AuxiliaryPromptKey.snsGenerate, sns: true),
    );
    await _open(
      tester,
      CommunityScreen(characterId: chat.character, chatRoomId: chat.room),
    );
    answer = 'malformed';
    await refresh(tester);
    expect(find.text('Retry'), findsOneWidget);
    answer =
        "[Post]Auther:'A'|Title:'Recovered'|Time:'203004011000'|Content:'x'";
    await http.runWithClient(() async {
      await tester.tap(find.text('Retry'));
      await _waitFor(
        tester,
        () => find.text('Recovered').evaluate().isNotEmpty,
      );
    }, client);
    expect(calls, hasLength(2));
    expect(find.text('Retry'), findsNothing);
  });
  testWidgets('overlapping refreshes share one SNS generation', (tester) async {
    await tester.runAsync(
      () => configure(AuxiliaryPromptKey.snsGenerate, sns: true),
    );
    await _open(
      tester,
      CommunityScreen(characterId: chat.character, chatRoomId: chat.room),
    );
    answer =
        "[Post]Auther:'A'|Title:'Generated'|Time:'203004011000'|Content:'x'";
    final run =
        tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .onRefresh;
    await tester.runAsync(
      () => http.runWithClient(() => Future.wait([run(), run()]), client),
    );
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(find.text('Generated'), findsOneWidget);
  });

  testWidgets(
    'news retry keeps completed steps pending until the whole batch is valid',
    (tester) async {
      await tester.runAsync(() async {
        await configure(AuxiliaryPromptKey.newsGenerate);
        await configure(AuxiliaryPromptKey.newsEventGenerate);
        final now = DateTime.utc(2026).toIso8601String();
        await (await helper.database).insert('agent_entries', {
          'chat_room_id': chat.room,
          'entry_type': 'event',
          'name': 'Test event',
          'data': '{}',
          'created_at': now,
          'updated_at': now,
        });
      });
      await _open(
        tester,
        NewsScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      Future<void> run() async {
        final refresh =
            tester
                .widget<RefreshIndicator>(find.byType(RefreshIndicator))
                .onRefresh;
        await tester.runAsync(
          () => http.runWithClient(
            refresh,
            () => MockClient((req) async {
              calls.add(jsonDecode(req.body)['messages']);
              final text =
                  calls.length == 2
                      ? 'malformed'
                      : "[Article]Author:'writer'|Title:'Article'|Time:'203004011000'|Content:'x'";
              return http.Response(
                jsonEncode({
                  'choices': [
                    {
                      'message': {'content': text},
                    },
                  ],
                }),
                200,
              );
            }),
          ),
        );
        await tester.pumpAndSettle();
      }

      await run();
      expect(calls, hasLength(2));
      expect(
        await tester.runAsync(() => helper.readNewsArticles(chat.room)),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _open(
        tester,
        NewsScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      expect(find.byTooltip('Retry'), findsOneWidget);
      await run();
      expect(calls, hasLength(3));
      expect(calls[2].first, calls[1].first);
      expect(
        await tester.runAsync(() => helper.readNewsArticles(chat.room)),
        hasLength(3),
      );
    },
  );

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

  testWidgets(
    'diary regeneration keeps the old entry on unusable output and can retry',
    (tester) async {
      await tester.runAsync(() async {
        await configure(AuxiliaryPromptKey.diaryGenerate);
        await (await helper.database).update('diary_entries', {
          'date': '2025.01.01',
        });
      });
      await _open(
        tester,
        DiaryScreen(characterId: chat.character, chatRoomId: chat.room),
      );
      await tester.tap(find.text('1'));
      await _waitFor(
        tester,
        () => find.byIcon(Icons.refresh).evaluate().isNotEmpty,
      );

      Future<void> regenerate(String output) async {
        answer = output;
        final before = calls.length;
        await http.runWithClient(() async {
          await tester.tap(find.byIcon(Icons.refresh));
          await tester.pumpAndSettle();
          await tester.tap(find.text('OK'));
          await _waitFor(
            tester,
            () =>
                calls.length > before &&
                find.byType(CircularProgressIndicator).evaluate().isEmpty,
          );
        }, client);
      }

      Future<List<String>> titles() async {
        final rows = await tester.runAsync(
          () => helper.readDiaryEntriesByDate(chat.room, '2025.01.01'),
        );
        return rows!.map((entry) => entry.title).toList();
      }

      await regenerate('[Diary]Author:\'A\'|Title:\'Incomplete\'');
      expect(await titles(), ['title']);
      expect(find.text('title'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await regenerate("[Diary]Author:'A'|Title:'Updated'|Content:'body'");
      expect(await titles(), ['Updated']);
      expect(find.text('Updated'), findsOneWidget);
    },
  );

  test(
    'diary replacement rolls back a late failure and rejects stale edits',
    () async {
      final db = await helper.database;
      const day = '2025-01-01';
      final existing = await helper.readDiaryEntriesByDate(chat.room, day);
      final original = existing.single;
      await helper.createDiaryEntry(original.copyWith(date: 'next day'));
      final entries = [
        original.copyWith(content: 'first'),
        original.copyWith(content: 'second'),
      ];
      Future<bool> replace(List<DiaryEntry> previous) => helper.replaceDiaryDay(
        chatRoomId: chat.room,
        date: day,
        expected: previous,
        entries: entries,
      );
      await db.execute("""
      CREATE TRIGGER fail_insert BEFORE INSERT ON diary_entries
      WHEN NEW.content = 'second'
      BEGIN SELECT RAISE(ABORT, 'failed to insert'); END;
    """);
      await expectLater(replace(existing), throwsA(isA<DatabaseException>()));
      expect(
        (await helper.readDiaryEntriesByDate(chat.room, day)).single.toMap(),
        original.toMap(),
      );
      await db.execute('DROP TRIGGER fail_insert');
      await helper.updateDiaryEntryText(
        original.id!,
        title: 'edited',
        content: 'manual change',
      );
      expect(await replace(existing), isFalse);
      final changed = await helper.readDiaryEntriesByDate(chat.room, day);
      expect(changed.single.content, 'manual change');
      expect(await replace(changed), isTrue);
      expect(
        (await helper.readDiaryEntriesByDate(
          chat.room,
          day,
        )).map((e) => e.content),
        ['first', 'second'],
      );
      expect(
        (await helper.readDiaryEntriesByDate(
          chat.room,
          'next day',
        )).single.content,
        original.content,
      );
      await helper.deleteChatRoom(chat.room);
      expect(await replace([]), isFalse);
    },
  );

  testWidgets(
    'translation changes only the selected example and retains its role',
    (tester) async {
      const key = AuxiliaryPromptKey.snsGenerate;
      await tester.runAsync(() async {
        await configure(key, sns: true);
        await service.get(AuxiliaryPromptKey.chatTranslation);
      });
      await _open(
        tester,
        const AuxiliaryPromptEditScreen(promptKey: key, title: 'SNS'),
      );
      final translate = find.byIcon(Icons.translate).at(1);
      await tester.ensureVisible(translate);
      await tester.pumpAndSettle();
      answer = 'translated {{user}} {{char}} {{output_language}}';
      await http.runWithClient(() async {
        await tester.tap(translate);
        await _waitFor(
          tester,
          () => find.text('Translation completed').evaluate().isNotEmpty,
        );
      }, client);
      expect(calls.single.last, {
        'role': 'user',
        'content': '{{user}} {{char}} {{output_language}}',
      });
      expect(find.text(answer), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
      final saved = (await tester.runAsync(() => service.get(key)))!;
      expect(saved.messages.map((m) => m.role), AuxiliaryPromptRole.values);
      expect(saved.messages.map((m) => m.contentEnglish), [
        '',
        answer,
        'sample reply',
      ]);
      expect(
        saved.messages[1].contentNative,
        '{{user}} {{char}} {{output_language}}',
      );
      expect(saved.useEnglish, isTrue);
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
