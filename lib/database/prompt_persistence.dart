import 'package:sqflite/sqflite.dart';

import '../models/prompt/chat_prompt.dart';
import '../models/prompt/prompt_condition.dart';
import '../models/prompt/prompt_condition_preset.dart';
import '../models/prompt/prompt_item.dart';
import '../models/prompt/prompt_item_folder.dart';
import '../models/prompt/prompt_regex_rule.dart';

class PromptPersistence {
  final Database db;
  const PromptPersistence(this.db);

  Future<void> _clearChildren(Transaction txn, int id) async {
    await txn.delete(
      'prompt_condition_preset_values',
      where:
          'preset_id IN (SELECT id FROM prompt_condition_presets WHERE chat_prompt_id = ?)',
      whereArgs: [id],
    );
    await txn.delete(
      'prompt_condition_options',
      where:
          'condition_id IN (SELECT id FROM prompt_conditions WHERE chat_prompt_id = ?)',
      whereArgs: [id],
    );
    for (final table in [
      'prompt_condition_presets',
      'prompt_regex_rules',
      'prompt_items',
      'prompt_item_folders',
      'prompt_conditions',
    ]) {
      await txn.delete(table, where: 'chat_prompt_id = ?', whereArgs: [id]);
    }
  }

  Future<int> delete(int id, {bool allowDefault = false}) async {
    return db.transaction((txn) async {
      final rows = await txn.query(
        'chat_prompts',
        columns: ['is_default'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty || (!allowDefault && rows.single['is_default'] == 1)) {
        return 0;
      }
      await txn.update(
        'chat_rooms',
        {'selected_condition_preset_id': null},
        where:
            'selected_condition_preset_id IN (SELECT id FROM prompt_condition_presets WHERE chat_prompt_id = ?)',
        whereArgs: [id],
      );
      await txn.update(
        'chat_rooms',
        {'selected_chat_prompt_id': null, 'selected_condition_preset_id': null},
        where: 'selected_chat_prompt_id = ?',
        whereArgs: [id],
      );
      await _clearChildren(txn, id);
      return txn.delete('chat_prompts', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<int> save({
    required ChatPrompt prompt,
    required List<PromptCondition> conditions,
    required List<PromptConditionPreset> presets,
    required List<PromptItemFolder> folders,
    required List<PromptItem> standalone,
    required List<PromptRegexRule> rules,
  }) {
    return db.transaction((txn) async {
      final values = prompt.toMap()..remove('id');
      final int id;
      final previousPresets = <int>{};
      if (prompt.id == null) {
        id = await txn.insert('chat_prompts', values);
      } else {
        id = prompt.id!;
        for (final field in [
          'created_at',
          'is_selected',
          'is_default',
          'order',
        ]) {
          values.remove(field);
        }
        final changes = await txn.update(
          'chat_prompts',
          values,
          where: 'id = ?',
          whereArgs: [id],
        );
        if (changes != 1) throw StateError('Prompt no longer exists');
        final rows = await txn.query(
          'prompt_condition_presets',
          columns: ['id'],
          where: 'chat_prompt_id = ?',
          whereArgs: [id],
        );
        previousPresets.addAll(rows.map((row) => row['id'] as int));
        await _clearChildren(txn, id);
      }
      Future<int> insert(String table, Map<String, dynamic> row, {int? order}) {
        row.remove('id');
        if (row.containsKey('chat_prompt_id')) row['chat_prompt_id'] = id;
        if (order != null) row['order'] = order;
        return txn.insert(table, row);
      }

      final conditionIds = <int, int>{};
      for (final (index, condition) in conditions.indexed) {
        final conditionId = await insert(
          'prompt_conditions',
          condition.toMap(),
          order: index,
        );
        if (condition.id != null) conditionIds[condition.id!] = conditionId;
        for (final (i, option) in condition.options.indexed) {
          await insert(
            'prompt_condition_options',
            option.toMap()..['condition_id'] = conditionId,
            order: i,
          );
        }
      }

      // A room references the preset's permanent ID, even when the prompt
      // was chosen implicitly as the default.
      for (final (index, preset) in presets.indexed) {
        final row =
            preset.toMap()
              ..['chat_prompt_id'] = id
              ..['order'] = index;
        if (!previousPresets.remove(preset.id)) row.remove('id');
        final presetId = await txn.insert('prompt_condition_presets', row);
        for (final value in preset.values) {
          final conditionId = conditionIds[value.conditionId];
          if (conditionId == null) continue;
          await insert(
            'prompt_condition_preset_values',
            value.toMap()
              ..['preset_id'] = presetId
              ..['condition_id'] = conditionId,
          );
        }
      }
      for (final removed in previousPresets) {
        await txn.update(
          'chat_rooms',
          {'selected_condition_preset_id': null},
          where: 'selected_condition_preset_id = ?',
          whereArgs: [removed],
        );
      }

      Future<void> saveItem(PromptItem item, int? folder, {int? order}) async {
        await insert(
          'prompt_items',
          item.toMap()
            ..['folder_id'] = folder
            ..['condition_id'] = conditionIds[item.conditionId],
          order: order,
        );
      }

      for (final folder in folders) {
        final folderId = await insert('prompt_item_folders', folder.toMap());
        for (final (index, item) in folder.items.indexed) {
          await saveItem(item, folderId, order: index);
        }
      }
      for (final item in standalone) {
        await saveItem(item, null);
      }
      for (final (index, rule) in rules.indexed) {
        await insert('prompt_regex_rules', rule.toMap(), order: index);
      }
      return id;
    });
  }
}
