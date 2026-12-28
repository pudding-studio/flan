import '../database/database_helper.dart';
import '../models/character/character.dart';
import '../models/character/character_book_folder.dart';
import '../models/character/cover_image.dart';
import '../models/character/persona.dart';
import '../models/character/start_scenario.dart';

/// Persists a complete editor snapshot. Moves and removals are resolved only
/// after every remaining child has a permanent parent and ID.
class CharacterSaveService {
  static Future<int> save({
    required Character character,
    required List<CharacterBookFolder> folders,
    required List<CharacterBook> standaloneBooks,
    required List<Persona> personas,
    required List<StartScenario> scenarios,
    required List<CoverImage> covers,
    required List<CoverImage> additional,
    required List<CoverImage> backgrounds,
    required List<CoverImage> emotions,
    List<CoverImage>? media,
  }) async {
    if (character.name.trim().isEmpty) {
      throw ArgumentError('Missing character name');
    }
    final helper = DatabaseHelper.instance;
    final db = await helper.database;
    final removedPaths = <String>{};
    final savedId = await db.transaction((txn) async {
      final fields =
          character.toMap()
            ..remove('id')
            ..['selected_cover_image_id'] = null;
      final int characterId;
      if (character.id == null) {
        characterId = await txn.insert('characters', fields);
      } else {
        characterId = character.id!;
        fields.remove('created_at');
        fields.remove('sort_order');
        final updated = await txn.update(
          'characters',
          fields,
          where: 'id = ?',
          whereArgs: [characterId],
        );
        if (updated != 1) throw StateError('Character no longer exists');
      }

      // Children first when removing obsolete rows, including on databases
      // that enforce foreign keys.
      final remaining = <String, Set<int>>{};
      for (final table in [
        'cover_images',
        'character_books',
        'character_book_folders',
        'personas',
        'start_scenarios',
      ]) {
        final rows = await txn.query(
          table,
          columns: ['id', if (table == 'cover_images') 'path'],
          // The image editor doesn't edit attached audio and video.
          where: table == 'cover_images' && media == null
              ? "character_id = ? AND image_type NOT IN ('audio','video')"
              : 'character_id = ?',
          whereArgs: [characterId],
        );
        remaining[table] = {for (final row in rows) row['id'] as int};
        if (table == 'cover_images') {
          removedPaths.addAll(
            rows.map((row) => row['path']).whereType<String>(),
          );
        }
      }

      Future<int> persist(String table, Map<String, dynamic> values) async {
        final id = values.remove('id') as int?;
        final owner = values['character_id'];
        values['character_id'] = characterId;
        if (character.id == null ||
            owner != characterId ||
            id == null ||
            id <= 0) {
          return txn.insert(table, values);
        }
        if (!remaining[table]!.remove(id)) {
          throw StateError('Missing or duplicate $table row $id');
        }
        await txn.update(
          table,
          values,
          where: 'id = ? AND character_id = ?',
          whereArgs: [id, characterId],
        );
        return id;
      }

      Future<int> saveImage(CoverImage image, String type, [int? bookId]) {
        removedPaths.remove(image.path);
        return persist(
          'cover_images',
          image.toMap()
            ..['image_type'] = type
            ..['character_book_id'] = bookId,
        );
      }

      Future<void> saveBook(CharacterBook book, int? folderId) async {
        final bookId = await persist(
          'character_books',
          book.toMap()..['folder_id'] = folderId,
        );
        for (final image in book.images) {
          await saveImage(image, 'characterBook', bookId);
        }
      }

      for (final folder in folders) {
        final folderId = await persist(
          'character_book_folders',
          folder.toMap(),
        );
        for (final book in folder.characterBooks) {
          await saveBook(book, folderId);
        }
      }
      for (final book in standaloneBooks) {
        await saveBook(book, null);
      }
      for (final persona in personas) {
        await persist('personas', persona.toMap());
      }
      for (final scenario in scenarios) {
        await persist('start_scenarios', scenario.toMap());
      }
      int? firstCoverId;
      int? selectedId;
      for (final image in covers) {
        final saved = await saveImage(image, 'cover');
        firstCoverId ??= saved;
        if (image.id != null && image.id == character.selectedCoverImageId) {
          selectedId = saved;
        }
      }
      for (final image in additional) {
        await saveImage(image, 'additional');
      }
      for (final image in backgrounds) {
        await saveImage(image, 'background');
      }
      for (final image in emotions) {
        await saveImage(image, 'emotion');
      }
      for (final item in media ?? const <CoverImage>[]) {
        if (item.isMedia) await saveImage(item, item.imageType);
      }
      if (character.id == null) selectedId ??= firstCoverId;
      if (selectedId != null) {
        await txn.update(
          'characters',
          {'selected_cover_image_id': selectedId.toString()},
          where: 'id = ?',
          whereArgs: [characterId],
        );
      }

      for (final entry in remaining.entries) {
        final selection = switch (entry.key) {
          'personas' => 'selected_persona_id',
          'start_scenarios' => 'selected_start_scenario_id',
          _ => null,
        };
        for (final id in entry.value) {
          if (selection != null) {
            await txn.update(
              'chat_rooms',
              {selection: null},
              where: '$selection = ?',
              whereArgs: [id],
            );
          }
          await txn.delete(entry.key, where: 'id = ?', whereArgs: [id]);
        }
      }
      return characterId;
    });
    await helper.deleteUnusedImageFiles(removedPaths);
    return savedId;
  }
}
