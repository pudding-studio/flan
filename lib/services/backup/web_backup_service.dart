import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../database/database_helper.dart';
import '../../database/chat_defaults.dart';
import '../../database/trash_schema.dart';
import '../../database/prompt_persistence.dart';
import '../../models/prompt/auxiliary_history.dart';
import '../../models/prompt/shared_prompt.dart';
import '../../utils/log_redaction.dart';
import 'backup_preferences.dart';

/// Web-only backup format: a single JSON file dumping all user tables and a
/// whitelisted subset of SharedPreferences. BLOB columns (e.g. character image
/// bytes) are wrapped as `{"__b64__": "..."}` markers and round-tripped via
/// base64. Not interchangeable with the native ZIP+SQLite backup format.
class WebBackupService {
  static const int _formatVersion = 1;

  static Future<Set<String>> _tables(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    return rows
        .map((row) => row['name'] as String)
        .where(
          (name) =>
              !name.startsWith('sqlite_') &&
              !name.startsWith('android_') &&
              name != '_backup_metadata',
        )
        .toSet();
  }

  /// Builds a JSON snapshot of every user table + whitelisted prefs.
  /// Returns the raw bytes ready to be downloaded by the browser.
  Future<Uint8List> exportToBytes() async {
    final db = await DatabaseHelper.instance.database;

    final tables = <String, List<Map<String, Object?>>>{};
    await db.transaction((txn) async {
      for (final name in await _tables(txn)) {
        final rows = await txn.query(name);
        tables[name] =
            rows
                .map(
                  (row) => _encodeRow(
                    name == 'chat_logs' ? LogRedaction.row(row) : row,
                  ),
                )
                .toList();
      }
    });
    final prefsData = await BackupPreferences.snapshot(native: false);

    final envelope = <String, Object?>{
      'format': 'flan_web_backup',
      'format_version': _formatVersion,
      'schema_version': await db.getVersion(),
      'created_at': DateTime.now().toIso8601String(),
      'tables': tables,
      'preferences': prefsData,
    };

    final jsonStr = jsonEncode(envelope);
    return Uint8List.fromList(utf8.encode(jsonStr));
  }

  /// Restores a snapshot produced by [exportToBytes]. Wipes existing rows in
  /// every dumped table before inserting; preferences in the whitelist are
  /// overwritten in-place.
  Future<RestoreResult> restoreFromBytes(Uint8List bytes) async {
    return (await restoreWithConfirmation(bytes, confirm: (_) async => true))!;
  }

  Future<RestoreResult?> restoreWithConfirmation(
    Uint8List bytes, {
    required Future<bool> Function(String createdAt) confirm,
  }) async {
    final Map<String, Object?> envelope;
    try {
      envelope = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    } catch (e) {
      throw const FormatException('백업 파일이 올바른 JSON이 아닙니다.');
    }

    if (envelope['format'] != 'flan_web_backup') {
      throw const FormatException('Flan 웹 백업 파일이 아닙니다.');
    }

    final tables = envelope['tables'];
    final backupSchemaVersion = envelope['schema_version'];
    final createdAt = envelope['created_at'];
    // Web backups first shipped with schema 52.
    final db = await DatabaseHelper.instance.database;
    final dbSchemaVersion = await db.getVersion();
    if (envelope['format_version'] != _formatVersion ||
        backupSchemaVersion is! int ||
        backupSchemaVersion < 52 ||
        backupSchemaVersion > dbSchemaVersion ||
        tables is! Map<String, dynamic> ||
        createdAt is! String ||
        DateTime.tryParse(createdAt) == null) {
      throw const FormatException('Invalid or unsupported backup format');
    }

    final prefs = BackupPreferences.validate(
      envelope['preferences'],
      native: false,
    );
    final expected = await _tables(db);
    if (backupSchemaVersion < 58) expected.remove('auxiliary_prompts');
    final legacyShared = backupSchemaVersion < 74 && !tables.containsKey('shared_prompts');
    if (legacyShared) expected.remove('shared_prompts');
    final legacyTrash = backupSchemaVersion < 70 && !tables.containsKey('trash_items');
    if (legacyTrash) expected.removeAll(TrashSchema.names);
    if (tables.length != expected.length ||
        !expected.containsAll(tables.keys)) {
      throw const FormatException('Incomplete backup tables');
    }

    if (!await confirm(createdAt)) return null;
    await BackupPreferences.restore(prefs, (apply) async {
      await db.transaction((txn) async {
        if (legacyShared) await txn.delete('shared_prompts');
        if (legacyTrash) {
          for (final name in TrashSchema.names) {
            await txn.delete(name);
          }
        }
        for (final name in expected) {
          final rows = tables[name];
          if (rows is! List) throw FormatException('Invalid table: $name');
          final info = await txn.rawQuery('PRAGMA table_info("$name")');
          final columns = {
            for (final c in info) c['name'] as String: c['type'],
          };
          final ids = <int>{};
          await txn.delete(name);
          var batch = txn.batch();
          for (final row in rows) {
            if (row is! Map<String, dynamic> ||
                row['id'] is! int ||
                !ids.add(row['id'] as int) ||
                (backupSchemaVersion == dbSchemaVersion &&
                    row.length != columns.length)) {
              throw FormatException('Invalid row: $name');
            }
            final decoded = _decodeRow(row);
            for (final field in decoded.entries) {
              final value = field.value;
              final valid = switch (columns[field.key]) {
                'INTEGER' => value == null || value is int,
                'TEXT' => value == null || value is String,
                'REAL' => value == null || value is num,
                'BLOB' => value == null || value is Uint8List,
                _ => false,
              };
              if (!valid) {
                throw FormatException('Invalid column: $name.${field.key}');
              }
            }
            if (backupSchemaVersion < 61 && name == 'chat_message_metadata') {
              decoded['agent_summarized'] = decoded['is_pinned'] == 1 ? 1 : 0;
            }
            if (name == 'shared_prompts') SharedPrompt.fromMap(decoded);
            if (name == 'auxiliary_prompts') AuxiliaryHistory.validateBackup(decoded);
            batch.insert(
              name,
              name == 'chat_logs' ? LogRedaction.row(decoded) : decoded,
            );
            if (batch.length >= 250) {
              await batch.commit(noResult: true);
              batch = txn.batch();
            }
          }
          if (batch.length > 0) await batch.commit(noResult: true);
        }
        if (backupSchemaVersion < 63) {
          await PromptPersistence.markLegacyEdits(txn);
        }
        if (backupSchemaVersion < 75) {
          await ChatDefaults.backfill(txn);
        }
        await TrashSchema.reserveIds(txn);
        await apply();
      });
    });

    return RestoreResult(
      backupSchemaVersion: backupSchemaVersion,
      currentSchemaVersion: dbSchemaVersion,
      createdAt: createdAt,
      tableCount: expected.length,
    );
  }

  // ── encode/decode helpers ──────────────────────────────────────────────────

  static Map<String, Object?> _encodeRow(Map<String, Object?> row) {
    final out = <String, Object?>{};
    row.forEach((key, value) {
      out[key] = _encodeValue(value);
    });
    return out;
  }

  static Object? _encodeValue(Object? value) {
    if (value is Uint8List) {
      return {'__b64__': base64.encode(value)};
    }
    return value;
  }

  static Map<String, Object?> _decodeRow(Map<String, Object?> row) {
    final out = <String, Object?>{};
    row.forEach((key, value) {
      out[key] = _decodeValue(value);
    });
    return out;
  }

  static Object? _decodeValue(Object? value) {
    if (value is Map) {
      if (value.length != 1 || value['__b64__'] is! String) {
        throw const FormatException('Invalid binary data');
      }
      return base64.decode(value['__b64__'] as String);
    }
    return value;
  }
}

class RestoreResult {
  final int? backupSchemaVersion;
  final int currentSchemaVersion;
  final String? createdAt;
  final int tableCount;

  const RestoreResult({
    required this.backupSchemaVersion,
    required this.currentSchemaVersion,
    required this.createdAt,
    required this.tableCount,
  });

  bool get hasSchemaMismatch =>
      backupSchemaVersion != null &&
      backupSchemaVersion != currentSchemaVersion;
}
