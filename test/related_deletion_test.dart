import 'package:flan/database/database_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  late Database db;
  late ChatFixture first;
  late ChatFixture other;

  setUp(() async {
    db = await helper.database;
    first = await seedChat(db, '봄');
    other = await seedChat(db, '여름');
    await db.insert('auto_summary_settings', {
      'chat_room_id': 0,
      'summary_prompt': 'global',
      'created_at': '2025-01-01',
      'updated_at': '2025-01-01',
    });
  });

  Future<void> verifyRemoved() async {
    expect(await helper.readChatRoom(first.room), isNull);
    expect(await helper.readChatRoom(other.room), isNotNull);
    for (final table in roomChildren) {
      expect(await roomRows(db, table, first.room), isEmpty, reason: table);
      expect(await roomRows(db, table, other.room), isNotEmpty, reason: table);
    }
    expect(
      (await db.query('community_comments')).single['post_id'],
      other.post,
    );
    expect(
      (await roomRows(db, 'auto_summary_settings', 0)).single['summary_prompt'],
      'global',
    );
  }

  test(
    'deleting one character removes child records and its draft only',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('autosave_character_${first.character}', 'first');
      await prefs.setString('autosave_character_${other.character}', 'other');
      await helper.deleteCharacter(first.character);
      await verifyRemoved();
      for (final table in ['personas', 'start_scenarios']) {
        expect((await db.query(table)).single['character_id'], other.character);
      }
      expect(prefs.getString('autosave_character_${first.character}'), isNull);
      expect(prefs.getString('autosave_character_${other.character}'), 'other');
    },
  );

  test(
    'deleting a room leaves its character and global settings alone',
    () async {
      expect(await helper.deleteChatRoom(0), 0);
      expect(await helper.deleteChatRoom(first.room), 1);
      await verifyRemoved();
      expect(await helper.readCharacter(first.character), isNotNull);
    },
  );

  test('an error in a late deletion rolls the whole character back', () async {
    await db.execute(
      "CREATE TRIGGER reject_delete BEFORE DELETE ON characters BEGIN SELECT RAISE(ABORT, 'test'); END",
    );
    await expectLater(
      helper.deleteCharacter(first.character),
      throwsA(isA<DatabaseException>()),
    );
    expect(await helper.readChatRoom(first.room), isNotNull);
    expect(await db.query('community_comments'), hasLength(2));
    for (final table in roomChildren) {
      expect(await roomRows(db, table, first.room), isNotEmpty, reason: table);
    }
  });

  test(
    'message deletion clears just its pin endpoints and refreshes the sum',
    () async {
      expect(await helper.deleteChatMessage(first.messages[1]), 1);
      expect(
        await roomRows(db, 'chat_message_metadata', first.room),
        hasLength(2),
      );
      final summary = (await roomRows(db, 'chat_summaries', first.room)).single;
      expect(summary['start_pin_message_id'], 0);
      expect(summary['end_pin_message_id'], first.messages.first);
      expect((await helper.readChatRoom(first.room))!.totalTokenCount, 22);
      expect((await helper.readChatRoom(other.room))!.totalTokenCount, 33);
      expect(await roomRows(db, 'chat_summaries', other.room), hasLength(3));
    },
  );

  test('removing individual related objects clears dangling links', () async {
    final room = (await helper.readChatRoom(first.room))!;
    await helper.deletePersona(room.selectedPersonaId!);
    await helper.deleteStartScenario(room.selectedStartScenarioId!);
    await helper.deleteAgentEntry(first.agent);
    final updated = (await helper.readChatRoom(first.room))!;
    expect(updated.selectedPersonaId, isNull);
    expect(updated.selectedStartScenarioId, isNull);
    expect(
      (await roomRows(
        db,
        'news_articles',
        first.room,
      )).single['agent_entry_id'],
      isNull,
    );
    await helper.deleteCommunityPost(first.post);
    expect(
      (await db.query('community_comments')).single['post_id'],
      other.post,
    );
    await helper.deleteCommunityPosts(other.room);
    expect(await db.query('community_comments'), isEmpty);
  });
}
