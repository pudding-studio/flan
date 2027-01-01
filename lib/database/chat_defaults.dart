import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/chat/chat_room.dart';
import '../models/chat/model_preset.dart';

/// Only preferences travel between conversations. In particular, never store
/// message text, notes, drafts, card variables or branch links here.
class ChatDefaults {
  ChatDefaults._(this._characterId, this._name, this._saved);

  final int _characterId;
  final String _name;
  final Map<String, dynamic>? _saved;

  static const fields = [
    'selected_chat_prompt_id',
    'selected_condition_preset_id',
    'selected_persona_id',
    'selected_start_scenario_id',
    'selected_model_id',
    'model_preset',
    'show_images',
    'auto_pin_by_message_count',
  ];

  static String _encode(Map<String, Object?> room) =>
      jsonEncode({for (final key in fields) key: room[key]});

  static Future<void> remember(
    DatabaseExecutor db,
    Map<String, Object?> room,
  ) async {
    final settings = _encode(room);
    await db.update(
      'characters',
      {'last_chat_settings': settings},
      where: 'id=? AND last_chat_settings IS NOT ?',
      whereArgs: [room['character_id'], settings],
    );
  }

  /// Older databases only have the current settings of each room. Use the
  /// last user turn, skipping the history copied when a branch was created.
  static Future<void> backfill(DatabaseExecutor db) async {
    for (final prefix in ['', 'trash_']) {
      final rooms = await db.rawQuery('''
        SELECT r.character_id, ${fields.map((field) => 'r.$field').join(', ')}
        FROM ${prefix}characters c JOIN ${prefix}chat_rooms r ON r.id=(
          SELECT room.id FROM ${prefix}chat_rooms room
          JOIN ${prefix}chat_messages m ON m.chat_room_id=room.id
          WHERE room.character_id=c.id AND m.role='user'
            ${prefix.isEmpty ? '' : 'AND room.trash_id=c.trash_id AND m.trash_id=c.trash_id'}
            AND (room.branch_position IS NULL OR m.created_at >= room.created_at)
          ORDER BY m.created_at DESC, m.id DESC LIMIT 1
        )
        WHERE c.last_chat_settings IS NULL
      ''');
      if (rooms.isEmpty) continue;
      final batch = db.batch();
      for (final room in rooms) {
        batch.update(
          '${prefix}characters',
          {'last_chat_settings': _encode(room)},
          where: 'id=?',
          whereArgs: [room['character_id']],
        );
      }
      await batch.commit(noResult: true);
    }
  }

  static Map<String, dynamic>? _decode(Object? raw) {
    if (raw is! String) return null;
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic> &&
          fields.every(data.containsKey) &&
          data['model_preset'] is String &&
          data['show_images'] is int &&
          (data['selected_model_id'] == null ||
              data['selected_model_id'] is String) &&
          fields
              .where(
                (key) => key != 'selected_model_id' && key != 'model_preset',
              )
              .every((key) => data[key] == null || data[key] is int)) {
        return data;
      }
    } on FormatException {
      // A damaged preference in a backup must not prevent starting a chat.
    }
    return null;
  }

  static Future<ChatDefaults> read(DatabaseExecutor db, int characterId) async {
    final rows = await db.query(
      'characters',
      columns: ['name', 'last_chat_settings'],
      where: 'id=?',
      whereArgs: [characterId],
    );
    final row = rows.single;
    return ChatDefaults._(
      characterId,
      row['name'] as String,
      _decode(row['last_chat_settings']),
    );
  }

  // Missing items fall back to the first available option. A deliberately
  // unselected persona or opening stays unselected.
  int? _choice(String key, Iterable<int?> available, int? chosen) {
    final id = chosen ?? (_saved?[key] as int?);
    if (_saved != null && id == null) return null;
    return available.contains(id) ? id : available.firstOrNull;
  }

  int? persona(Iterable<int?> ids, {int? chosen}) =>
      _choice('selected_persona_id', ids, chosen);

  int? scenario(Iterable<int?> ids, {int? chosen}) =>
      _choice('selected_start_scenario_id', ids, chosen);

  Future<ChatRoom> prepare(
    DatabaseExecutor db, {
    required int defaultPinCount,
    int? personaId,
    int? scenarioId,
  }) async {
    final saved = _saved;
    final characterId = _characterId;
    final base = _name;
    final names =
        (await db.query(
          'chat_rooms',
          columns: ['name'],
          where: 'character_id=?',
          whereArgs: [characterId],
        )).map((row) => row['name']).toSet();
    var number = 1;
    while (names.contains('${base}_$number')) {
      number++;
    }

    final previousPrompt = saved?['selected_chat_prompt_id'] as int?;
    int? prompt;
    if (saved == null || previousPrompt != null) {
      prompt = Sqflite.firstIntValue(
        await db.rawQuery(
          'SELECT id FROM chat_prompts WHERE id=? OR is_selected=1 '
          'ORDER BY (id=?) DESC LIMIT 1',
          [previousPrompt ?? 0, previousPrompt ?? 0],
        ),
      );
    }
    int? preset = saved?['selected_condition_preset_id'] as int?;
    if (prompt == null || prompt != previousPrompt) {
      preset = null;
    } else if (preset != null) {
      preset = Sqflite.firstIntValue(
        await db.rawQuery(
          'SELECT id FROM prompt_condition_presets WHERE id=? AND chat_prompt_id=?',
          [preset, prompt],
        ),
      );
    }

    Future<Iterable<int>> available(String table) async {
      final ids = await db.query(
        table,
        columns: ['id'],
        where: 'character_id=?',
        whereArgs: [characterId],
        orderBy: '"order", id',
      );
      return ids.map((row) => row['id'] as int);
    }

    return ChatRoom(
      characterId: characterId,
      name: '${base}_$number',
      selectedChatPromptId: prompt,
      selectedConditionPresetId: preset,
      selectedPersonaId: persona(
        await available('personas'),
        chosen: personaId,
      ),
      selectedStartScenarioId: scenario(
        await available('start_scenarios'),
        chosen: scenarioId,
      ),
      selectedModelId: saved?['selected_model_id'] as String?,
      modelPreset:
          ModelPreset.fromString(saved?['model_preset'] as String?).name,
      autoPinByMessageCount:
          saved == null
              ? defaultPinCount
              : saved['auto_pin_by_message_count'] as int?,
      showImages: saved?['show_images'] != 0,
    );
  }
}
