import 'dart:async';
import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/model_preset.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/screens/character/character_screen.dart';
import 'package:flan/screens/chat/chat_room_screen.dart';
import 'package:flan/screens/chat/chat_screen.dart';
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

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 200 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ready(), isTrue);
    await tester.pumpAndSettle();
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

  for (final scenario in [
    'reopen early',
    'reopen after save',
    'retry on return',
  ]) {
    final reopenEarly = scenario == 'reopen early';
    final retry = scenario == 'retry on return';
    testWidgets('chat persists after pop, $scenario', (tester) async {
      late ChatFixture fix;
      await tester.runAsync(() async {
        await DefaultSeederService().seedDefaultChatPrompts();
        final db = await helper.database;
        fix = await seedChat(db, 'ChatCheck');
        final prefs = await SharedPreferences.getInstance();
        final model = UnifiedModel.fromChatModel(ChatModel.gpt6Astra);
        await prefs.remove('chat_model_provider');
        await prefs.setString('chat_model', ChatModel.gpt6Astra.name);
        await prefs.setString('sub_model', ChatModel.gpt6Astra.name);
        await prefs.setString('api_key_${model.apiKeyType}', 'test-only');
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
          nav.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));
          await tester.pump();
          expect(source.mounted, isFalse);
          if (reopenEarly) {
            await openChat();
            final pending = tester.widget<ChatRoomInputBar>(input);
            expect(pending.sendingPhase, SendingPhase.waiting);
            pending.onSend();
          }
          final checkList = !reopenEarly && !retry;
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
        1,
      );
      final metadata = await tester.runAsync(
        () => helper.readChatMessageMetadataByMessage(saved.last.id!),
      );
      expect(metadata, isNotNull);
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
