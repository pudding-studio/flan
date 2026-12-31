import 'package:flan/database/database_helper.dart';
import 'package:flan/database/risu_state.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/services/chat_branch_service.dart';
import 'package:flan/utils/risu_script.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final db = DatabaseHelper.instance;
  final script = RisuScript({}, [
    {
      'type': 'triggerlua',
      'code': '''
      function onStart(id) setChatVar(id, 'page', 'start') end
      function open(id) setChatVar(id, 'page', 'open') end
      function onInput(id) setChatVar(id, 'turn', getChatLength(id)) end
      onOutput = async(function(id)
        setChatVar(id, 'page', getMessage(id))
      end)
      function close(id) setChatVar(id, 'page', 'closed') end
      function invalid(id) close(id) unsupported() end
    ''',
    },
  ]);

  Future<int> create() async {
    final character = await db.createCharacter(Character(name: 'Demo'));
    return db.createChatRoom(ChatRoom(name: 'Test', characterId: character));
  }

  Future<Map<String, String>> read(int room) async =>
      RisuState.read(await db.database, room, script);
  Future<Map<String, String>?> tap(int room, String action) async =>
      (await db.database).transaction(
        (tx) => RisuState.apply(tx, room, script, action),
      );

  test(
    'v71 migration keeps rooms and messages and supports snapshots',
    () async {
      final room = await create();
      await db.createChatMessage(
        ChatMessage(
          chatRoomId: room,
          role: MessageRole.assistant,
          content: 'old',
        ),
      );
      final raw = await db.database;
      for (final name in ['chat_messages', 'chat_rooms']) {
        await raw.execute('ALTER TABLE $name DROP COLUMN risu_vars');
      }
      await raw.setVersion(71);
      await db.closeDatabase();
      expect(await read(room), {'page': 'start'});
      await tap(room, 'open');
      await db.closeDatabase();
      expect(await read(room), {'page': 'open'});
      expect((await db.readChatMessagesByChatRoom(room)).single.content, 'old');
    },
  );

  test('a late reply restores its card state with the room', () async {
    final room = await create();
    final id = await db.saveOutgoingMessage(
      ChatMessage(chatRoomId: room, role: MessageRole.user, content: 'user'),
      '',
      [],
      cardScript: script,
    );
    await TrashStore.move(TrashKind.room, [room]);
    await db.saveGeneratedReply(
      ChatMessage(
        chatRoomId: room,
        role: MessageRole.assistant,
        content: 'late answer',
      ),
      userId: id,
      pinInterval: null,
      cardScript: script,
    );
    expect(await db.readChatRoom(room), isNull);
    await TrashStore.restore((await TrashStore.list()).single.id);
    expect(await read(room), {'page': 'late answer', 'turn': '1'});
  });

  test('fork and deletion restore the settings of the retained turn', () async {
    final room = await create();
    await tap(room, 'open');
    final user = ChatMessage(
      chatRoomId: room,
      role: MessageRole.user,
      content: 'user',
    );
    final id = await db.saveOutgoingMessage(user, '', [], cardScript: script);
    final reply = ChatMessage(
      chatRoomId: room,
      role: MessageRole.assistant,
      content: 'from answer',
    );
    final answer = await db.saveGeneratedReply(
      reply,
      userId: id,
      pinInterval: null,
      cardScript: script,
    );
    expect(await read(room), {'page': 'from answer', 'turn': '1'});
    expect(await tap(room, 'invalid'), isNull);
    expect((await read(room))['page'], 'from answer');
    final fork = await ChatBranchService.instance.createBranch(
      source: (await db.readChatRoom(room))!,
      messages: await db.readChatMessagesByChatRoom(room),
      metadataMap: {},
      branchAtIndex: 0,
    );
    expect(await read(fork), {'page': 'open', 'turn': '1'});
    await tap(fork, 'close');
    expect((await read(room))['page'], 'from answer');
    await db.deleteChatMessage(answer.id);
    expect((await read(room))['page'], 'open');
    await db.deleteChatMessage(id);
    expect(await read(room), {'page': 'open'});
    expect((await read(fork))['page'], 'closed');
  });
}
