import 'package:flan/database/database_helper.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;

  test(
    'the original room stays available for its only trashed message',
    () async {
      final db = await helper.database;
      final data = await seedChat(db, 'test');
      final room = await helper.createChatRoom(
        ChatRoom(characterId: data.character, name: 'empty'),
      );
      final message = await helper.createChatMessage(
        ChatMessage(chatRoomId: room, role: MessageRole.user, content: 'first'),
      );
      await TrashStore.move(TrashKind.message, [message]);
      await helper.discardEmptyRoom(room);
      expect(await helper.readChatRoom(room), isNotNull);
      await TrashStore.restore((await TrashStore.list()).single.id);
      expect((await helper.readChatMessage(message))!.content, 'first');
    },
  );

  test(
    'room settings and summaries preserve draft, send only consumes the matching text',
    () async {
      final db = await helper.database;
      final data = await seedChat(db, 'room');
      final room = (await helper.readChatRoom(data.room))!;
      await helper.saveChatDraft(data.room, 'newer');
      await helper.updateChatRoom(room.copyWith(name: 'renamed'));
      expect(
        (await helper.readChatRoomSummaries()).summaries.single.draft,
        'newer',
      );
      final input = ChatMessage(
        chatRoomId: data.room,
        role: MessageRole.user,
        content: 'before',
      );
      final id = await helper.saveOutgoingMessage(input, 'before', []);
      expect(await helper.readChatDraft(data.room), 'newer');
      await helper.saveOutgoingMessage(
        input.copyWith(id: id, content: 'newer'),
        'newer',
        [],
      );
      expect(await helper.readChatDraft(data.room), isEmpty);
      expect((await helper.readChatMessage(id))!.content, 'newer');
    },
  );

  test('new room cleanup keeps drafts before the very first message', () async {
    final db = await helper.database;
    final fix = await seedChat(db, 'room');
    final id = await helper.createChatRoom(
      ChatRoom(characterId: fix.character, name: 'new'),
    );
    await helper.saveChatDraft(id, 'first line');
    await helper.discardEmptyRoom(id);
    expect(await helper.readChatDraft(id), 'first line');
    await helper.saveChatDraft(id, '');
    await helper.discardEmptyRoom(id);
    expect(await helper.readChatRoom(id), isNull);
  });

  test('a failed send retains draft and does not consume a favorite', () async {
    final db = await helper.database;
    final data = await seedChat(db, 'room');
    await helper.saveChatDraft(data.room, 'pending');
    await db.execute(
      "CREATE TRIGGER reject_send BEFORE UPDATE OF favorite_used ON community_posts BEGIN SELECT RAISE(ABORT, 'test'); END",
    );
    final input = ChatMessage(
      chatRoomId: data.room,
      role: MessageRole.user,
      content: 'pending',
    );
    await expectLater(
      helper.saveOutgoingMessage(input, 'pending', [data.post]),
      throwsA(isA<DatabaseException>()),
    );
    expect(await helper.readChatDraft(data.room), 'pending');
    expect(await helper.readChatMessagesByChatRoom(data.room), hasLength(3));
    await helper.deleteChatRoom(data.room);
    await expectLater(
      helper.saveOutgoingMessage(input, 'pending', []),
      throwsStateError,
    );
    expect(await helper.readChatMessagesByChatRoom(data.room), isEmpty);
  });
}
