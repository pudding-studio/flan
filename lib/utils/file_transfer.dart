import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:universal_io/io.dart';

import '../services/backup/web_download.dart';

class FileTransfer {
  /// Preserve the requested extension while keeping user-supplied names
  /// within a single path component on all desktop and mobile platforms.
  static String safeName(String raw) {
    final name = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .trim()
        .replaceAll(RegExp(r'[ .]+$'), '');
    final ext = p.posix.extension(name);
    final suffix = ext.length <= 12 ? ext : '';
    var stem = name
        .substring(0, name.length - suffix.length)
        .replaceFirst(RegExp(r'^[ .]+'), '');
    if (stem.isEmpty) stem = 'Flan';
    if (RegExp(
      r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
      caseSensitive: false,
    ).hasMatch(stem)) {
      stem = '_$stem';
    }
    var length = 0;
    final safe = StringBuffer();
    for (final rune in stem.runes) {
      final char = String.fromCharCode(rune);
      length += utf8.encode(char).length;
      if (length > 180) break;
      safe.write(char);
    }
    return '$safe$suffix';
  }

  static Future<({String name, Uint8List bytes})?> pick({
    bool json = false,
  }) async {
    final picked = await FilePicker.platform.pickFiles(
      type: json ? FileType.custom : FileType.any,
      allowedExtensions: json ? ['json'] : null,
      withData: kIsWeb,
    );
    if (picked == null || picked.files.isEmpty) return null;
    final file = picked.files.single;
    return (name: file.name, bytes: await readBytes(file));
  }

  static Future<Uint8List> readBytes(PlatformFile file) async {
    final bytes = file.bytes;
    if (bytes != null) return bytes;
    if (!kIsWeb && file.path != null) return File(file.path!).readAsBytes();
    throw const FormatException('Cannot read the selected file');
  }

  /// Returns the actual destination for the success message, or null if
  /// the platform save dialog was dismissed.
  static Future<String?> save(String name, Uint8List bytes) async {
    final fileName = safeName(name);
    if (kIsWeb) {
      await downloadBytesAsFile(bytes, fileName);
      return fileName;
    }
    final temp = await (await getTemporaryDirectory()).createTemp('flan-file-');
    try {
      final source = await File(
        p.join(temp.path, 'export'),
      ).writeAsBytes(bytes);
      return await saveExisting(fileName, source);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  static Future<String?> saveExisting(String name, File source) async {
    final fileName = safeName(name);
    if (Platform.isAndroid) {
      const platform = MethodChannel('com.flanapp.flan/file_saver');
      final ok = await platform.invokeMethod<bool>('copyFileToDownloads', {
        'sourcePath': source.path,
        'fileName': fileName,
      });
      if (ok != true) throw const FileSystemException('Could not save file');
      return 'Downloads/$fileName';
    }
    if (Platform.isIOS) {
      final dir = await getApplicationDocumentsDirectory();
      final path = p.join(dir.path, fileName);
      var target = path;
      for (int i = 1; await File(target).exists(); i++) {
        target = '${p.withoutExtension(path)} ($i)${p.extension(path)}';
      }
      await source.copy(target);
      return target;
    }
    final target = await FilePicker.platform.saveFile(fileName: fileName);
    if (target == null) return null;
    await source.copy(target);
    return target;
  }
}
