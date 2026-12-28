import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../models/character/character.dart';
import '../models/character/character_book_folder.dart';
import '../models/character/cover_image.dart';
import '../models/character/persona.dart';
import '../models/character/start_scenario.dart';
import '../utils/character_card_parser.dart';
import '../utils/file_transfer.dart';
import '../utils/risu_media.dart';
import 'character_bundle.dart';

class FlanCharacterFile {
  /// Keep image bytes separate from the manifest. Old readers can still use
  /// the original file names, while new ones resolve duplicates by exact path.
  static Future<void> writeEntries(
    CharacterBundle data,
    Future<void> Function(String name, List<int> bytes) add,
  ) async {
    final files = <String, CoverImage>{};
    Map<String, dynamic> imageEntry(CoverImage image) {
      final dir = switch (image.imageType) {
        'emotion' => 'images/emotion',
        'audio' || 'video' => 'media',
        'characterBook' => 'images/books',
        'background' => 'images/backgrounds',
        _ => 'images',
      };
      var ext = p.extension(image.path ?? '').replaceFirst('.', '');
      if (image.imageData != null) {
        ext = CharacterCardParser.mimeToExt(
          CharacterCardParser.detectMimeType(image.imageData!),
        );
      }
      if (!RegExp(r'^[a-zA-Z0-9]{1,8}$').hasMatch(ext)) ext = 'png';
      final filename = FileTransfer.safeName('${image.name}.$ext');
      var path = '$dir/$filename';
      for (int i = 1; files.containsKey(path); i++) {
        path = '$dir/${p.posix.withoutExtension(filename)}_$i.$ext';
      }
      files[path] = image;
      return {
        'id': image.id,
        'characterId': image.characterId,
        'name': image.name,
        'order': image.order,
        'imageType': image.imageType,
        'isExpanded': image.isExpanded,
        'archivePath': path,
      };
    }

    Map<String, dynamic> bookEntry(CharacterBook book) => {
      ...book.copyWith(images: []).toJson(),
      'images': book.images.map(imageEntry).toList(),
    };
    final json =
        data.character.toJson(
            personas: data.personas,
            startScenarios: data.startScenarios,
          )
          ..['coverImages'] = data.images.map(imageEntry).toList()
          ..['characterBookFolders'] = [
            for (final folder in data.characterBookFolders)
              {
                ...folder.copyWith(characterBooks: []).toJson(),
                'characterBooks': folder.characterBooks.map(bookEntry).toList(),
              },
          ]
          ..['standaloneCharacterBooks'] =
              data.standaloneCharacterBooks.map(bookEntry).toList();
    await add('character.json', utf8.encode(jsonEncode(json)));
    for (final entry in files.entries) {
      final bytes = await entry.value.resolveImageData();
      if (bytes == null) throw StateError('Missing image: ${entry.value.name}');
      await add(entry.key, bytes);
    }
  }

  static Future<Uint8List> encode(
    CharacterBundle bundle,
    Uint8List coverPng,
  ) async {
    final archive = Archive();
    await writeEntries(bundle, (name, bytes) async {
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    return (BytesBuilder(copy: false)
          ..add(coverPng)
          ..add(ZipEncoder().encode(archive)))
        .takeBytes();
  }

  /// Resolve the archive from its central directory so the bytes of a PNG
  /// or JPEG preview cannot be mistaken for the first ZIP entry.
  static Archive openArchive(Uint8List bytes) {
    final view = ByteData.sublistView(bytes);
    for (var i = bytes.length - 22; i >= 0 && i >= bytes.length - 65557; i--) {
      if (view.getUint32(i, Endian.little) != 0x06054b50) continue;
      if (i + 22 + view.getUint16(i + 20, Endian.little) != bytes.length) {
        continue;
      }
      final start =
          i -
          view.getUint32(i + 12, Endian.little) -
          view.getUint32(i + 16, Endian.little);
      if (start >= 0 && view.getUint32(start, Endian.little) == 0x04034b50) {
        return ZipDecoder().decodeBytes(
          Uint8List.sublistView(bytes, start),
          verify: true,
        );
      }
    }
    throw const FormatException('Invalid character archive');
  }

  static CharacterBundle decode(Uint8List bytes) {
    final archive = openArchive(bytes);
    final manifest = archive.findFile('character.json');
    if (manifest == null) throw const FormatException('Missing character.json');
    final data =
        jsonDecode(utf8.decode(manifest.content)) as Map<String, dynamic>;
    return fromJson(data, archive: archive);
  }

  static CharacterBundle fromJson(
    Map<String, dynamic> data, {
    Archive? archive,
  }) {
    if (data['format'] != 'flan_v1') {
      throw const FormatException('Unknown Flan format');
    }
    void resolveImages(Object? images) {
      for (final item
          in (images as List? ?? const []).cast<Map<String, dynamic>>()) {
        // Local paths from an imported document are never trusted.
        item.remove('path');
        item['characterId'] ??= 0;
        final path = item['archivePath'] as String?;
        if (archive != null) {
          final dir =
              item['imageType'] == 'emotion' ? 'images/emotion' : 'images';
          final entry =
              path != null
                  ? archive.findFile(path)
                  : archive
                      .where(
                        (file) =>
                            file.isFile &&
                            p.posix.dirname(file.name) == dir &&
                            p.posix.basenameWithoutExtension(file.name) ==
                                item['name'],
                      )
                      .firstOrNull;
          if (entry != null && entry.isFile) item['imageData'] = entry.content;
        }
        if (item['imageData'] == null) {
          throw const FormatException('Missing character image');
        }
      }
    }

    final folders =
        (data['characterBookFolders'] ?? data['lorebookFolders'] ?? []) as List;
    final standalone =
        (data['standaloneCharacterBooks'] ?? data['standaloneLorebooks'] ?? [])
            as List;
    final covers = (data['coverImages'] as List?) ?? [];
    resolveImages(covers);
    for (final folder in folders) {
      for (final book in folder['characterBooks'] ?? []) {
        resolveImages(book['images']);
      }
    }
    for (final book in standalone) {
      resolveImages(book['images']);
    }
    List<T> read<T>(Object? list, T Function(Map<String, dynamic>) parse) =>
        (list as List? ?? []).cast<Map<String, dynamic>>().map(parse).toList();
    final images = read(covers, CoverImage.fromJson);
    images.removeWhere((item) {
      if (!item.isMedia) return false;
      final bytes = item.imageData;
      return bytes == null ||
          cardMediaMime(bytes)?.startsWith('${item.imageType}/') != true;
    });
    return CharacterBundle(
      character: Character.fromJson(data),
      personas: read(data['personas'], Persona.fromJson),
      startScenarios: read(data['startScenarios'], StartScenario.fromJson),
      characterBookFolders: read(folders, CharacterBookFolder.fromJson),
      standaloneCharacterBooks: read(standalone, CharacterBook.fromJson),
      images: images,
    );
  }
}
