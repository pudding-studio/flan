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

  // Older versions only recorded edits by changing updated_at. SQLite's
  // date conversion ignores the sub-millisecond offset between the two
  // DateTime.now() calls used when creating the original prompt.
  static Future<void> markLegacyEdits(DatabaseExecutor db) async {
    await db.execute(
      'UPDATE chat_prompts SET customized_default_name = name '
      'WHERE is_default = 1 AND customized_default_name IS NULL '
      'AND julianday(updated_at) > julianday(created_at)',
    );
  }

  static Future<void> markEdited(Transaction txn, int id) async {
    // Keep the original name even if the user renames the template again.
    await txn.rawUpdate(
      'UPDATE chat_prompts SET customized_default_name = name '
      'WHERE id = ? AND is_default = 1 AND customized_default_name IS NULL',
      [id],
    );
  }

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

  Future<int> delete(int id) => db.transaction((txn) => _delete(txn, id));

  Future<int> _delete(
    Transaction txn,
    int id, {
    bool allowDefault = false,
  }) async {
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
  }

  Future<int> insertFromJson(ChatPrompt prompt, Map<String, dynamic> json) {
    if (prompt.id != null) throw ArgumentError('Expected a new prompt');
    return db.transaction((txn) => _writeJson(txn, prompt, json));
  }

  Future<int> _writeJson(
    Transaction txn,
    ChatPrompt prompt,
    Map<String, dynamic> json,
  ) {
    final grouped = json['folders'] != null || json['standaloneItems'] != null;
    return _write(
      txn,
      prompt: prompt,
      refreshingDefault: prompt.isDefault,
      conditions: prompt.conditionsFromJson(json),
      presets: prompt.conditionPresetsFromJson(json),
      folders: prompt.foldersFromJson(json),
      standalone: grouped ? prompt.standaloneItemsFromJson(json) : prompt.items,
      rules: prompt.regexRulesFromJson(json),
    );
  }

  /// Bundled prompts have no database IDs. Match by the stable name shared
  /// by all translations, preserving the user's IDs and language preference.
  Future<void> refreshDefaults(
    List<Map<String, dynamic>> assets, {
    bool resetEdits = false,
  }) async {
    if (assets.isEmpty) throw StateError('Missing default chat prompts');
    await db.transaction((txn) async {
      final old =
          (await txn.query(
            'chat_prompts',
            where: 'is_default = 1',
            orderBy: 'is_selected DESC, id',
          )).toList();
      final custom = await txn.query(
        'chat_prompts',
        columns: ['id'],
        where: 'is_selected = 1 AND is_default = 0',
        limit: 1,
      );
      int? chosen = custom.firstOrNull?['id'] as int?;
      int? firstId;
      for (final asset in assets) {
        final prompt = ChatPrompt.fromJson(asset);
        final index = old.indexWhere(
          (row) =>
              (row['customized_default_name'] ?? row['name']) == prompt.name,
        );
        final previous = index < 0 ? null : old.removeAt(index);
        final keep =
            !resetEdits && previous?['customized_default_name'] != null;
        final id =
            keep
                ? previous!['id'] as int
                : await _writeJson(
                  txn,
                  prompt.copyWith(
                    id: previous?['id'] as int?,
                    isDefault: true,
                    useEnglishPrompt:
                        previous == null
                            ? null
                            : previous['use_english_prompt'] == 1,
                  ),
                  asset,
                );
        firstId ??= id;
        if (previous?['is_selected'] == 1) chosen ??= id;
      }
      for (final retired in old) {
        final id = retired['id'] as int;
        if (retired['customized_default_name'] != null) {
          // A removed or renamed built-in is now a personal prompt.
          await txn.update(
            'chat_prompts',
            {'is_default': 0, 'customized_default_name': null},
            where: 'id = ?',
            whereArgs: [id],
          );
          if (retired['is_selected'] == 1) chosen ??= id;
        } else {
          await _delete(txn, id, allowDefault: true);
        }
      }
      await txn.rawUpdate('UPDATE chat_prompts SET is_selected = (id = ?)', [
        chosen ?? firstId,
      ]);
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
    return db.transaction(
      (txn) => _write(
        txn,
        prompt: prompt,
        conditions: conditions,
        presets: presets,
        folders: folders,
        standalone: standalone,
        rules: rules,
      ),
    );
  }

  Future<int> _write(
    Transaction txn, {
    bool refreshingDefault = false,
    required ChatPrompt prompt,
    required List<PromptCondition> conditions,
    required List<PromptConditionPreset> presets,
    required List<PromptItemFolder> folders,
    required List<PromptItem> standalone,
    required List<PromptRegexRule> rules,
  }) async {
    final values = prompt.toMap()..remove('id');
    final int id;
    final previousPresets = <int, Map<String, Object?>>{};
    if (prompt.id == null) {
      id = await txn.insert('chat_prompts', values);
    } else {
      id = prompt.id!;
      if (refreshingDefault) {
        values['customized_default_name'] = null;
      } else {
        await markEdited(txn, id);
      }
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
        columns: ['id', 'name', 'is_default', 'order'],
        where: 'chat_prompt_id = ?',
        whereArgs: [id],
      );
      for (final row in rows) {
        previousPresets[row['id'] as int] = row;
      }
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
      // A translated preset can have a different name after an app update.
      // Asset IDs belong to the source DB, never assign them directly.
      final previousId =
          refreshingDefault
              ? _matchPreset(previousPresets.values, preset, index)
              : preset.id;
      row.remove('id');
      if (previousPresets.remove(previousId) != null) {
        row['id'] = previousId;
      }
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
    for (final removed in previousPresets.keys) {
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
  }

  int? _matchPreset(
    Iterable<Map<String, Object?>> previous,
    PromptConditionPreset preset,
    int index,
  ) {
    int? byPosition;
    for (final old in previous) {
      if ((old['is_default'] == 1) != preset.isDefault) continue;
      if (old['name'] == preset.name) return old['id'] as int;
      if (old['order'] == index) byPosition = old['id'] as int;
    }
    return byPosition;
  }
}
