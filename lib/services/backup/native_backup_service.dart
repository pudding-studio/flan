import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:universal_io/io.dart';

import '../../database/database_helper.dart';
import '../../database/trash_schema.dart';
import '../../models/prompt/auxiliary_history.dart';
import '../../models/prompt/shared_prompt.dart';
import '../../utils/streaming_zip_writer.dart';
import 'backup_preferences.dart';

/// Only app-relative image files and backup.db are part of the ZIP format.
String _imagePath(String name) {
  final parts = name.replaceAll('\\', '/').split('/');
  if (parts.length < 2 ||
      parts.first != 'characters' ||
      parts.any(
        (part) =>
            part.isEmpty ||
            part == '.' ||
            part == '..' ||
            part.contains(':') ||
            part.contains('\x00'),
      )) {
    throw const FormatException('Invalid backup image path');
  }
  return p.joinAll(parts);
}

Future<void> _unpack(List<String> args) async {
  final input = InputFileStream(args[0]);
  Archive? archive;
  try {
    archive = ZipDecoder().decodeStream(input);
    for (final entry in archive) {
      if (entry.isSymbolicLink) {
        throw const FormatException('Invalid ZIP entry');
      }
      if (!entry.isFile) continue;
      final name = entry.name.replaceAll('\\', '/');
      if (name != 'backup.db' && !name.startsWith('characters/')) continue;
      final relative = name == 'backup.db' ? name : _imagePath(name);
      final target = File(p.join(args[1], relative));
      await target.parent.create(recursive: true);
      await target.create(exclusive: true);
      final output = OutputFileStream(target.path);
      try {
        entry.writeContent(output);
      } finally {
        output.closeSync();
      }
      final crc = await target.openRead().fold<int>(
        0,
        (checksum, bytes) => getCrc32(bytes, checksum),
      );
      if (entry.crc32 != crc || await target.length() != entry.size) {
        throw const FormatException('Incomplete ZIP entry');
      }
    }
  } finally {
    archive?.clearSync();
    input.closeSync();
  }
}

class NativeBackupService {
  final Directory imageRoot;
  final DatabaseHelper _helper = DatabaseHelper.instance;

  NativeBackupService(this.imageRoot);

  /// Copy the database and its committed WAL while other writers are excluded.
  Future<void> exportZip(
    Directory scratch,
    String destination, {
    void Function(int current, int total)? progress,
  }) async {
    final live = await _helper.database;
    final file = File(p.join(scratch.path, 'backup.db'));
    await live.transaction((_) async {
      await File(live.path).copy(file.path);
      final wal = File('${live.path}-wal');
      if (await wal.exists()) await wal.copy('${file.path}-wal');
    }, exclusive: true);

    final copy = await openDatabase(file.path, singleInstance: false);
    try {
      await copy.execute('DROP TABLE IF EXISTS _backup_metadata');
      await copy.execute(
        'CREATE TABLE _backup_metadata (key TEXT PRIMARY KEY, value TEXT)',
      );
      final metadata = {
        'preferences': jsonEncode(
          await BackupPreferences.snapshot(native: true),
        ),
        'created_at': DateTime.now().toIso8601String(),
        'app_doc_path': imageRoot.path,
      };
      for (final entry in metadata.entries) {
        await copy.insert('_backup_metadata', {
          'key': entry.key,
          'value': entry.value,
        });
      }
      await copy.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    } finally {
      await copy.close();
    }

    final writer = await StreamingZipWriter.open(destination);
    try {
      await writer.addFile('backup.db', await file.readAsBytes());
      final images = Directory(p.join(imageRoot.path, 'characters'));
      if (await images.exists()) {
        final files =
            await images
                .list(recursive: true, followLinks: false)
                .where((entry) => entry is File)
                .cast<File>()
                .toList();
        for (var i = 0; i < files.length; i++) {
          progress?.call(i + 1, files.length);
          final name = p.relative(files[i].path, from: imageRoot.path);
          await writer.addFile(
            name.replaceAll('\\', '/'),
            await files[i].readAsBytes(),
          );
        }
      }
    } finally {
      await writer.close();
    }
  }

  /// All parsing, migrations and image extraction happen away from live data.
  Future<bool> restore({
    required String source,
    required bool zipped,
    required Future<bool> Function(String? createdAt) confirm,
  }) async {
    final scratch = await imageRoot.createTemp('.flan-restore-');
    final file = File(p.join(scratch.path, 'backup.db'));
    final oldImages = Directory(p.join(scratch.path, 'previous'));
    try {
      if (zipped) {
        await compute(_unpack, [source, scratch.path]);
        if (!await file.exists()) {
          throw const FormatException('Missing backup.db');
        }
      } else {
        await File(source).copy(file.path);
      }
      final live = await _helper.database;
      final tables = await live.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' "
        "AND name NOT LIKE 'android_%' AND name != '_backup_metadata'",
      );
      final columns = <String, String>{};
      final staged = await _helper.openBackupCopy(file.path);
      final metadata = <String, String>{};
      try {
        final result = await staged.rawQuery('PRAGMA quick_check');
        if (result.length != 1 || result.single.values.single != 'ok') {
          throw const FormatException('Invalid SQLite backup');
        }
        for (final row in tables) {
          final table = row['name'] as String;
          // Only use column names from our own schema, never from the archive.
          final info = await live.rawQuery('PRAGMA table_info("$table")');
          final incoming = await staged.rawQuery('PRAGMA table_info("$table")');
          final available = incoming.map((col) => col['name']).toSet();
          if (!info.every((column) => available.contains(column['name']))) {
            throw FormatException('Incomplete backup table: $table');
          }
          columns[table] = info.map((col) => '"${col['name']}"').join(', ');
        }
        for (final row in await staged.query('shared_prompts')) {
          SharedPrompt.fromMap(row);
        }
        for (final row in await staged.query('auxiliary_prompts')) {
          AuxiliaryHistory.validateBackup(row);
        }
        final hasMetadata = await staged.rawQuery(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='_backup_metadata'",
        );
        if (hasMetadata.isNotEmpty) {
          for (final row in await staged.query('_backup_metadata')) {
            metadata[row['key'] as String] = row['value'] as String;
          }
        }
        if (zipped) {
          await _prepareImages(staged, scratch, metadata['app_doc_path']);
        }
      } finally {
        await staged.close();
      }
      final raw = metadata['preferences'];
      final prefs = BackupPreferences.validate(
        raw == null ? <String, dynamic>{} : jsonDecode(raw),
        native: true,
      );
      if (!await confirm(metadata['created_at'])) return false;

      // SQLite rolls back the complete import, including a failed commit.
      // Keep both sets of images on the same volume until it succeeds.
      final images = Directory(p.join(imageRoot.path, 'characters'));
      final prepared = Directory(p.join(scratch.path, 'characters'));
      var installed = false;
      await live.execute('ATTACH DATABASE ? AS backup_source', [file.path]);
      try {
        await BackupPreferences.restore(prefs, (apply) async {
          await live.transaction((txn) async {
            for (final entry in columns.entries) {
              final table = entry.key;
              await txn.delete(table);
              await txn.execute(
                'INSERT INTO main."$table" (${entry.value}) '
                'SELECT ${entry.value} FROM backup_source."$table"',
              );
            }
            await TrashSchema.reserveIds(txn);
            if (zipped) {
              if (await images.exists()) await images.rename(oldImages.path);
              await prepared.rename(images.path);
              installed = true;
            }
            await apply();
          });
        });
      } catch (_) {
        if (installed) await images.rename(prepared.path);
        if (await oldImages.exists()) await oldImages.rename(images.path);
        rethrow;
      } finally {
        await live.execute('DETACH DATABASE backup_source');
      }
      if (await oldImages.exists()) await oldImages.delete(recursive: true);
      return true;
    } finally {
      // Never remove the only remaining copy if a filesystem rollback failed.
      if (!await oldImages.exists()) await scratch.delete(recursive: true);
    }
  }

  Future<void> _prepareImages(
    Database staged,
    Directory scratch,
    String? oldRoot,
  ) async {
    await Directory(p.join(scratch.path, 'characters')).create();
    for (final table in ['cover_images', 'trash_cover_images']) {
      await _prepareTableImages(staged, scratch, oldRoot, table);
    }
  }

  Future<void> _prepareTableImages(
      Database staged, Directory scratch, String? oldRoot, String table) async {
    final rows = await staged.query(
      table,
      columns: ['id', 'path'],
      where: "path IS NOT NULL AND path != '' AND image_data IS NULL",
    );
    final root = oldRoot?.replaceAll('\\', '/');
    final batch = staged.batch();
    for (final row in rows) {
      final path = (row['path'] as String).replaceAll('\\', '/');
      final relative = _imagePath(
        root != null && path.startsWith('$root/')
            ? path.substring(root.length + 1)
            : path.substring(path.indexOf('/characters/') + 1),
      );
      if (!await File(p.join(scratch.path, relative)).exists()) {
        throw const FormatException('Backup image missing');
      }
      batch.update(
        table,
        {'path': p.join(imageRoot.path, relative)},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    await batch.commit(noResult: true);
  }
}
