import 'dart:convert';
import 'package:flan/database/database_helper.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/utils/card_fields.dart';
import 'package:flan/utils/chat_room_importer.dart';
import 'package:flan/utils/external_chat.dart';
import 'package:flan/utils/persona_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final db = DatabaseHelper.instance;
  final st = [
    {
      'chat_metadata': {'x': 1},
      'character_name': 'Anne',
      'user_name': 'Max',
    },
    {'name': 'Anne', 'mes': 'hello', 'send_date': '2024-06-01 @13h 11m 20s'},
    {'name': 'System', 'is_system': true, 'mes': 'internal'},
    {'name': 'Max', 'is_user': true, 'mes': 'where?'},
    {
      'name': 'Liz',
      'mes': 'two',
      'swipes': ['one', 'two'],
      'swipe_id': 1,
      'extra': {'note': 'a'},
    },
  ].map(jsonEncode).join('\r\n');
  test(
    'ST header, time, system note, multiple speakers and selected swipe via SQLite',
    () async {
      final cid = await db.createCharacter(Character(name: 'Anne'));
      final parsed = ChatRoomImporter.read('chat.jsonl', st, cid);
      final rid = await parsed.save(db);
      final messages = await db.readChatMessagesByChatRoom(rid);
      expect(messages.map((e) => e.speakerName), [
        'Anne',
        'System',
        'Max',
        'Liz',
      ]);
      expect(messages.first.createdAt, DateTime(2024, 6, 1, 13, 11, 20));
      expect(messages[1].isSystem, true);
      expect(messages[1].hiddenFromPrompt, true);
      expect(messages[2].role, MessageRole.user);
      expect(messages.last.versionIndex, 1);
      expect(messages.last.withVersionSelected(0).content, 'one');
      final room = (await db.readChatRoom(rid))!;
      final exported = ExternalChat.write(room, messages, risu: false);
      final copy = ChatRoomImporter.read('again.json', exported, cid);
      expect(
        readSource(copy.room.sourceData)['header']['chat_metadata']['x'],
        1,
      );
      expect(readSource(copy.messages.last.sourceData)['extra']['note'], 'a');
      expect(copy.messages.last.versionIndex, 1);
      expect(copy.messages.last.content, 'two');
      expect(copy.messages.first.content, 'hello');
    },
  );
  test(
    'Risu v2 keeps speaker ID, chat folders and disabled metadata',
    () async {
      final raw = {
        'type': 'risuChat',
        'ver': 2,
        'data': {
          'name': 'A',
          'message': [
            {'role': 'user', 'data': 'hello', 'time': 1717344000000},
            {
              'role': 'char',
              'saying': 'actor-id',
              'name': 'B',
              'data': 'reply',
              'disabled': true,
            },
          ],
        },
        'folders': [
          {'name': 'chapter'},
        ],
      };
      final chat = ChatRoomImporter.read('log.json', jsonEncode(raw), 10);
      expect(chat.room.name, 'A');
      expect(chat.messages[1].hiddenFromPrompt, true);
      final out = jsonDecode(
        ExternalChat.write(chat.room, chat.messages, risu: true),
      );
      expect(out['data']['message'][0]['time'], 1717344000000);
      expect(out['data']['message'][1]['saying'], 'actor-id');
      expect(out['folders'], raw['folders']);
    },
  );
  test('invalid JSONL and failed inserts leave no partial rooms', () async {
    final cid = await db.createCharacter(Character(name: 'A'));
    expect(
      () => ChatRoomImporter.read('bad.jsonl', '$st\nbroken', cid),
      throwsFormatException,
    );
    final parsed = ChatRoomImporter.read('ok.jsonl', st, cid);
    final conn = await db.database;
    await conn.execute(
      "CREATE TRIGGER fail_save BEFORE INSERT ON chat_messages WHEN NEW.content = 'two' BEGIN SELECT RAISE(ABORT, 'test'); END",
    );
    await expectLater(parsed.save(db), throwsA(anything));
    expect(await conn.query('chat_rooms'), isEmpty);
    expect(await conn.query('chat_messages'), isEmpty);
  });
  test(
    'persona backup joins by avatar identifier and preserves distinct namesakes',
    () {
      final list = PersonaFile.read({
        'personas': {'p2': 'Max', 'p1': 'Max'},
        'persona_descriptions': {
          'p1': {'description': 'One'},
          'p2': {'description': 'Two'},
        },
      }, start: 3);
      expect(list.map((e) => e.content), ['Two', 'One']);
      expect(list.map((e) => e.order), [3, 4]);
      expect(() => PersonaFile.read({}), throwsFormatException);
    },
  );
}
