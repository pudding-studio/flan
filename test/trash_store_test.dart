import 'dart:convert';
import 'dart:typed_data';
import 'package:flan/database/database_helper.dart';
import 'package:flan/database/global_search.dart';
import 'package:flan/database/trash_schema.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flan/services/chat_branch_service.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  late Database db;
  late ChatFixture a, b;
  setUp(() async {
    db = await helper.database;
    a = await seedChat(db, '봄');
    b = await seedChat(db, '여름');
    await helper.saveChatDraft(a.room, 'draft');
  });

  Future<int> trash(TrashKind kind, int id) async {
    await TrashStore.move(kind, [id]);
    return (await TrashStore.list())
        .firstWhere((item) => item.kind == kind && item.source == id)
        .id;
  }

  test(
    'character recovers its entire relational graph, image bytes, drafts and branches',
    () async {
      await db.insert('cover_images', {
        'character_id': a.character,
        'name': 'image',
        'order': 0,
        'image_data': Uint8List.fromList([5, 6]),
      });
      final fork = await ChatBranchService.instance.createBranch(
        source: (await helper.readChatRoom(a.room))!,
        messages: await helper.readChatMessagesByChatRoom(a.room),
        metadataMap: {},
        branchAtIndex: 1,
      );
      final snapshot = {
        for (final t in TrashSchema.tables) t: await db.query(t, orderBy: 'id'),
      };
      final id = await trash(TrashKind.character, a.character);
      expect((await GlobalSearch.find('봄')).hits, isEmpty);
      expect(await helper.readChatRoom(fork), isNull);
      expect(await helper.readChatRoom(b.room), isNotNull);
      expect(await helper.readCharacter(a.character), isNull);
      await TrashStore.restore(id);
      for (final t in TrashSchema.tables) {
        expect(await db.query(t, orderBy: 'id'), snapshot[t], reason: t);
        expect(await db.query('trash_$t'), isEmpty, reason: t);
      }
      expect(await TrashStore.list(), isEmpty);
      expect((await GlobalSearch.find('봄')).hits, isNotEmpty);
      expect(await helper.readChatDraft(a.room), 'draft');
    },
  );

  test(
    'restore parents first, then messages and the summaries of both pins',
    () async {
      final first = await trash(TrashKind.message, a.messages[1]);
      expect((await helper.readChatRoom(a.room))!.totalTokenCount, 22);
      final second = await trash(TrashKind.message, a.messages[2]);
      final room = await trash(TrashKind.room, a.room);
      final char = await trash(TrashKind.character, a.character);
      await expectLater(
        TrashStore.restore(first),
        throwsA(isA<TrashParentMissing>()),
      );
      await expectLater(
        TrashStore.restore(room),
        throwsA(isA<TrashParentMissing>()),
      );
      await TrashStore.restore(char);
      await TrashStore.restore(room);
      await TrashStore.restore(first);
      expect(await helper.getChatSummaries(a.room), hasLength(2));
      await TrashStore.restore(second);
      expect(await helper.getChatSummaries(a.room), hasLength(3));
      expect(
        (await helper.readChatMessagesByChatRoom(a.room)).map((m) => m.id),
        a.messages,
      );
      expect((await helper.readChatRoom(a.room))!.totalTokenCount, 33);
      expect(
        await helper.readChatMessageMetadataByChatRoom(a.room),
        hasLength(3),
      );
    },
  );

  test(
    'post/comment, diary and news restores do not touch a different room',
    () async {
      final comment = await trash(TrashKind.comment, 1);
      final post = await trash(TrashKind.post, a.post);
      await expectLater(
        TrashStore.restore(comment),
        throwsA(isA<TrashParentMissing>()),
      );
      await TrashStore.restore(post);
      expect(
        (await helper.readCommunityPosts(a.room)).single.comments,
        isEmpty,
      );
      await TrashStore.restore(comment);
      expect(
        (await helper.readCommunityPosts(
          a.room,
        )).single.comments.single.content,
        'content',
      );
      for (final kind in [TrashKind.article, TrashKind.diary]) {
        final id = await trash(kind, 1);
        expect(await roomRows(db, kind.table, a.room), isEmpty);
        expect(await roomRows(db, kind.table, b.room), hasLength(1));
        await TrashStore.restore(id);
        expect(await roomRows(db, kind.table, a.room), hasLength(1));
      }
      final root = await trash(TrashKind.post, a.post);
      await TrashStore.restore(root);
      expect(
        (await helper.readCommunityPosts(a.room)).single.comments.single.id,
        1,
      );
    },
  );

  test(
    'failed archive or restore rolls back every row including the trash item',
    () async {
      await db.execute(
        "CREATE TRIGGER reject_delete BEFORE DELETE ON characters WHEN OLD.id=${b.character} BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(
        TrashStore.move(TrashKind.character, [a.character, b.character]),
        throwsA(isA<DatabaseException>()),
      );
      expect(await TrashStore.list(), isEmpty);
      expect(await helper.readChatRoom(a.room), isNotNull);
      final id = await trash(TrashKind.character, a.character);
      await db.execute(
        "CREATE TRIGGER reject_comment BEFORE INSERT ON community_comments BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(
        TrashStore.restore(id),
        throwsA(isA<DatabaseException>()),
      );
      expect(await helper.readCharacter(a.character), isNull);
      expect((await TrashStore.list()).single.id, id);
      await db.execute('DROP TRIGGER reject_comment');
      await TrashStore.restore(id);
      expect(await helper.readCharacter(a.character), isNotNull);
    },
  );

  test(
    'expiry, single permanent removal, and emptying also remove nested children',
    () async {
      final old = await trash(TrashKind.post, a.post);
      await trash(TrashKind.message, a.messages[0]);
      final room = await trash(TrashKind.room, a.room);
      final other = await trash(TrashKind.room, b.room);
      await db.update(
        'trash_items',
        {
          'deleted_at':
              DateTime.now()
                  .subtract(const Duration(days: 31))
                  .millisecondsSinceEpoch,
        },
        where: 'id=?',
        whereArgs: [old],
      );
      expect(await TrashStore.list(), hasLength(3));
      expect(
        await db.query(
          'trash_community_posts',
          where: 'id=?',
          whereArgs: [a.post],
        ),
        isEmpty,
      );
      await TrashStore.remove(room);
      expect((await TrashStore.list()).single.id, other);
      await TrashStore.empty();
      for (final t in TrashSchema.names) {
        expect(await db.query(t), isEmpty, reason: t);
      }
      expect(await helper.readAllCharacters(), hasLength(2));
    },
  );

  test('web restore on a new device reserves IDs for archived data', () async {
    final id = await trash(TrashKind.character, b.character);
    final backup = WebBackupService();
    final bytes = await backup.exportToBytes();
    await TrashStore.empty();
    await db.delete('sqlite_sequence');
    await backup.restoreFromBytes(bytes);
    final fresh = await helper.createCharacter(Character(name: '새 캐릭터'));
    expect(fresh, greaterThan(b.character));
    await TrashStore.restore(id);
    expect((await helper.readCharacter(fresh))!.name, '새 캐릭터');
    expect(await helper.readChatRoom(b.room), isNotNull);
  });

  test(
    'legacy web snapshots clear existing trash and load without new fields',
    () async {
      final backup = WebBackupService();
      final old = jsonDecode(utf8.decode(await backup.exportToBytes())) as Map;
      old['schema_version'] = 69;
      final tables = old['tables'] as Map;
      for (final t in TrashSchema.names) {
        tables.remove(t);
      }
      for (final row in tables['chat_rooms']) {
        row.remove('chat_draft');
      }
      await trash(TrashKind.room, a.room);
      await backup.restoreFromBytes(utf8.encode(jsonEncode(old)));
      expect(await TrashStore.list(), isEmpty);
      expect(await helper.readChatDraft(a.room), isEmpty);
      expect(await helper.readChatRoom(a.room), isNotNull);
    },
  );

  test(
    'v69 upgrade recreates the archive and adds nullable draft and time fields',
    () async {
      for (final t in TrashSchema.names) {
        await db.execute('DROP TABLE "$t"');
      }
      await db.execute('ALTER TABLE chat_rooms DROP COLUMN chat_draft');
      await db.execute('ALTER TABLE community_comments DROP COLUMN created_at');
      await db.execute(
        'ALTER TABLE community_posts DROP COLUMN favorite_used_at',
      );
      await db.execute('ALTER TABLE community_posts DROP COLUMN favorited_at');
      await db.setVersion(69);
      await helper.reopenDatabase();
      db = await helper.database;
      expect(await helper.readChatDraft(a.room), isEmpty);
      expect(
        (await helper.readCommunityPosts(
          a.room,
        )).single.comments.single.createdAt,
        isNull,
      );
      final root = await trash(TrashKind.room, a.room);
      await TrashStore.restore(root);
      expect(
        (await helper.readCommunityPosts(
          a.room,
        )).single.comments.single.content,
        'content',
      );
    },
  );

  test(
    'room restore drops deleted references without losing the surviving selection',
    () async {
      final original = (await helper.readChatRoom(a.room))!;
      final id = await trash(TrashKind.room, a.room);
      await helper.deletePersona(original.selectedPersonaId!);
      await TrashStore.restore(id);
      final room = (await helper.readChatRoom(a.room))!;
      expect(room.selectedPersonaId, isNull);
      expect(room.selectedStartScenarioId, original.selectedStartScenarioId);
      final article = await trash(TrashKind.article, 1);
      await helper.deleteAgentEntry(a.agent);
      await TrashStore.restore(article);
      expect(
        (await helper.readNewsArticles(a.room)).single.agentEntryId,
        isNull,
      );
    },
  );

  test('an active request keeps the room intact', () async {
    await GenerationTasks.instance.run(
      GenerationTask((a.room, GenerationArea.chat), 'ai'),
      (task) async {
        await expectLater(
          TrashStore.move(TrashKind.character, [a.character]),
          throwsA(isA<TrashBusy>()),
        );
        expect(await helper.readChatRoom(a.room), isNotNull);
        expect(await TrashStore.list(), isEmpty);
      },
    );
  });
}
