import 'dart:io';

import 'package:flan/database/database_helper.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/services/backup/backup_preferences.dart';
import 'package:flan/services/backup/native_backup_service.dart';
import 'package:flan/utils/streaming_zip_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  late Directory root;
  late File zip;
  late File image;
  late SharedPreferences prefs;
  late Database db;
  late int id;
  late NativeBackupService service;

  setUp(() async {
    root = await Directory(await getDatabasesPath()).createTemp('자료-');
    service = NativeBackupService(root);
    zip = File(p.join(root.path, 'archive.zip'));
    image = File(p.join(root.path, 'characters', '지민', '미소.png'));
    await image.create(recursive: true);
    await image.writeAsBytes([1, 2, 3]);
    db = await helper.database;
    id = await helper.createCharacter(Character(name: '지민'));
    await helper.createCoverImage(
      CoverImage(characterId: id, name: '미소', order: 1, path: image.path),
    );
    prefs = await SharedPreferences.getInstance();
    await prefs.setString('chat_model', 'vertexGeminiArgon4');
  });

  Future<void> makeArchive() async {
    final scratch = await root.createTemp();
    await service.exportZip(scratch, zip.path);
    await db.update('characters', {'name': '변경'});
    await image.writeAsBytes([4, 5]);
    await prefs.setString('chat_model', 'gpt63Astra');
  }

  Future<void> checkUnchanged() async {
    expect((await helper.readCharacter(id))?.name, '변경');
    expect(await image.readAsBytes(), [4, 5]);
    expect(prefs.getString('chat_model'), 'gpt63Astra');
  }

  Future<bool> restore({bool accept = true}) => service.restore(
    source: zip.path,
    zipped: true,
    confirm: (_) async => accept,
  );

  test('native restore relocates files for trashed characters', () async {
    await TrashStore.move(TrashKind.character, [id]);
    final item = (await TrashStore.list()).single;
    await makeArchive();
    final destination = await root.createTemp('복원');
    service = NativeBackupService(destination);
    expect(await restore(), isTrue);
    expect(await helper.readCharacter(id), isNull);
    await TrashStore.restore(item.id);
    final path = (await db.query('cover_images')).single['path'] as String;
    expect(p.isWithin(destination.path, path), isTrue);
    expect(await File(path).readAsBytes(), [1, 2, 3]);
  });

  test(
    'restore into a new image directory preserves UTF-8 names, WAL and settings',
    () async {
      await db.rawQuery('PRAGMA journal_mode=WAL');
      await db.update('characters', {'name': '최신'});
      await makeArchive();
      final destination = await root.createTemp('복원');
      service = NativeBackupService(destination);
      expect(await restore(), isTrue);
      expect((await helper.readCharacter(id))?.name, '최신');
      final path = (await db.query('cover_images')).single['path'] as String;
      expect(p.isWithin(destination.path, path), isTrue);
      expect(await File(path).readAsBytes(), [1, 2, 3]);
      expect(prefs.getString('chat_model'), 'vertexGeminiArgon4');
      expect(await image.readAsBytes(), [4, 5]);
    },
  );

  test(
    'cancel and failed import keep the original database, preferences and images',
    () async {
      await makeArchive();
      expect(await restore(accept: false), isFalse);
      await checkUnchanged();
      await db.execute(
        "CREATE TRIGGER stop_restore BEFORE INSERT ON cover_images "
        "BEGIN SELECT RAISE(ABORT, 'test failure'); END",
      );
      await expectLater(restore(), throwsA(isA<DatabaseException>()));
      await checkUnchanged();
      await db.execute('DROP TRIGGER stop_restore');
      expect(await restore(), isTrue);
      expect(await image.readAsBytes(), [1, 2, 3]);
    },
  );

  test(
    'damaged database and incomplete archive fail before confirmation',
    () async {
      await makeArchive();
      for (final path in ['corrupt.db', 'empty.db', 'incomplete.db']) {
        final f = File(p.join(root.path, path));
        if (path == 'corrupt.db') {
          await f.writeAsString('not a backup');
        } else if (path == 'empty.db') {
          await f.create();
        } else {
          final wrong = await openDatabase(f.path, singleInstance: false);
          await wrong.execute('CREATE TABLE characters (id INTEGER)');
          await wrong.setVersion(DatabaseHelper.schemaVersion);
          await wrong.close();
        }
        var asked = false;
        await expectLater(
          service.restore(
            source: f.path,
            zipped: false,
            confirm: (_) async {
              asked = true;
              return true;
            },
          ),
          throwsA(anything),
        );
        expect(asked, isFalse);
        await checkUnchanged();
      }
      final writer = await StreamingZipWriter.open(zip.path);
      await writer.addFile('backup.db', await File(db.path).readAsBytes());
      await writer.close();
      await expectLater(restore(), throwsFormatException);
      await checkUnchanged();
    },
  );

  test('v52 repair and v54 migration can both add the date column', () async {
    final fresh = await db.rawQuery('PRAGMA table_info(chat_prompts)');
    await db.execute('ALTER TABLE characters DROP COLUMN world_start_date');
    await db.execute('DROP TABLE auxiliary_prompts');
    await db.setVersion(52);
    await helper.closeDatabase();

    final upgraded = await helper.database;
    expect(await upgraded.getVersion(), DatabaseHelper.schemaVersion);
    expect((await helper.readCharacter(id))?.name, '지민');
    final columns = await upgraded.rawQuery('PRAGMA table_info(characters)');
    expect(columns.where((c) => c['name'] == 'world_start_date'), hasLength(1));
    final after = await upgraded.rawQuery('PRAGMA table_info(chat_prompts)');
    expect(
      after.map((c) => c['name']),
      unorderedEquals(fresh.map((c) => c['name'])),
    );
  });

  test('raw DB restoration leaves image files intact', () async {
    final copy = await File(db.path).copy(p.join(root.path, 'manual.db'));
    await db.update('characters', {'name': 'changed'});
    await service.restore(
      source: copy.path,
      zipped: false,
      confirm: (_) async => true,
    );
    expect((await helper.readCharacter(id))?.name, '지민');
    expect(await image.readAsBytes(), [1, 2, 3]);
  });

  test('preference changes roll back on commit failure', () async {
    await expectLater(
      BackupPreferences.restore(
        {'chat_model': 'gpt63Astra', 'sub_model': 'test'},
        (apply) async {
          await apply();
          throw StateError('simulated commit failure');
        },
      ),
      throwsStateError,
    );
    expect(prefs.getString('chat_model'), 'vertexGeminiArgon4');
    expect(prefs.containsKey('sub_model'), isFalse);
  });
}
