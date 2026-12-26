import 'dart:io';

import 'package:flan/database/database_helper.dart';
import 'package:flan/services/character_bundle.dart';
import 'package:flan/utils/character_exporter.dart';
import 'package:flan/utils/character_importer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'character_file_test.dart' show fileFixture;
import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late String root;

  setUp(() async {
    root = await getDatabasesPath();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => root);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  });

  test(
    'duplicating the stored character keeps one copy of each relationship',
    () async {
      final id = await fileFixture().insert();
      final original = await CharacterBundle.load(id);
      final copyId = await original.insert(copyName: '복사본');
      final copy = await CharacterBundle.load(copyId);
      expect(copyId, isNot(id));
      expect(copy.character.name, '복사본');
      expect(copy.character.communityName, '도시');
      expect(copy.character.worldStartDate, DateTime(2020));
      expect(copy.images, hasLength(5));
      expect(
        copy.images.map((image) => image.characterId),
        everyElement(copyId),
      );
      expect(copy.character.selectedCoverImageId, copy.images[1].id);
      expect(copy.allCharacterBooks, hasLength(2));
      expect(copy.standaloneCharacterBooks, hasLength(1));
      final book = copy.characterBookFolders.single.characterBooks.single;
      expect(book.images.single.characterBookId, book.id);
      expect(
        book.id,
        isNot(original.characterBookFolders.single.characterBooks.single.id),
      );
    },
  );

  test(
    'desktop stream and native import preserve file bytes in app storage',
    () async {
      final scratch = await Directory(root).createTemp('export-');
      final card = await CharacterExporter.writeFlanFile(
        fileFixture(),
        scratch,
      );
      expect(p.isWithin(scratch.path, card.path), isTrue);
      final parsed = await CharacterImporter.read(
        'sample.flan',
        await card.readAsBytes(),
        'cover',
      );
      final id = await CharacterImporter.saveImport(parsed);
      final restored = await CharacterBundle.load(id);
      final images = [
        ...restored.images,
        for (final book in restored.allCharacterBooks) ...book.images,
      ];
      expect(images, hasLength(7));
      expect(images.map((im) => im.path).toSet(), hasLength(7));
      for (final image in images) {
        expect(p.isWithin(p.join(root, 'characters'), image.path!), isTrue);
        expect((await image.resolveImageData())!.first, image.order);
      }
      await DatabaseHelper.instance.deleteCharacter(id);
      for (final image in images) {
        expect(await File(image.path!).exists(), isFalse);
      }
    },
  );

  test(
    'failed insert cleans up native import files and rolls back the character',
    () async {
      final db = await DatabaseHelper.instance.database;
      await db.execute(
        "CREATE TRIGGER reject_image BEFORE INSERT ON cover_images BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(
        CharacterImporter.saveImport(fileFixture()),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.query('characters'), isEmpty);
      final images = Directory(p.join(root, 'characters'));
      expect(images.listSync(recursive: true).whereType<File>(), isEmpty);
    },
  );
}
