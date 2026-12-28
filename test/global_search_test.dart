import 'package:flan/database/database_helper.dart';
import 'package:flan/database/global_search.dart';
import 'package:flan/models/character/character_book_folder.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;

  test(
    'global search filters all eight record types and jumps by identity',
    () async {
      final db = await helper.database;
      final a = await seedChat(db, '공통');
      final b = await seedChat(db, '다른 방');
      await helper.createCharacterBook(
        CharacterBook(
          name: '도시',
          characterId: a.character,
          order: 0,
          content: '{"setting":"공통 기록"}',
          keys: ['기차역'],
        ),
      );
      await db.update(
        'agent_entries',
        {'data': '{"info":"공통 인물"}'},
        where: 'id=?',
        whereArgs: [a.agent],
      );
      await helper.saveChatDraft(b.room, '공통 초안');
      final results = (await GlobalSearch.find(' 공통 ')).hits;
      expect(results.map((h) => h.source).toSet(), SearchSource.values.toSet());
      expect(results.map((h) => h.character).toSet(), {a.character});
      for (final hit in results) {
        expect((await hit.original())?['id'], hit.id);
      }
      final sns = (await GlobalSearch.find('공통', area: SearchArea.sns)).hits;
      expect(sns, hasLength(2));
      final comment = sns.firstWhere((h) => h.source == SearchSource.comment);
      expect(comment.post, a.post);
      expect(
        (await GlobalSearch.find('기차역')).hits.single.source,
        SearchSource.book,
      );
      expect((await GlobalSearch.find('초안')).hits, isEmpty);
      expect((await GlobalSearch.find('  ')).hits, isEmpty);
      await helper.deleteCommunityPost(a.post);
      expect(await comment.original(), isNull);
      final lore = results.firstWhere((h) => h.source == SearchSource.book);
      expect(
        GlobalSearch.loreText((await lore.original())!),
        contains('공통 기록'),
      );
    },
  );

  test(
    'literal search, bounded excerpts, repeated timestamps and pagination',
    () async {
      final db = await helper.database;
      final a = await seedChat(db, 'A');
      for (int i = 0; i < 35; i++) {
        await helper.createChatMessage(
          ChatMessage(
            chatRoomId: a.room,
            role: MessageRole.user,
            content: "${'가' * 600} HeLLo %_' 딸기🍓 $i",
            createdAt: DateTime.utc(2025),
          ),
        );
      }
      final first = await GlobalSearch.find("hello %_'");
      expect(first.hasMore, isTrue);
      expect(first.hits, hasLength(GlobalSearch.pageSize));
      final last = await GlobalSearch.find(
        "hello %_'",
        offset: first.hits.length,
      );
      expect(last.hasMore, isFalse);
      expect(last.hits, hasLength(5));
      expect(
        [...first.hits, ...last.hits].map((h) => h.id).toSet(),
        hasLength(35),
      );
      expect(first.hits.first.excerpt, contains('딸기🍓 34'));
      expect(first.hits.first.excerpt.length, lessThan(150));
      expect((await GlobalSearch.find("' or '1'='1")).hits, isEmpty);
    },
  );
}
