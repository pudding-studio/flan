import 'package:flan/database/database_helper.dart';
import 'package:flan/models/chat/chat_message.dart';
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
