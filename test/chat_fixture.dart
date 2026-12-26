import 'package:flan/database/database_helper.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/persona.dart';
import 'package:flan/models/character/start_scenario.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const roomChildren = [
  'chat_messages',
  'chat_message_metadata',
  'chat_summaries',
  'chat_logs',
  'auto_summary_settings',
  'diary_entries',
  'community_posts',
  'agent_entries',
  'news_articles',
];

typedef ChatFixture =
    ({int character, int room, List<int> messages, int post, int agent});

Future<List<Map<String, Object?>>> roomRows(Database db, String table, int id) {
  return db.query(
    table,
    where: 'chat_room_id = ?',
    whereArgs: [id],
    orderBy: 'id',
  );
}

Future<ChatFixture> seedChat(Database db, String name) async {
  final helper = DatabaseHelper.instance;
  final character = await helper.createCharacter(Character(name: name));
  final time = DateTime.utc(2025);
  final created = time.toIso8601String();
  final dates = {'created_at': created, 'updated_at': created};
  final persona = await helper.createPersona(
    Persona(characterId: character, name: 'P', order: 0),
  );
  final scenario = await helper.createStartScenario(
    StartScenario(characterId: character, name: 'S', order: 0),
  );
  final room = await helper.createChatRoom(
    ChatRoom(
      characterId: character,
      name: name,
      showImages: false,
      selectedPersonaId: persona,
      selectedStartScenarioId: scenario,
      selectedModelId: 'test-model',
      memo: 'memo',
      autoPinByMessageCount: 2,
    ),
  );
  final messages = <int>[];
  for (var i = 0; i < 3; i++) {
    final id = await helper.createChatMessage(
      ChatMessage(
        chatRoomId: room,
        role: i.isEven ? MessageRole.user : MessageRole.assistant,
        content: '$name $i',
        createdAt: time.add(Duration(seconds: i)),
        tokenCount: 10 + i,
        emotion: 'joy',
        usageMetadata: const UsageMetadata(totalTokenCount: 100),
      ),
    );
    messages.add(id);
    await db.insert('chat_message_metadata', {
      'chat_room_id': room,
      'chat_message_id': id,
      'is_pinned': 1,
      'agent_summarized': i == 0 ? 1 : 0,
      'created_at': created,
    });
    await db.insert('chat_summaries', {
      'chat_room_id': room,
      'start_pin_message_id': i == 0 ? 0 : messages[i - 1],
      'end_pin_message_id': id,
      'summary_content': 'summary $i',
      ...dates,
    });
  }
  await helper.updateChatRoomTotalTokenCount(room);
  await db.insert('chat_logs', {
    'chat_room_id': room,
    'character_id': character,
    'timestamp': created,
    'type': 'chat',
    'request': '{}',
    'response': '{}',
  });
  await db.insert('auto_summary_settings', {
    'chat_room_id': room,
    'summary_prompt': 'summary',
    ...dates,
  });
  final agent = await db.insert('agent_entries', {
    'chat_room_id': room,
    'entry_type': 'person',
    'name': 'agent',
    'data': '{}',
    ...dates,
  });
  final article = {'author': name, 'time': '13:00', 'content': 'content'};
  final postData = {
    ...article,
    'chat_room_id': room,
    'title': 'title',
    'created_at': created,
  };
  final post = await db.insert('community_posts', {
    ...postData,
    'is_favorited': 1,
    'favorite_used': 1,
  });
  await db.insert('community_comments', {...article, 'post_id': post});
  await db.insert('news_articles', {
    ...postData,
    'agent_entry_id': agent,
    'topic': 'topic',
    'tone': 'tone',
  });
  await db.insert('diary_entries', {
    ...postData..remove('time'),
    'date': '2025-01-01',
  });
  return (
    character: character,
    room: room,
    messages: messages,
    post: post,
    agent: agent,
  );
}
