import 'dart:convert';
import 'dart:typed_data';

import 'package:flan/database/database_helper.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/persona.dart';
import 'package:flan/models/character/start_scenario.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/models/prompt/prompt_condition_preset.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flan/services/chat_branch_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final db = DatabaseHelper.instance;
  late Database raw;
  late ChatFixture a, b;
  late int global, prompt, preset;
  setUp(() async {
    raw = await db.database;
    a = await seedChat(raw, 'Anna');
    b = await seedChat(raw, 'Beth');
    global = await db.createChatPrompt(ChatPrompt(name: 'Global'));
    await db.setSelectedChatPrompt(global);
    prompt = await db.createChatPrompt(ChatPrompt(name: 'Local'));
    preset = await db.createPromptConditionPreset(
      PromptConditionPreset(chatPromptId: prompt, name: 'Custom'),
    );
    await (await SharedPreferences.getInstance()).setInt(
      'default_auto_pin_by_message_count',
      14,
    );
  });

  Future<int> send(int id, {ChatRoom? sentWith}) async {
    return db.saveOutgoingMessage(
      ChatMessage(chatRoomId: id, role: MessageRole.user, content: 'hello'),
      'hello',
      [],
      sentWith: sentWith,
    );
  }

  test(
    'first chat keeps the global defaults and first available choices',
    () async {
      final id = await db.createCharacter(Character(name: 'New'));
      final persona = await db.createPersona(
        Persona(characterId: id, name: 'P', order: 0),
      );
      final scenario = await db.createStartScenario(
        StartScenario(characterId: id, name: 'S', order: 0),
      );
      final room = await db.prepareNewChat(id);
      expect(room.name, 'New_1');
      expect(room.selectedChatPromptId, global);
      expect(room.selectedConditionPresetId, isNull);
      expect(room.selectedPersonaId, persona);
      expect(room.selectedStartScenarioId, scenario);
      expect(room.autoPinByMessageCount, 14);
      expect(room.showImages, isTrue);
      expect(room.modelPreset, 'primary');
      expect(await db.readChatRoomsByCharacter(id), isEmpty);
    },
  );

  test(
    'capture the sent settings, without room state, and isolate characters',
    () async {
      final room = (await db.readChatRoom(a.room))!;
      final sentWith = room.copyWith(
        selectedChatPromptId: prompt,
        selectedConditionPresetId: preset,
        modelPreset: 'custom',
        selectedModelId: 'custom:17',
        summary: 'private summary',
        memo: 'private notes',
      );
      final user = await send(a.room, sentWith: sentWith);
      await db.saveChatDraft(a.room, 'new draft');
      await db.updateChatRoom(
        room.copyWith(
          selectedChatPromptId: global,
          name: 'Anna_1',
          showImages: true,
        ),
      );
      await send(b.room);
      await db.closeDatabase();
      final next = await db.prepareNewChat(a.character);
      expect(next.name, 'Anna_2');
      expect(next.selectedChatPromptId, prompt);
      expect(next.selectedConditionPresetId, preset);
      expect(next.selectedPersonaId, room.selectedPersonaId);
      expect(next.selectedStartScenarioId, room.selectedStartScenarioId);
      expect(next.modelPreset, 'custom');
      expect(next.selectedModelId, 'custom:17');
      expect(next.autoPinByMessageCount, 2);
      expect(next.showImages, isFalse);
      expect(next.memo, isEmpty);
      expect(next.summary, isEmpty);
      expect(next.totalTokenCount, 0);
      expect(next.branchParentId, isNull);
      final id = await db.createChatRoom(next);
      expect(await db.readChatDraft(id), isEmpty);
      expect(await db.readChatMessagesByChatRoom(id), isEmpty);
      expect(await db.readCommunityPosts(id), isEmpty);
      expect(await db.getChatSummaries(id), isEmpty);
      expect(
        (await db.prepareNewChat(b.character)).selectedChatPromptId,
        isNull,
      );
      expect((await db.readSelectedChatPrompt())!.id, global);
      expect((await db.readChatMessage(user))!.content, 'hello');
    },
  );

  test(
    'only the latest send counts, even with combined messages and out-of-order replies',
    () async {
      final old = (await db.readChatRoom(a.room))!;
      final latest = await db.createChatRoom(
        old.copyWith(
          name: 'another',
          selectedChatPromptId: prompt,
          selectedConditionPresetId: preset,
        ),
      );
      final user = await send(a.room);
      await send(latest);
      await db.saveGeneratedReply(
        ChatMessage(
          chatRoomId: a.room,
          role: MessageRole.assistant,
          content: 'late',
        ),
        userId: user,
        pinInterval: null,
      );
      expect(
        (await db.prepareNewChat(a.character)).selectedChatPromptId,
        prompt,
      );
      await db.saveOutgoingMessage(
        ChatMessage(
          id: user,
          chatRoomId: a.room,
          role: MessageRole.user,
          content: 'appended',
        ),
        'appended',
        [],
        sentWith: old.copyWith(
          autoPinByMessageCount: null,
          selectedPersonaId: null,
          modelPreset: 'secondary',
        ),
      );
      await TrashStore.move(TrashKind.message, [user]);
      final next = await db.prepareNewChat(a.character);
      expect(next.selectedChatPromptId, isNull);
      expect(next.selectedConditionPresetId, isNull);
      expect(next.selectedPersonaId, isNull);
      expect(next.autoPinByMessageCount, isNull);
      expect(next.modelPreset, 'secondary');
    },
  );

  test('missing and mismatched references fall back independently', () async {
    final original = (await db.readChatRoom(a.room))!;
    final other = (await db.readChatRoom(b.room))!;
    final stale = original.copyWith(
      selectedChatPromptId: global,
      selectedConditionPresetId: preset,
      selectedPersonaId: other.selectedPersonaId,
      selectedStartScenarioId: other.selectedStartScenarioId,
    );
    await send(a.room, sentWith: stale);
    final next = await db.prepareNewChat(a.character);
    expect(next.selectedChatPromptId, global);
    expect(next.selectedConditionPresetId, isNull);
    expect(next.selectedPersonaId, original.selectedPersonaId);
    expect(next.selectedStartScenarioId, original.selectedStartScenarioId);
    await send(
      a.room,
      sentWith: original.copyWith(
        selectedChatPromptId: prompt,
        selectedConditionPresetId: preset,
      ),
    );
    await db.deleteChatPrompt(prompt);
    await db.deletePersona(original.selectedPersonaId!);
    await db.deleteStartScenario(original.selectedStartScenarioId!);
    final cleaned = await db.prepareNewChat(a.character);
    expect(cleaned.selectedChatPromptId, global);
    expect(cleaned.selectedConditionPresetId, isNull);
    expect(cleaned.selectedPersonaId, isNull);
    expect(cleaned.selectedStartScenarioId, isNull);
    expect(cleaned.showImages, isFalse);
  });

  test(
    'an aborted save and an empty room never replace the last settings',
    () async {
      final original = (await db.readChatRoom(a.room))!;
      await send(
        a.room,
        sentWith: original.copyWith(selectedChatPromptId: prompt),
      );
      await raw.execute(
        "CREATE TRIGGER reject BEFORE UPDATE OF favorite_used ON community_posts BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(
        db.saveOutgoingMessage(
          ChatMessage(
            chatRoomId: a.room,
            role: MessageRole.user,
            content: 'failed',
          ),
          'failed',
          [a.post],
        ),
        throwsA(isA<DatabaseException>()),
      );
      final next = await db.prepareNewChat(a.character);
      expect(next.selectedChatPromptId, prompt);
      final empty = await db.createChatRoom(
        next.copyWith(selectedChatPromptId: global),
      );
      await db.discardEmptyRoom(empty);
      expect(
        (await db.prepareNewChat(a.character)).selectedChatPromptId,
        prompt,
      );
      expect(
        (await db.readChatMessagesByChatRoom(a.room)).last.content,
        'hello',
      );
    },
  );

  test(
    'schema 74 chooses the latest user turn, not a reply, rename or copied branch',
    () async {
      final original = (await db.readChatRoom(a.room))!;
      await db.updateChatRoom(
        original.copyWith(
          selectedChatPromptId: prompt,
          selectedConditionPresetId: preset,
        ),
      );
      final fork = await ChatBranchService.instance.createBranch(
        source: original,
        messages: await db.readChatMessagesByChatRoom(a.room),
        metadataMap: {},
        branchAtIndex: 2,
      );
      await db.updateChatRoom(
        (await db.readChatRoom(fork))!.copyWith(selectedChatPromptId: global),
      );
      final other = await db.createChatRoom(
        ChatRoom(
          characterId: a.character,
          name: 'newly renamed',
          selectedChatPromptId: global,
        ),
      );
      for (final role in MessageRole.values) {
        await db.createChatMessage(
          ChatMessage(
            chatRoomId: other,
            role: role,
            content: 'before or after',
            createdAt: DateTime.utc(role == MessageRole.user ? 2024 : 2026),
          ),
        );
      }
      await TrashStore.move(TrashKind.character, [b.character]);
      for (final table in ['characters', 'trash_characters']) {
        await raw.execute('ALTER TABLE $table DROP COLUMN last_chat_settings');
      }
      await raw.setVersion(74);
      await db.closeDatabase();
      final next = await db.prepareNewChat(a.character);
      expect(next.selectedChatPromptId, prompt);
      expect(next.selectedConditionPresetId, preset);
      expect(next.autoPinByMessageCount, 2);
      await db.updateChatRoom(original);
      expect(
        (await db.prepareNewChat(a.character)).selectedChatPromptId,
        prompt,
      );
      await TrashStore.restore((await TrashStore.list()).single.id);
      expect((await db.prepareNewChat(b.character)).showImages, isFalse);
    },
  );

  test(
    'old web backups initialize defaults and current backups keep the sent snapshot',
    () async {
      final backup = WebBackupService();
      final data = jsonDecode(utf8.decode(await backup.exportToBytes()));
      data['schema_version'] = 74;
      for (final row in data['tables']['characters']) {
        row.remove('last_chat_settings');
      }
      await backup.restoreFromBytes(
        Uint8List.fromList(utf8.encode(jsonEncode(data))),
      );
      expect((await db.prepareNewChat(a.character)).autoPinByMessageCount, 2);
      final original = (await db.readChatRoom(a.room))!;
      await send(
        a.room,
        sentWith: original.copyWith(selectedChatPromptId: prompt),
      );
      final current = await backup.exportToBytes();
      await send(a.room);
      await backup.restoreFromBytes(current);
      expect(
        (await db.prepareNewChat(a.character)).selectedChatPromptId,
        prompt,
      );
    },
  );
}
