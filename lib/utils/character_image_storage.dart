import 'package:universal_io/io.dart';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'image_processor.dart';

/// Result of [CharacterImageStorage.saveImageBytes].
/// Native: [path] is set, [bytes] is null.
/// Web: [bytes] is set, [path] is null (no filesystem available).
class StoredImage {
  final String? path;
  final Uint8List? bytes;
  const StoredImage({this.path, this.bytes});
}

class CharacterImageStorage {
  /// Saves image bytes to {baseDir}/characters/{characterName}/{imageName}.{ext}
  /// Returns the absolute path of the saved file.
  /// Images are run through [ImageProcessor.processForStorage] first, capping
  /// the longer side at 1024px (WebP on mobile, source format on desktop).
  static Future<String> saveImage(
    String characterName,
    String imageName,
    String ext,
    Uint8List bytes,
  ) async {
    final processed = await ImageProcessor.processForStorage(
      bytes,
      originalExt: ext,
    );
    return _writeImage(characterName, imageName, processed);
  }

  static Future<String> _writeImage(
    String characterName,
    String imageName,
    ProcessedImage processed,
  ) async {
    final dir = await _characterDir(characterName);
    final filePath = await _resolvePath(dir, imageName, processed.ext);
    final file = File(filePath);
    // Re-assert parent exists right before write — guards against the dir
    // being removed between _characterDir() and writeAsBytes(), and against
    // platform-specific path quirks (OneDrive/Documents redirection on
    // Windows, non-ASCII user profile paths) that can cause a
    // PathNotFoundException at creation time.
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    await file.writeAsBytes(processed.bytes);
    return filePath;
  }

  /// Compressed audio and video must never go through the image encoder.
  static Future<StoredImage> saveMediaBytes(
    String characterName, String name, String ext, Uint8List bytes,
  ) async {
    if (kIsWeb) return StoredImage(bytes: bytes);
    return StoredImage(path: await _writeImage(
      characterName, name, ProcessedImage(bytes, ext),
    ));
  }

  /// Platform-aware variant: writes to disk on native, keeps bytes in-memory on web.
  /// Callers store the result on [CoverImage] via either `path` or `imageData`,
  /// and rendering picks whichever is available via `resolveImageData()`.
  static Future<StoredImage> saveImageBytes(
    String characterName,
    String imageName,
    String ext,
    Uint8List bytes, {
    bool cardAsset = false,
  }) async {
    if (cardAsset && ImageProcessor.canKeepWebpAsset(bytes)) {
      if (kIsWeb) return StoredImage(bytes: bytes);
      final path = await _writeImage(
        characterName, imageName, ProcessedImage(bytes, 'webp'),
      );
      return StoredImage(path: path);
    }
    if (kIsWeb) {
      final processed = await ImageProcessor.processForStorage(
        bytes,
        originalExt: ext,
      );
      return StoredImage(bytes: processed.bytes);
    }
    final path = await saveImage(characterName, imageName, ext, bytes);
    return StoredImage(path: path);
  }

  /// Loads image bytes from the given absolute path. Returns null if not found.
  static Future<Uint8List?> loadImage(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  }

  /// Deletes the image file at the given path. Silently ignores missing files.
  static Future<void> deleteImage(String path) async {
    if (kIsWeb || !p.isAbsolute(path)) return;
    final root = Directory(p.join((await baseStorageDir()).path, 'characters'));
    final file = File(path);
    if (!p.isWithin(root.path, p.normalize(path)) || !await file.exists()) {
      return;
    }
    // A restored path or a link must never delete files outside app storage.
    final base = await root.parent.resolveSymbolicLinks();
    final target = await file.resolveSymbolicLinks();
    if (p.isWithin(p.join(base, 'characters'), target)) {
      await file.delete();
    }
  }

  /// Returns the character-specific directory, creating it if necessary.
  ///
  /// On desktop (Windows/macOS/Linux) we use the application support directory
  /// instead of the Documents folder to avoid OneDrive redirection, Korean/
  /// non-ASCII user profile path issues on Windows, and Documents folder
  /// permission quirks that surface as PathNotFoundException at file
  /// creation time.
  static Future<String> _characterDir(String characterName) async {
    final baseDir = await baseStorageDir();
    final safeCharName = _sanitizeFileName(characterName);
    final dir = Directory(p.join(baseDir.path, 'characters', safeCharName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  static Future<Directory> baseStorageDir() async {
    if (!kIsWeb &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return getApplicationSupportDirectory();
    }
    return getApplicationDocumentsDirectory();
  }

  /// Resolves a unique file path, appending _1, _2, ... suffix on collision.
  static Future<String> _resolvePath(String dir, String baseName, String ext) async {
    final safeName = _sanitizeFileName(baseName);
    final normalizedExt = RegExp(r'^[A-Za-z0-9]{1,10}$').hasMatch(ext)
        ? ext.toLowerCase()
        : 'bin';
    var candidate = p.join(dir, '$safeName.$normalizedExt');
    var counter = 1;
    while (await File(candidate).exists()) {
      candidate = p.join(dir, '${safeName}_$counter.$normalizedExt');
      counter++;
    }
    return candidate;
  }

  /// Removes characters that are illegal in file/directory names.
  static String _sanitizeFileName(String name) {
    return name
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .trim()
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^[._]+|[._]+$'), '');
  }
}
