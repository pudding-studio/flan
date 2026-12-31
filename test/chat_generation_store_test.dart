import 'package:flan/database/database_helper.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;

  test('a failed metadata write rolls the reply back before retry', () async {
    final db = await helper.database;
    final chat = await seedChat(db, 'room');
    final before = (await helper.readChatRoom(chat.room))!.totalTokenCount;
    final reply = ChatMessage(
      chatRoomId: chat.room,
      role: MessageRole.assistant,
      content: 'answer【📍|room】',
      tokenCount: 27,
    );
    await db.execute(
      "CREATE TRIGGER reject BEFORE INSERT ON chat_message_metadata BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    Future<({int id, bool pinned})> save() => helper.saveGeneratedReply(
      reply,
      userId: chat.messages.last,
      pinInterval: 2,
    );
    await expectLater(save(), throwsA(anything));
    expect(await helper.readChatMessagesByChatRoom(chat.room), hasLength(3));
    expect((await helper.readChatRoom(chat.room))!.totalTokenCount, before);
    await db.execute('DROP TRIGGER reject');
    final result = await save();
    expect(await helper.readChatMessagesByChatRoom(chat.room), hasLength(4));
    expect(
      (await helper.readChatRoom(chat.room))!.totalTokenCount,
      before + 27,
    );
    expect(await helper.readChatMessageMetadataByMessage(result.id), isNotNull);
  });

  test(
    'regeneration preserves the original version and rejects late replacement',
    () async {
      final chat = await seedChat(await helper.database, 'room');
      final original = (await helper.readChatMessage(chat.messages[1]))!;
      final replacement = original.withNewVersion(
        ChatMessageVersion(
          content: 'new version',
          tokenCount: 15,
          createdAt: DateTime.now(),
        ),
      );
      Future<({int id, bool pinned})> save() => helper.saveGeneratedReply(
        replacement,
        userId: chat.messages.first,
        pinInterval: 2,
        original: original,
      );
      final result = await save();
      expect(result.id, original.id);
      final updated = (await helper.readChatMessage(result.id))!;
      expect(updated.withVersionSelected(0).content, original.content);
      expect(updated.content, 'new version');
      await expectLater(save(), throwsStateError);
      expect(await helper.readChatMessagesByChatRoom(chat.room), hasLength(3));
      expect(
        (await helper.readChatMessageMetadataByChatRoom(
          chat.room,
        )).where((m) => m.chatMessageId == result.id),
        hasLength(1),
      );
    },
  );

  test(
    'a deleted regeneration target gets a fresh reply without its history',
    () async {
      final chat = await seedChat(await helper.database, 'room');
      final old = (await helper.readChatMessage(chat.messages[1]))!;
      final now = DateTime.now();
      final next = old.withNewVersion(
        ChatMessageVersion(
          content: 'regenerated',
          tokenCount: 25,
          createdAt: now,
        ),
      );
      final task = GenerationTask(
        (chat.room, GenerationArea.chat),
        'ai',
        targetId: old.id,
      );
      final tasks = GenerationTasks.instance;
      await tasks.run(task, (task) async {
        await TrashStore.move(TrashKind.message, [old.id!]);
        task.saving();
        final result = await helper.saveGeneratedReply(
          next,
          userId: chat.messages.first,
          pinInterval: null,
          original: old,
        );
        task.replyId = result.id;
      });
      expect(tasks.failed(task.key), isNull);
      expect(task.replyId, isNot(old.id));
      expect(tasks.firstUnreadReply(chat.room), task.replyId);
      final reply = (await helper.readChatMessage(task.replyId!))!;
      expect(reply.content, 'regenerated');
      expect(reply.versions, isEmpty);
      expect(reply.editedAt, isNull);
      expect(reply.createdAt, now);
      expect(await helper.readChatMessage(old.id!), isNull);
      expect(
        await helper.readChatMessageMetadataByMessage(reply.id!),
        isNotNull,
      );
      await TrashStore.restore((await TrashStore.list()).single.id);
      expect((await helper.readChatMessage(old.id!))!.content, old.content);
      final messages = await helper.readChatMessagesByChatRoom(chat.room);
      expect(messages.last.id, reply.id);
      expect(
        (await helper.readChatRoom(chat.room))!.totalTokenCount,
        messages.fold<int>(0, (total, m) => total + m.tokenCount),
      );
    },
  );

  test('deleting a room during generation prevents orphan replies', () async {
    final chat = await seedChat(await helper.database, 'room');
    await helper.deleteChatRoom(chat.room);
    await expectLater(
      helper.saveGeneratedReply(
        ChatMessage(
          chatRoomId: chat.room,
          role: MessageRole.assistant,
          content: 'late',
        ),
        userId: chat.messages.last,
        pinInterval: null,
      ),
      throwsStateError,
    );
    expect(await helper.readChatMessagesByChatRoom(chat.room), isEmpty);
  });
}
