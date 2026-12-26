import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/character_book_folder.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/models/character/emotion_mode.dart';
import 'package:flan/services/character_bundle.dart';
import 'package:flan/services/flan_character_file.dart';
import 'package:flan/utils/character_exporter.dart';
import 'package:flan/utils/character_importer.dart';
import 'package:flutter_test/flutter_test.dart';

CharacterBundle fileFixture() {
  CoverImage image(int id, String type) => CoverImage(
    id: id,
    name: '중복',
    imageType: type,
    order: id,
    characterId: 1,
    imageData: Uint8List.fromList([id, 2, 3]),
  );
  return CharacterBundle(
    character: Character(
      id: 1,
      name: '봄/여름',
      communityName: '도시',
      worldStartDate: DateTime(2020),
      selectedCoverImageId: 2,
      emotionMode: EmotionMode.classifier,
    ),
    images: [
      image(1, 'cover'),
      image(2, 'cover'),
      image(3, 'additional'),
      image(4, 'background'),
      image(5, 'emotion'),
    ],
    characterBookFolders: [
      CharacterBookFolder(
        id: 2,
        characterId: 1,
        name: 'folder',
        order: 0,
        characterBooks: [
          CharacterBook(
            id: 3,
            folderId: 2,
            characterId: 1,
            name: 'book',
            order: 0,
            content: '본문',
            images: [image(6, 'characterBook')],
          ),
        ],
      ),
    ],
    standaloneCharacterBooks: [
      CharacterBook(
        id: 4,
        characterId: 1,
        name: 'standalone',
        order: 1,
        images: [image(7, 'characterBook')],
      ),
    ],
  );
}

void main() {
  test(
    'Flan file round trip preserves duplicate names, selected cover and book images',
    () async {
      final original = fileFixture();
      final bytes = await CharacterExporter.encodeCard(original, 'flan');
      final read = await CharacterImporter.read('한글.FLAN', bytes, 'default');
      expect(read.character.name, original.character.name);
      expect(read.character.selectedCoverImageId, 2);
      expect(read.images.map((image) => image.name), everyElement('중복'));
      expect(read.images.map((image) => image.imageData!.first), [
        1,
        2,
        3,
        4,
        5,
      ]);
      expect(
        read.allCharacterBooks.map(
          (book) => book.images.single.imageData!.first,
        ),
        [6, 7],
      );
      expect(read.allCharacterBooks, hasLength(2));
      expect(read.character.emotionMode, EmotionMode.classifier);
    },
  );

  test('a valid PK signature in a preview does not hide the ZIP', () async {
    final bytes = await FlanCharacterFile.encode(
      fileFixture(),
      Uint8List.fromList([1, 80, 75, 3, 4, 5]),
    );
    expect(FlanCharacterFile.decode(bytes).images, hasLength(5));
    expect(
      () => FlanCharacterFile.decode(bytes.sublist(0, bytes.length - 10)),
      throwsFormatException,
    );
  });

  test(
    'legacy ZIP looks up images by name and ignores paths from other devices',
    () async {
      final meta = Character(name: 'old').toJson(
        coverImages: [
          CoverImage(
            characterId: 0,
            name: '표지',
            order: 0,
            path: '/old/documents/img.png',
          ),
        ],
      );
      final manifest = utf8.encode(jsonEncode(meta));
      final zip =
          Archive()
            ..addFile(ArchiveFile('character.json', manifest.length, manifest))
            ..addFile(ArchiveFile('images/표지.png', 3, [1, 2, 3]));
      final data = FlanCharacterFile.decode(
        Uint8List.fromList(ZipEncoder().encode(zip)),
      );
      expect(data.images.single.imageData, [1, 2, 3]);
      expect(data.images.single.path, isNull);
      expect(() => FlanCharacterFile.fromJson(meta), throwsFormatException);
    },
  );

  test('the five card export formats produce readable containers', () async {
    final bundle = CharacterBundle(
      character: Character(name: 'Test', description: 'Example'),
    );
    for (final format in [
      'v2_png',
      'v3_png',
      'v3_json',
      'v3_charx',
      'v3_charx_jpeg',
    ]) {
      final bytes = await CharacterExporter.encodeCard(bundle, format);
      if (format.contains('png')) {
        expect(bytes.take(4), [137, 80, 78, 71], reason: format);
      } else {
        final result = await CharacterImporter.read(
          format.contains('json') ? 'Test.json' : 'Test.charx',
          bytes,
          'cover',
        );
        expect(result.character.name, 'Test', reason: format);
      }
    }
  });
}
