import 'dart:async';
import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/character/persona.dart';
import 'package:flan/models/character/start_scenario.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/model_preset.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/screens/character/character_screen.dart';
import 'package:flan/screens/character/character_view_screen.dart';
import 'package:flan/screens/character/tabs/character_info_tab.dart';
import 'package:flan/screens/chat/chat_room_screen.dart';
import 'package:flan/screens/chat/chat_screen.dart';
import 'package:flan/screens/chat/widgets/chat_message_bubble.dart';
import 'package:flan/screens/global_search_screen.dart';
import 'package:flan/screens/settings/trash_screen.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/screens/community/widgets/community_post_card.dart';
import 'package:flan/screens/diary/diary_detail_screen.dart';
import 'package:flan/widgets/chat/chat_room_list_entry.dart';
import 'package:flan/screens/chat/chat_sending_phase.dart';
import 'package:flan/screens/chat/widgets/chat_room_input_bar.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flan/screens/chat/widgets/chat_room_drawer.dart';
import 'package:flan/services/default_seeder_service.dart';
import 'package:flan/services/chat_branch_service.dart';
import 'package:flan/widgets/common/common_dropdown_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'app_locale': 'ko',
      'tutorial_completed': true,
      'chat_model_provider': 'googleAIStudio',
      'chat_model': 'geminiPro25',
    });
    PackageInfo.setMockInitialValues(
      appName: 'Flan',
      packageName: 'com.flanapp.flan',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  Future<void> waitFor(
    WidgetTester tester,
    bool Function() ready, {
    bool settle = true,
  }) async {
    for (var i = 0; i < 200 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ready(), isTrue);
    if (settle) await tester.pumpAndSettle();
  }

  Future<ScaffoldState> open(WidgetTester tester, int first) async {
    final context = tester.element(find.byType(CharacterScreen));
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatRoomScreen(chatRoomId: first),
      ),
    );
    final target = find.descendant(
      of: find.byType(ChatRoomScreen),
      matching: find.byIcon(Icons.search),
    );
    await waitFor(tester, () => target.evaluate().isNotEmpty);
    final scaffold = Scaffold.of(tester.element(target.first));
    scaffold.openEndDrawer();
    await waitFor(tester, () => find.text('채팅창 설정').evaluate().isNotEmpty);
    return scaffold;
  }

  Future<void> configureChatModel() async {
    final prefs = await SharedPreferences.getInstance();
    final model = UnifiedModel.fromChatModel(ChatModel.gpt6Astra);
    await prefs.remove('chat_model_provider');
    await prefs.setString('chat_model', ChatModel.gpt6Astra.name);
    await prefs.setString('sub_model', ChatModel.gpt6Astra.name);
    await prefs.setString('api_key_${model.apiKeyType}', 'test-only');
  }

  testWidgets(
    'new chat starts with last sent settings and respects manual choices',
    (tester) async {
      late ChatFixture fix;
      late int prompt, persona, scenario;
      await tester.runAsync(() async {
        await DefaultSeederService().seedDefaultChatPrompts();
        fix = await seedChat(await helper.database, 'Inherit');
        await configureChatModel();
        prompt = await helper.createChatPrompt(ChatPrompt(name: 'My prompt'));
        persona = await helper.createPersona(
          Persona(characterId: fix.character, name: 'Last persona', order: 1),
        );
        scenario = await helper.createStartScenario(
          StartScenario(
            characterId: fix.character,
            name: 'Last start',
            order: 1,
          ),
        );
        final room = (await helper.readChatRoom(fix.room))!;
        await helper.updateChatRoom(
          room.copyWith(
            selectedChatPromptId: prompt,
            selectedPersonaId: persona,
            selectedStartScenarioId: scenario,
            modelPreset: 'secondary',
            autoPinByMessageCount: null,
          ),
        );
        await helper.saveOutgoingMessage(
          ChatMessage(
            chatRoomId: fix.room,
            role: MessageRole.user,
            content: 'sent',
          ),
          'sent',
          [],
        );
        await helper.updateChatRoom(room);
      });
      await tester.pumpWidget(const MyApp());
      await waitFor(tester, () => find.text('Inherit').evaluate().isNotEmpty);
      final nav = Navigator.of(tester.element(find.byType(CharacterScreen)));
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => CharacterViewScreen(characterId: fix.character),
        ),
      );
      final start = find.text('새 채팅');
      await waitFor(tester, () => start.evaluate().isNotEmpty);
      final info = tester.widget<CharacterInfoTab>(
        find.byType(CharacterInfoTab),
      );
      expect(info.selectedPersonaIndex, 1);
      expect(info.selectedScenarioIndex, 1);
      info.onScenarioIndexChanged(0);
      await tester.pump();
      await tester.tap(start);
      await waitFor(
        tester,
        () => find.byType(ChatRoomInputBar).evaluate().isNotEmpty,
      );
      final id =
          tester.widget<ChatRoomScreen>(find.byType(ChatRoomScreen)).chatRoomId;
      await tester.runAsync(() async {
        final fresh = (await helper.readChatRoom(id))!;
        expect(fresh.selectedChatPromptId, prompt);
        expect(fresh.selectedPersonaId, persona);
        expect(fresh.selectedStartScenarioId, info.startScenarios.first.id);
        expect(fresh.modelPreset, 'secondary');
        expect(fresh.showImages, isFalse);
        expect(fresh.autoPinByMessageCount, isNull);
        expect(fresh.memo, isEmpty);
        expect(await helper.readChatMessagesByChatRoom(id), isEmpty);
      });
      final input = tester.widget<ChatRoomInputBar>(
        find.byType(ChatRoomInputBar),
      );
      final key = (id, GenerationArea.chat);
      var sent = false;
      await http.runWithClient(
        () async {
          input.controller.text = 'first turn';
          input.onSend();
          await waitFor(
            tester,
            () => sent && GenerationTasks.instance.current(key) == null,
          );
        },
        () => MockClient((request) async {
          sent = true;
          return http.Response(
            '{"choices":[{"message":{"content":"ok"}}]}',
            200,
          );
        }),
      );
      expect(GenerationTasks.instance.failed(key), isNull);
      nav.pop();
      await waitFor(tester, () => start.evaluate().isNotEmpty);
      await tester.tap(find.text('채팅').last);
      await tester.pumpAndSettle();
      await tester.tap(start);
      await waitFor(
        tester,
        () => find.byType(ChatRoomInputBar).evaluate().isNotEmpty,
      );
      final next =
          tester.widget<ChatRoomScreen>(find.byType(ChatRoomScreen)).chatRoomId;
      await tester.runAsync(() async {
        final second = (await helper.readChatRoom(next))!;
        expect(second.selectedStartScenarioId, info.startScenarios.first.id);
        expect(second.selectedPersonaId, persona);
        expect(second.selectedChatPromptId, prompt);
        expect(await helper.readChatMessagesByChatRoom(next), isEmpty);
      });
    },
  );

  for (final scenario in ['animated', 'delayed', 'search', 'edit']) {
    testWidgets('send closes the keyboard gap - $scenario', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 824);
      const navigationBar = FakeViewPadding(bottom: 24);
      tester.view.viewPadding = navigationBar;
      tester.view.padding = navigationBar;
      addTearDown(tester.view.reset);
      late ChatFixture fix;
      await tester.runAsync(() async {
        final db = await helper.database;
        fix = await seedChat(db, 'Keyboard');
        await db.update(
          'chat_messages',
          {'content': List.generate(60, (i) => 'line $i').join('\n')},
          where: 'id=?',
          whereArgs: [fix.messages[1]],
        );
        await configureChatModel();
      });
      await tester.pumpWidget(const MyApp());
      await waitFor(tester, () => find.text('Keyboard').evaluate().isNotEmpty);
      Navigator.of(tester.element(find.byType(CharacterScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatRoomScreen(chatRoomId: fix.room),
        ),
      );
      final input = find.byType(ChatRoomInputBar);
      final field = find.descendant(
        of: input,
        matching: find.byType(TextField),
      );
      await waitFor(tester, () => field.evaluate().isNotEmpty);
      final floor = tester.getRect(input).bottom;
      final restingField = tester.getRect(field).bottom;
      expect(floor, 824);
      await tester.enterText(field, 'first\nsecond\nthird');
      tester.view.padding = FakeViewPadding.zero;
      tester.view.viewInsets = const FakeViewPadding(bottom: 308);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.getRect(input).bottom, closeTo(floor - 308, 1));
      final key = (fix.room, GenerationArea.chat);
      final gate = Completer<void>();
      var calls = 0;

      await http.runWithClient(
        () async {
          try {
            await tester.tap(
              find.descendant(of: input, matching: find.byIcon(Icons.send)),
            );
            await tester.pump();
            expect(tester.getRect(input).bottom, closeTo(floor, 1));
            await tester.pump();
            if (scenario == 'animated') {
              for (final height in [265.0, 172.0, 60.0, 0.0]) {
                tester.view.viewInsets = FakeViewPadding(bottom: height);
                if (height == 0) tester.view.padding = navigationBar;
                await tester.pump(const Duration(milliseconds: 45));
              }
            }
            await waitFor(tester, () => calls > 0, settle: false);
            await tester.pump(const Duration(milliseconds: 500));
            await tester.pump();
            expect(tester.testTextInput.isVisible, isFalse);
            expect(
              tester.widget<ChatRoomInputBar>(input).focusNode.hasFocus,
              isFalse,
            );
            expect(tester.getRect(input).bottom, closeTo(floor, 1));
            expect(tester.getRect(field).bottom, closeTo(restingField, 1));
            final sent = find.byWidgetPredicate(
              (w) =>
                  w is ChatMessageBubble && w.message.content.contains('third'),
            );
            expect(
              tester.getRect(sent).bottom,
              closeTo(tester.getRect(input).top, 1),
            );
            // Another field can open the keyboard before the old inset clears.
            if (scenario == 'search' || scenario == 'edit') {
              if (scenario == 'search') {
                await tester.tap(find.byIcon(Icons.search));
              } else {
                await tester.tap(
                  find.descendant(
                    of: sent,
                    matching: find.byIcon(Icons.edit_outlined),
                  ),
                );
                await tester.pump();
                await tester.tap(
                  find.descendant(of: sent, matching: find.byType(TextField)),
                );
              }
              await waitFor(
                tester,
                () => tester.testTextInput.isVisible,
                settle: false,
              );
              await tester.pump();
              expect(tester.getRect(input).bottom, closeTo(floor - 308, 1));
              return;
            }
          } finally {
            gate.complete();
            await waitFor(
              tester,
              () => GenerationTasks.instance.current(key) == null,
            );
          }
          expect(tester.getRect(input).bottom, closeTo(floor, 1));
          expect(tester.getRect(field).bottom, closeTo(restingField, 1));
          await tester.tap(field);
          tester.view.padding = FakeViewPadding.zero;
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.pumpAndSettle();
          expect(tester.testTextInput.isVisible, isTrue);
          expect(tester.getRect(input).bottom, closeTo(floor - 280, 1));
        },
        () => MockClient((request) async {
          calls++;
          await gate.future;
          return http.Response(
            '{"choices":[{"message":{"content":"reply"}}]}',
            200,
          );
        }),
      );
      expect(calls, 1);
    });
  }

  for (final scenario in [
    'reopen early',
    'reopen after save',
    'retry on return',
    'delete sent message while waiting',
    'trash room while waiting',
  ]) {
    final reopenEarly = scenario == 'reopen early';
    final retry = scenario == 'retry on return';
    final deleteSent = scenario == 'delete sent message while waiting';
    final trashRoom = scenario == 'trash room while waiting';
    testWidgets('chat persists after pop, $scenario', (tester) async {
      late ChatFixture fix;
      await tester.runAsync(() async {
        await DefaultSeederService().seedDefaultChatPrompts();
        final db = await helper.database;
        fix = await seedChat(db, 'ChatCheck');
        await configureChatModel();
      });
      await tester.pumpWidget(const MyApp());
      await waitFor(tester, () => find.text('ChatCheck').evaluate().isNotEmpty);
      final nav = Navigator.of(tester.element(find.byType(CharacterScreen)));
      final input = find.byType(ChatRoomInputBar);
      final key = (fix.room, GenerationArea.chat);
      Future<void> until(bool Function() ready) async {
        for (int i = 0; i < 200 && !ready(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(ready(), isTrue);
      }

      Future<void> openChat() async {
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => ChatRoomScreen(chatRoomId: fix.room),
          ),
        );
        await until(() => input.evaluate().isNotEmpty);
        await tester.pump(const Duration(milliseconds: 650));
      }

      await openChat();
      final source = tester.element(find.byType(ChatRoomScreen));
      final bar = tester.widget<ChatRoomInputBar>(input);
      final gate = Completer<void>();
      var calls = 0;
      await http.runWithClient(
        () async {
          bar.controller.text = 'test user input';
          bar.onSend();
          await until(() => calls > 0);
          if (deleteSent) {
            final sent = GenerationTasks.instance.current(key)!.sentMessageId!;
            final bubble = find.byWidgetPredicate(
              (w) => w is ChatMessageBubble && w.message.id == sent,
            );
            await tester.pump(const Duration(milliseconds: 400));
            await tester.tap(
              find.descendant(
                of: bubble,
                matching: find.byIcon(Icons.delete_outline),
              ),
            );
            await tester.pump(const Duration(milliseconds: 400));
            await tester.tap(find.text('휴지통으로 이동').last);
            await until(() => bubble.evaluate().isEmpty);
            expect(GenerationTasks.instance.current(key)!.canStop, isTrue);
          }
          nav.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));
          await tester.pump();
          expect(source.mounted, isFalse);
          if (reopenEarly) {
            await openChat();
            final pending = tester.widget<ChatRoomInputBar>(input);
            expect(pending.sendingPhase, SendingPhase.waiting);
            expect(pending.controller.text, isEmpty);
            pending.onSend();
          }
          if (trashRoom) {
            await tester.runAsync(
              () => TrashStore.move(TrashKind.room, [fix.room]),
            );
          }
          final checkList = !reopenEarly && !retry && !trashRoom;
          if (checkList) {
            nav.push(
              MaterialPageRoute<void>(builder: (_) => const ChatScreen()),
            );
            await until(
              () => find.byType(ChatRoomListEntry).evaluate().isNotEmpty,
            );
            await tester.pumpAndSettle();
            expect(find.textContaining('mockchatreply'), findsNothing);
          }
          gate.complete();
          await until(() => GenerationTasks.instance.current(key) == null);
          if (trashRoom) {
            await tester.runAsync(() async {
              expect(await helper.readChatRoom(fix.room), isNull);
              expect(
                await helper.readChatMessagesByChatRoom(fix.room),
                isEmpty,
              );
              final db = await helper.database;
              expect(await roomRows(db, 'chat_logs', fix.room), isEmpty);
              await TrashStore.restore((await TrashStore.list()).single.id);
            });
          }
          if (checkList) {
            await until(
              () => tester
                  .widgetList<ChatRoomListEntry>(find.byType(ChatRoomListEntry))
                  .any(
                    (entry) =>
                        entry.data.lastMessage?.content == 'mockchatreply',
                  ),
            );
          }
          if (!reopenEarly) await openChat();
          if (retry) {
            expect(GenerationTasks.instance.failed(key), isNotNull);
            await until(
              () => find.byType(SnackBarAction).evaluate().isNotEmpty,
            );
            await tester.tap(find.byType(SnackBarAction));
            await until(
              () => calls == 2 && GenerationTasks.instance.current(key) == null,
            );
          }
          await tester.pumpAndSettle();
        },
        () => MockClient((req) async {
          calls++;
          await gate.future;
          if (retry && calls == 1) return http.Response('invalid', 400);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': 'mockchatreply'},
                },
              ],
            }),
            200,
          );
        }),
      );
      expect(calls, retry ? 2 : 1);
      expect(GenerationTasks.instance.failed(key), isNull);
      final saved = await tester.runAsync(
        () => helper.readChatMessagesByChatRoom(fix.room),
      );
      expect(saved!.where((m) => m.content == 'mockchatreply'), hasLength(1));
      expect(
        'test user input'.allMatches(saved.map((m) => m.content).join()).length,
        deleteSent ? 0 : 1,
      );
      final metadata = await tester.runAsync(
        () => helper.readChatMessageMetadataByMessage(saved.last.id!),
      );
      expect(metadata, isNotNull);
      expect(tester.widget<ChatRoomInputBar>(input).controller.text, isEmpty);
      expect(
        await tester.runAsync(() => helper.readChatDraft(fix.room)),
        isEmpty,
      );
      expect(
        find.textContaining('mockchatreply', findRichText: true),
        findsOneWidget,
      );
      expect(
        tester.widget<ChatRoomInputBar>(input).sendingPhase,
        SendingPhase.none,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('room drafts survive a quick pop, app pause and a restart', (
    tester,
  ) async {
    late ChatFixture a;
    late ChatFixture b;
    await tester.runAsync(() async {
      final db = await helper.database;
      a = await seedChat(db, '봄방');
      b = await seedChat(db, '여름방');
    });
    await tester.pumpWidget(const MyApp());
    await waitFor(tester, () => find.text('봄방').evaluate().isNotEmpty);
    final nav = Navigator.of(tester.element(find.byType(CharacterScreen)));
    final input = find.byType(ChatRoomInputBar);
    Future<TextEditingController> visit(int id) async {
      nav.push(
        MaterialPageRoute<void>(builder: (_) => ChatRoomScreen(chatRoomId: id)),
      );
      await waitFor(tester, () => input.evaluate().isNotEmpty);
      return tester.widget<ChatRoomInputBar>(input).controller;
    }

    Future<void> leave() async {
      nav.pop();
      await tester.pumpAndSettle();
    }

    const raw = '  🌸 메모\n다음 줄 ';
    (await visit(a.room)).text = raw;
    await leave();
    final other = await visit(b.room);
    expect(other.text, isEmpty);
    other.text = '변경';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(await tester.runAsync(() => helper.readChatDraft(b.room)), '변경');
    await leave();
    await tester.runAsync(helper.closeDatabase);
    final restored = await visit(a.room);
    expect(restored.text, raw);
    expect(restored.selection.baseOffset, raw.length);
    restored.clear();
    await leave();
    expect((await visit(a.room)).text, isEmpty);
    await leave();
    expect((await visit(b.room)).text, '변경');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'global results target exact messages, comments, news, diary and lore',
    (tester) async {
      late ChatFixture data;
      await tester.runAsync(() async {
        final db = await helper.database;
        data = await seedChat(db, '검색방');
        await db.update('chat_messages', {'content': '같은 대화'});
        await db.update('community_comments', {'content': '댓글 원문'});
        await db.update('news_articles', {'content': '기사 원문'});
        await db.update('diary_entries', {'content': '일기 원문'});
        await db.update('agent_entries', {'data': '{"overview":"설정 원문"}'});
      });
      await tester.pumpWidget(const MyApp());
      await waitFor(tester, () => find.text('검색방').evaluate().isNotEmpty);
      await tester.tap(find.byTooltip('통합 검색'));
      await tester.pumpAndSettle();
      final nav = Navigator.of(tester.element(find.byType(GlobalSearchScreen)));
      Future<void> visit(String term, String key, Finder target) async {
        await tester.enterText(find.byType(TextField), term);
        await tester.pump(const Duration(milliseconds: 350));
        final result = find.byKey(ValueKey('result-$key'));
        await waitFor(tester, () => result.evaluate().isNotEmpty);
        await tester.tap(result);
        await waitFor(
          tester,
          () =>
              find.byType(GlobalSearchScreen).evaluate().isEmpty &&
              target.evaluate().isNotEmpty,
        );
      }

      Future<void> back() async {
        nav.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await waitFor(
          tester,
          () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
        );
      }

      await visit(
        '같은 대화',
        'message-${data.messages[1]}',
        find.byType(ChatMessageBubble),
      );
      final selected = tester
          .widgetList<ChatMessageBubble>(find.byType(ChatMessageBubble))
          .where((b) => b.isCurrentSearchMatch);
      expect(selected.single.message.id, data.messages[1]);
      await back();
      await visit('댓글 원문', 'comment-1', find.byType(CommunityPostCard));
      expect(
        tester
            .widget<CommunityPostCard>(find.byType(CommunityPostCard))
            .focusedCommentId,
        1,
      );
      expect(find.text('댓글 원문'), findsOneWidget);
      await back();
      await visit('기사 원문', 'article-1', find.text('기사 원문'));
      await back();
      await visit('일기 원문', 'diary-1', find.byType(DiaryDetailScreen));
      expect(
        tester
            .widget<DiaryDetailScreen>(find.byType(DiaryDetailScreen))
            .entry
            .content,
        '일기 원문',
      );
      await back();
      await visit(
        '설정 원문',
        'entry-${data.agent}',
        find.text('agent', findRichText: true),
      );
      expect(find.text('설정 원문', findRichText: true), findsOneWidget);
      await back();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'a deleted message can be restored from settings, purge requires confirmation',
    (tester) async {
      late ChatFixture data;
      await tester.runAsync(() async {
        data = await seedChat(await helper.database, '복원방');
      });
      await tester.pumpWidget(const MyApp());
      await waitFor(tester, () => find.text('복원방').evaluate().isNotEmpty);
      final nav = Navigator.of(tester.element(find.byType(CharacterScreen)));
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ChatRoomScreen(chatRoomId: data.room),
        ),
      );
      final bubble = find.byWidgetPredicate(
        (w) => w is ChatMessageBubble && w.message.id == data.messages[1],
      );
      await waitFor(tester, () => bubble.evaluate().isNotEmpty);
      tester.widget<ChatMessageBubble>(bubble).onDelete();
      await tester.pumpAndSettle();
      await tester.tap(find.text('휴지통으로 이동').last);
      await waitFor(tester, () => bubble.evaluate().isEmpty);
      nav.pop();
      await tester.pumpAndSettle();
      nav.push(MaterialPageRoute<void>(builder: (_) => const TrashScreen()));
      await waitFor(tester, () => find.text('복원').evaluate().isNotEmpty);
      expect(find.text('복원방 1'), findsOneWidget);
      await tester.tap(find.text('영구 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(find.text('복원방 1'), findsOneWidget);
      await tester.tap(find.text('복원'));
      await waitFor(
        tester,
        () => find.text('휴지통이 비어 있어요.').evaluate().isNotEmpty,
      );
      expect(await tester.runAsync(TrashStore.list), isEmpty);
      expect(
        await tester.runAsync(() => helper.readChatMessage(data.messages[1])),
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  ChatRoomDrawer drawer(WidgetTester tester) =>
      tester.widget<ChatRoomDrawer>(find.byType(ChatRoomDrawer));
  testWidgets(
    'tree marks this room, collapses descendants and navigates to the child',
    (tester) async {
      late ChatFixture fixture;
      late int child;
      await tester.runAsync(() async {
        final db = await helper.database;
        await DefaultSeederService().seedDefaultChatPrompts();
        fixture = await seedChat(db, '분기 테스트');
        child = await ChatBranchService.instance.createBranch(
          source: (await helper.readChatRoom(fixture.room))!,
          messages: await helper.readChatMessagesByChatRoom(fixture.room),
          metadataMap: {},
          branchAtIndex: 1,
        );
      });
      await tester.pumpWidget(const MyApp());
      await waitFor(tester, () => find.text('분기 테스트').evaluate().isNotEmpty);
      final scaffold = await open(tester, fixture.room);
      scaffold.closeEndDrawer();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('채팅 분기 트리'));
      final branch = find.byKey(ValueKey('branch-$child'));
      await waitFor(tester, () => branch.evaluate().isNotEmpty);
      expect(find.text('현재 방'), findsOneWidget);
      expect(find.textContaining('분기 지점 #2'), findsOneWidget);
      await tester.tap(find.byTooltip('하위 분기 접기'));
      await tester.pumpAndSettle();
      expect(branch, findsNothing);
      await tester.tap(find.byTooltip('하위 분기 펼치기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('분기 테스트(1)'));
      final loadedChild = find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is ChatRoomScreen && w.chatRoomId == child,
        ),
        matching: find.byIcon(Icons.search),
      );
      await waitFor(tester, () => loadedChild.evaluate().isNotEmpty);
      final room = tester.widget<ChatRoomScreen>(find.byType(ChatRoomScreen));
      expect(room.chatRoomId, child);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('drawer changes stay with this room across close and reopen', (
    tester,
  ) async {
    late int first, second, prompt, preset;
    await tester.runAsync(() async {
      final db = await helper.database;
      await DefaultSeederService().seedDefaultChatPrompts();
      prompt = (await helper.readSelectedChatPrompt())!.id!;
      preset = (await helper.readPromptConditionPresets(prompt)).last.id!;
      first = (await seedChat(db, '방 하나')).room;
      second = (await seedChat(db, '방 둘')).room;
    });
    await tester.pumpWidget(const MyApp());
    await waitFor(tester, () => find.text('방 하나').evaluate().isNotEmpty);
    final context = tester.element(find.byType(CharacterScreen));
    final models = context.read<ChatModelSettingsProvider>();
    await tester.pumpAndSettle();
    await models.initialized;
    final globalId = models.selectedModel.id;
    expect(globalId, ChatModel.geminiPro25.name);
    final selected = UnifiedModel.fromChatModel(ChatModel.vertexGeminiArgon4);

    final scaffold = await open(tester, first);
    final memo = find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == 'memo',
    );
    await tester.ensureVisible(memo);
    await tester.enterText(memo, '새 메모');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    drawer(tester).onModelPresetChanged(ModelPreset.custom.name);
    await waitFor(
      tester,
      () => drawer(tester).chatRoom.modelPreset == 'custom',
    );
    drawer(tester).onModelChanged(selected);
    drawer(tester).onPromptChanged(prompt);
    await waitFor(
      tester,
      () =>
          drawer(tester).chatRoom.selectedChatPromptId == prompt &&
          drawer(tester).chatRoom.selectedModelId == selected.id,
    );
    await waitFor(tester, () => find.text('프롬프트 프리셋').evaluate().isNotEmpty);
    drawer(tester).onPresetChanged(preset);
    drawer(tester).onPersonaChanged(null);
    drawer(tester).onShowImagesChanged(true);
    drawer(tester).onAutoPinByMessageCountChanged(null);
    await waitFor(
      tester,
      () => drawer(tester).chatRoom.selectedConditionPresetId == preset,
    );
    scaffold.closeEndDrawer();
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final saved = (await helper.readChatRoom(first))!;
      expect(saved.memo, '새 메모');
      expect(saved.selectedModelId, selected.id);
      expect(saved.selectedChatPromptId, prompt);
      expect(saved.selectedConditionPresetId, preset);
      expect(saved.selectedPersonaId, isNull);
      expect(saved.autoPinByMessageCount, isNull);
      expect(saved.showImages, isTrue);
      expect(saved.totalTokenCount, 33);
      expect(
        (await helper.readChatRoom(second))!.selectedModelId,
        'test-model',
      );
    });
    expect(models.selectedModel.id, globalId);
    Navigator.of(tester.element(find.byType(ChatRoomScreen))).pop();
    await tester.pumpAndSettle();
    await open(tester, first);
    expect(drawer(tester).chatRoom.memo, '새 메모');
    expect(drawer(tester).chatRoom.selectedModelId, selected.id);
    expect(drawer(tester).chatRoom.selectedConditionPresetId, preset);
    drawer(tester).onPromptChanged(null);
    await waitFor(
      tester,
      () => drawer(tester).chatRoom.selectedChatPromptId == null,
    );
    expect(drawer(tester).chatRoom.selectedConditionPresetId, isNull);
    expect(models.selectedModel.id, globalId);
    await tester.runAsync(() async {
      final cleared = (await helper.readChatRoom(first))!;
      expect(cleared.selectedChatPromptId, isNull);
      expect(cleared.selectedConditionPresetId, isNull);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'creating a persona commits only edited fields before switching',
    (tester) async {
      late ChatFixture fixture;
      late int oldPersona;
      await tester.runAsync(() async {
        final db = await helper.database;
        fixture = await seedChat(db, '방 하나');
        oldPersona =
            (await helper.readChatRoom(fixture.room))!.selectedPersonaId!;
      });
      await tester.pumpWidget(const MyApp());
      await waitFor(tester, () => find.text('방 하나').evaluate().isNotEmpty);
      final scaffold = await open(tester, fixture.room);
      final inputs = find.descendant(
        of: find.byType(ChatRoomDrawer),
        matching: find.byType(TextField),
      );
      Future<void> tab(String name) async {
        final label = find.widgetWithText(FilterChip, name);
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        await tester.tap(label);
        await tester.pumpAndSettle();
      }

      await tab('페르소나');
      await waitFor(tester, () => inputs.evaluate().length == 2);
      await tester.runAsync(() async {
        // A separate edit has landed since the drawer opened.
        final db = await helper.database;
        await db.update(
          'personas',
          {'order': 7, 'name': '새 이름'},
          where: 'id=?',
          whereArgs: [oldPersona],
        );
        await db.update(
          'characters',
          {'name': '다른 이름'},
          where: 'id=?',
          whereArgs: [fixture.character],
        );
      });
      expect(inputs, findsNWidgets(2));
      await tester.ensureVisible(inputs.last);
      await tester.enterText(inputs.last, '원래 인물의 내용');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final selector = find.byWidgetPredicate(
        (w) => w is CommonDropdownButton<int?> && w.items.contains(-1),
      );
      await tester.ensureVisible(selector);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 새 페르소나 생성').last);
      await waitFor(
        tester,
        () =>
            drawer(tester).selectedPersonaId != oldPersona &&
            drawer(tester).personas.length == 2,
      );
      await tab('캐릭터 정보');
      await tester.enterText(inputs, '대화에서 바꾼 설명');
      FocusManager.instance.primaryFocus?.unfocus();
      scaffold.closeEndDrawer();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final old = (await helper.readPersona(oldPersona))!;
        final changed = (await helper.readCharacter(fixture.character))!;
        expect(old.content, '원래 인물의 내용');
        expect(old.order, 7);
        expect(old.name, '새 이름');
        expect(changed.name, '다른 이름');
        expect(changed.description, '대화에서 바꾼 설명');
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
