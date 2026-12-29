import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../models/prompt/auxiliary_catalog.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/shared_prompt.dart';
import 'prompt_output_format.dart';

/// Read on demand so a restored backup or an edit in another tab takes
/// effect on the next generation, even for character-specific presets.
class SharedPromptService {
  static final changes = ValueNotifier<int>(0);
  static const _table = 'shared_prompts';
  static final _db = DatabaseHelper.instance;

  static Future<List<SharedPrompt>> all() async {
    final db = await _db.database;
    final rows = await db.query(_table, orderBy: 'name COLLATE NOCASE, id');
    return rows.map(SharedPrompt.fromMap).toList();
  }

  static Future<AuxiliaryPrompt> resolve(AuxiliaryPrompt local) async {
    final link = local.shared;
    if (link == null || !local.key.supportsShared) return local;
    final db = await _db.database;
    final rows = await db.query(_table, where: 'id = ?', whereArgs: [link.id]);
    if (rows.isEmpty) return local.withShared(null);
    return SharedPrompt.fromMap(rows.single).compose(local);
  }

  static Future<int> save(SharedPrompt value) async {
    if (value.name.trim().isEmpty || !value.valid) {
      throw const FormatException('Invalid shared prompt');
    }
    final db = await _db.database;
    final id = value.id;
    final int saved;
    if (id == null) {
      saved = await db.insert(_table, value.toMap());
    } else {
      final count = await db.update(
        _table,
        value.toMap(),
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count != 1) throw StateError('Shared prompt no longer exists');
      saved = id;
    }
    changes.value++;
    return saved;
  }

  static Future<bool> remove(int id) async {
    final db = await _db.database;
    final removed = await db.transaction((txn) async {
      for (final row in await txn.query('auxiliary_prompts')) {
        final c = AuxiliaryCatalog.fromRow(row);
        if (c.base.shared?.id == id ||
            c.named.values.any((v) => v.prompt.shared?.id == id)) {
          return false;
        }
      }
      await txn.delete(_table, where: 'id = ?', whereArgs: [id]);
      return true;
    });
    if (removed) changes.value++;
    return removed;
  }

  /// Leave the source messages untouched. Only extract the output contract.
  static Future<SharedPromptLink> link(AuxiliaryPrompt prompt, int id) async {
    if (!prompt.key.supportsShared) throw ArgumentError.value(prompt.key);
    final old = prompt.shared;
    if (old != null) return SharedPromptLink(id, old.native, old.english);
    final format = await PromptOutputFormat.auxiliary(prompt.key);
    final parts =
        prompt.messages
            .map((m) => format.partition(m).format)
            .whereType<AuxiliaryPromptMessage>()
            .toList();
    String combined(bool english) {
      final texts = parts
          .map((p) => p.text(english))
          .where((s) => s.trim().isNotEmpty);
      return texts.isEmpty ? format.fallback.text(english) : texts.join('\n\n');
    }

    return SharedPromptLink(id, combined(false), combined(true));
  }

  /// Preserve explicit markers on import. Otherwise replace the protected
  /// format with a single movable slot, keeping the other roles in order.
  static List<AuxiliaryPromptMessage> template(
    List<AuxiliaryPromptMessage> source,
    PromptOutputFormat format,
  ) {
    final result = <AuxiliaryPromptMessage>[];
    bool hasSlot(AuxiliaryPromptMessage m) =>
        !m.isOutputFormat &&
        (m.contentNative.contains(SharedPrompt.slot) ||
            m.contentEnglish.contains(SharedPrompt.slot));
    var placed = source.any(hasSlot);
    void addSlot(AuxiliaryPromptRole role) {
      if (placed) return;
      placed = true;
      result.add(
        AuxiliaryPromptMessage(
          role: role,
          contentNative: SharedPrompt.slot,
          contentEnglish: SharedPrompt.slot,
        ),
      );
    }

    for (final m in source) {
      if (hasSlot(m)) {
        result.add(m);
        continue;
      }
      final parts = format.partition(m);
      if (parts.body case final body?) result.add(body);
      if (parts.format != null) addSlot(m.role);
    }
    addSlot(AuxiliaryPromptRole.system);
    return result;
  }
}
