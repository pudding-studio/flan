import '../database/database_helper.dart';
import '../models/character/character.dart';
import '../models/character/character_book_folder.dart';
import '../models/character/cover_image.dart';
import '../models/character/persona.dart';
import '../models/character/start_scenario.dart';
import 'character_save_service.dart';

/// The complete character graph shared by duplicate, export and import.
class CharacterBundle {
  final Character character;
  final List<int> invalidEntries;
  final List<Persona> personas;
  final List<StartScenario> startScenarios;
  final List<CharacterBookFolder> characterBookFolders;
  final List<CharacterBook> standaloneCharacterBooks;
  final List<CoverImage> images;

  CharacterBundle({
    required this.character,
    this.invalidEntries = const [],
    this.personas = const [],
    this.startScenarios = const [],
    this.characterBookFolders = const [],
    this.standaloneCharacterBooks = const [],
    this.images = const [],
  });

  CharacterBundle withCharacter(Character value) => CharacterBundle(
    character: value,
    invalidEntries: invalidEntries,
    personas: personas,
    startScenarios: startScenarios,
    characterBookFolders: characterBookFolders,
    standaloneCharacterBooks: standaloneCharacterBooks,
    images: images,
  );

  List<CharacterBook> get allCharacterBooks => [
    ...characterBookFolders.expand((folder) => folder.characterBooks),
    ...standaloneCharacterBooks,
  ];

  static Future<CharacterBundle> load(int id) async {
    final db = DatabaseHelper.instance;
    final character = await db.readCharacter(id);
    if (character == null) throw StateError('Character no longer exists');
    final folders = await db.readCharacterBookFolders(id);
    for (final folder in folders) {
      folder.characterBooks.addAll(
        await db.readCharacterBooksByFolder(folder.id!),
      );
    }
    final bundle = CharacterBundle(
      character: character,
      personas: await db.readPersonas(id),
      startScenarios: await db.readStartScenarios(id),
      characterBookFolders: folders,
      standaloneCharacterBooks: await db.readStandaloneCharacterBooks(id),
      images: [
        ...await db.readCoverImages(id),
        ...await db.readAdditionalImages(id),
        ...await db.readEmotionImages(id),
        ...await db.readBackgroundImages(id),
        ...await db.readCardMedia(id),
      ],
    );
    for (final book in bundle.allCharacterBooks) {
      book.images.addAll(await db.readCharacterBookImages(book.id!));
    }
    return bundle;
  }

  Future<int> insert({String? copyName}) {
    final newCharacter = Character.fromJson({
      ...character.toJson(),
      'sortOrder': null,
      if (copyName != null) ...{
        'name': copyName,
        'createdAt': null,
        'updatedAt': null,
        'isDraft': false,
      },
    });
    List<CoverImage> ofType(String type) =>
        images.where((image) => image.imageType == type).toList();
    return CharacterSaveService.save(
      character: newCharacter,
      folders: characterBookFolders,
      standaloneBooks: standaloneCharacterBooks,
      personas: personas,
      scenarios: startScenarios,
      covers: ofType('cover'),
      additional: ofType('additional'),
      backgrounds: ofType('background'),
      emotions: ofType('emotion'),
      media: images.where((item) => item.isMedia).toList(),
    );
  }
}
