import 'dart:io';

import 'package:flan/database/database_helper.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/character_book_folder.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/screens/character/tabs/cover_image_tab.dart';
import 'package:flan/services/character_save_service.dart';
import 'package:flan/utils/character_image_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

Future<int> save(
  Character character, {
  List<CoverImage> covers = const [],
  List<CharacterBookFolder> folders = const [],
  List<CharacterBook> books = const [],
}) => CharacterSaveService.save(
  character: character,
  covers: covers,
  folders: folders,
  standaloneBooks: books,
  personas: [],
  scenarios: [],
  additional: [],
  backgrounds: [],
  emotions: [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('removing a saved cover in the editor only changes the draft', (
    tester,
  ) async {
    final file = File(
      p.join(
        Directory.systemTemp.createTempSync('flan-cover-').path,
        'cover.png',
      ),
    )..writeAsBytesSync([1]);
    addTearDown(() => file.parent.deleteSync(recursive: true));
    final covers = [
      CoverImage(id: 3, characterId: 7, name: '표지', order: 0, path: file.path),
    ];
    int? selected = 3;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
        home: Scaffold(
          body: CoverImageTab(
            coverImages: covers,
            selectedCoverImageId: selected,
            characterName: '봄',
            onSelectedCoverImageChanged: (id) => selected = id,
            onUpdate: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제').last);
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(covers, isEmpty);
    expect(file.existsSync(), isTrue);
  });

  group('character commits', () {
    useTestDatabase();
    final helper = DatabaseHelper.instance;
    late File file;
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    setUp(() async {
      final base = await getDatabasesPath();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (_) async => base);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null),
      );
      file = await File(
        p.join(base, 'characters', '봄', 'cover.jpg'),
      ).create(recursive: true);
      await file.writeAsBytes([1, 2, 3]);
    });
    CoverImage image(int id) => CoverImage(
      id: id,
      characterId: 0,
      name: '표지 $id',
      order: -id,
      path: file.path,
    );

    test(
      'temporary cover IDs resolve to permanent IDs and edits preserve metadata',
      () async {
        final date = DateTime.utc(2020);
        final covers = [image(-1), image(-3)];
        expect(CoverImage.nextTemporaryId(covers), -4);
        final id = await save(
          Character(
            name: '봄',
            createdAt: date,
            sortOrder: 12,
            selectedCoverImageId: -3,
          ),
          covers: covers,
        );
        final saved = (await helper.readCharacter(id))!;
        final images = await helper.readCoverImages(id);
        expect(saved.selectedCoverImageId, images.last.id);
        expect(saved.selectedCoverImageId, isPositive);
        await save(
          Character(id: id, name: '여름', selectedCoverImageId: images.first.id),
          covers: images,
        );
        final updated = (await helper.readCharacter(id))!;
        expect(updated.name, '여름');
        expect(updated.selectedCoverImageId, images.first.id);
        expect(updated.createdAt, date);
        expect(updated.sortOrder, 12);
      },
    );

    test(
      'moving a book out of a deleted folder and into another keeps its ID and images',
      () async {
        final folder = CharacterBookFolder(
          characterId: 0,
          name: 'first',
          order: 0,
          characterBooks: [
            CharacterBook(
              characterId: 0,
              name: 'book',
              order: 0,
              content: '본문',
              images: [image(-1)],
            ),
          ],
        );
        final id = await save(Character(name: '봄'), folders: [folder]);
        final saved = (await helper.readCharacter(id))!;
        final book = (await helper.readCharacterBooks(id)).single;
        book.images.addAll(await helper.readCharacterBookImages(book.id!));
        final imageId = book.images.single.id;
        await save(saved, books: [book]);
        expect(await helper.readCharacterBookFolders(id), isEmpty);
        final loose = (await helper.readStandaloneCharacterBooks(id)).single;
        expect(loose.id, book.id);
        expect(loose.folderId, isNull);
        expect(loose.content, '본문');
        loose.images.addAll(await helper.readCharacterBookImages(book.id!));
        await save(
          saved,
          folders: [
            CharacterBookFolder(
              characterId: 0,
              name: 'second',
              order: 0,
              characterBooks: [loose],
            ),
          ],
        );
        final newFolder = (await helper.readCharacterBookFolders(id)).single;
        expect(
          (await helper.readCharacterBooksByFolder(newFolder.id!)).single.id,
          book.id,
        );
        expect(
          (await helper.readCharacterBookImages(book.id!)).single.id,
          imageId,
        );
        expect(await file.exists(), isTrue);
      },
    );

    test(
      'shared images survive until the last reference is committed',
      () async {
        final id = await save(Character(name: '봄'), covers: [image(-1)]);
        final copy = await save(
          Character(name: '여름'),
          covers: await helper.readCoverImages(id),
        );
        await helper.deleteCharacter(copy);
        expect(await file.exists(), isTrue);
        await save((await helper.readCharacter(id))!);
        expect(await file.exists(), isFalse);
      },
    );

    test(
      'an error deleting a child rolls back the entire edit and keeps its file',
      () async {
        final id = await save(
          Character(name: '봄', selectedCoverImageId: -1),
          covers: [image(-1)],
        );
        final db = await helper.database;
        await db.execute(
          "CREATE TRIGGER stop_delete BEFORE DELETE ON cover_images BEGIN SELECT RAISE(ABORT, 'test'); END",
        );
        await expectLater(
          save(Character(id: id, name: '여름')),
          throwsA(isA<DatabaseException>()),
        );
        final old = (await helper.readCharacter(id))!;
        expect(old.name, '봄');
        expect(
          old.selectedCoverImageId,
          (await helper.readCoverImages(id)).single.id,
        );
        expect(await file.readAsBytes(), [1, 2, 3]);
      },
    );

    test('cleanup skips paths outside the image directory', () async {
      final other =
          await File(p.join(await getDatabasesPath(), 'notes.txt')).create();
      await CharacterImageStorage.deleteImage(other.path);
      expect(await other.exists(), isTrue);
    });
  });
}
