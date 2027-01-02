import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'prompt_persistence.dart';
import 'chat_defaults.dart';
import 'module_library.dart';
import 'trash_schema.dart';
import 'generation_destination.dart';
import 'risu_state.dart';
import '../utils/risu_script.dart';
import '../utils/character_image_storage.dart';
import '../models/character/character.dart';
import '../models/character/character_book_folder.dart';
import '../models/character/persona.dart';
import '../models/character/start_scenario.dart';
import '../models/character/cover_image.dart';
import '../models/prompt/chat_prompt.dart';
import '../models/prompt/prompt_item.dart';
import '../models/prompt/prompt_item_folder.dart';
import '../models/prompt/prompt_condition.dart';
import '../models/prompt/prompt_condition_option.dart';
import '../models/prompt/prompt_condition_preset.dart';
import '../models/prompt/prompt_condition_preset_value.dart';
import '../models/prompt/prompt_regex_rule.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/auxiliary_catalog.dart';
import '../models/prompt/auxiliary_history.dart';
import '../models/chat/chat_room.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/chat_log.dart';
import '../models/chat/request_usage.dart';
import '../models/chat/chat_message_metadata.dart';
import '../models/chat/agent_entry.dart';
import '../models/chat/auto_summary_settings.dart';
import '../models/chat/chat_room_summary.dart';
import '../models/chat/chat_summary.dart';
import '../models/community/community_post.dart';
import '../models/community/community_comment.dart';
import '../models/diary/diary_entry.dart';
import '../models/news/news_article.dart';
import '../utils/metadata_parser.dart';
import '../utils/log_redaction.dart';

class DatabaseHelper {
  static const schemaVersion = 77;
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('flan.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: schemaVersion,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  /// Adds [column] to [table] only if it doesn't already exist. Used by the
  /// defensive schema reconciliation step to repair fresh-install databases
  /// whose `_createDB` definition drifted behind the migration history — most
  /// notably the cover_images.path / cover_images.image_type drift that broke
  /// fresh web installs.
  Future<void> _ensureColumn(
    Database db,
    String table,
    String column,
    String columnDef,
  ) async {
    final info = await db.rawQuery("PRAGMA table_info('$table')");
    // PRAGMA returns unquoted identifiers, so strip any backticks the caller
    // supplied (reserved keywords like `order` need quoting in DDL).
    final normalized = column.replaceAll('`', '');
    final exists = info.any((row) => row['name'] == normalized);
    if (exists) return;
    await db.execute('ALTER TABLE "$table" ADD COLUMN $column $columnDef');
  }

  /// Full catalogue of every column ever added to an existing table via an
  /// ALTER TABLE migration. Must be kept in sync as new migrations are added.
  /// The defensive sweep below runs these once per upgrade to `v53` and
  /// thereafter — on fresh installs it's a no-op since `_createDB` already has
  /// every column; on broken databases it backfills missing ones.
  static const List<({String table, String column, String def})>
      _migratedColumns = [
    (table: 'chat_prompts', column: 'is_selected', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_prompts', column: 'role', def: "TEXT DEFAULT 'system'"),
    (table: 'chat_prompts', column: '`order`', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_prompts', column: 'description', def: 'TEXT'),
    (table: 'chat_prompts', column: 'supported_model', def: "TEXT NOT NULL DEFAULT 'ALL'"),
    (table: 'chat_prompts', column: 'parameters', def: 'TEXT'),
    (table: 'chat_prompts', column: 'is_default', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_prompts', column: 'customized_default_name', def: 'TEXT'),
    (table: 'chat_prompts', column: 'use_english_prompt', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'characters', column: 'sort_order', def: 'INTEGER'),
    (table: 'characters', column: 'nickname', def: 'TEXT'),
    (table: 'characters', column: 'community_name', def: 'TEXT'),
    (table: 'characters', column: 'community_mood', def: 'TEXT'),
    (table: 'characters', column: 'community_language', def: 'TEXT'),
    (table: 'characters', column: 'world_start_date', def: 'TEXT'),
    (table: 'character_books', column: 'secondary_keys', def: 'TEXT'),
    (table: 'character_books', column: 'category', def: "TEXT NOT NULL DEFAULT 'other'"),
    (table: 'character_books', column: 'one_line_description', def: 'TEXT'),
    (table: 'character_books', column: 'auto_summary_insert', def: 'INTEGER NOT NULL DEFAULT 1'),
    (table: 'prompt_items', column: 'name', def: 'TEXT'),
    (table: 'prompt_items', column: 'is_output_format', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'prompt_items', column: 'folder_id', def: 'INTEGER'),
    (table: 'prompt_items', column: 'enabled', def: 'INTEGER NOT NULL DEFAULT 1'),
    (table: 'prompt_items', column: 'chat_setting_mode', def: "TEXT DEFAULT 'basic'"),
    (table: 'prompt_items', column: 'include_start_position', def: 'INTEGER'),
    (table: 'prompt_items', column: 'chat_range_type', def: "TEXT DEFAULT 'recent'"),
    (table: 'prompt_items', column: 'recent_chat_count', def: 'INTEGER'),
    (table: 'prompt_items', column: 'chat_start_position', def: 'INTEGER'),
    (table: 'prompt_items', column: 'chat_end_position', def: 'INTEGER'),
    (table: 'prompt_items', column: 'enable_mode', def: "TEXT NOT NULL DEFAULT 'enabled'"),
    (table: 'prompt_items', column: 'condition_id', def: 'INTEGER'),
    (table: 'prompt_items', column: 'condition_value', def: 'TEXT'),
    (table: 'prompt_items', column: 'content_english', def: 'TEXT'),
    (table: 'chat_messages', column: 'token_count', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_messages', column: 'usage_metadata', def: 'TEXT'),
    (table: 'chat_messages', column: 'model_id', def: 'TEXT'),
    (table: 'chat_message_metadata', column: 'is_pinned', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_rooms', column: 'total_token_count', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_rooms', column: 'memo', def: "TEXT NOT NULL DEFAULT ''"),
    (table: 'chat_rooms', column: 'summary', def: "TEXT NOT NULL DEFAULT ''"),
    (table: 'chat_rooms', column: 'pin_mode', def: "TEXT NOT NULL DEFAULT 'auto'"),
    (table: 'chat_rooms', column: 'auto_pin_by_date', def: 'INTEGER NOT NULL DEFAULT 1'),
    (table: 'chat_rooms', column: 'auto_pin_by_location', def: 'INTEGER NOT NULL DEFAULT 1'),
    (table: 'chat_rooms', column: 'auto_pin_by_ai', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_rooms', column: 'auto_pin_by_message_count', def: 'INTEGER'),
    (table: 'chat_rooms', column: 'selected_condition_preset_id', def: 'INTEGER'),
    (table: 'chat_rooms', column: 'selected_model_id', def: 'TEXT'),
    (table: 'chat_rooms', column: 'model_preset', def: "TEXT NOT NULL DEFAULT 'primary'"),
    (table: 'chat_rooms', column: 'show_images', def: 'INTEGER NOT NULL DEFAULT 1'),
    (table: 'chat_logs', column: 'model_name', def: 'TEXT'),
    (table: 'auto_summary_settings', column: 'parameters', def: 'TEXT'),
    (table: 'auto_summary_settings', column: 'summary_prompt_items', def: 'TEXT'),
    (table: 'auto_summary_settings', column: 'use_sub_model', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'auto_summary_settings', column: 'is_agent_enabled', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'cover_images', column: 'path', def: 'TEXT'),
    (table: 'cover_images', column: 'image_type', def: "TEXT DEFAULT 'cover'"),
    (table: 'cover_images', column: 'character_book_id', def: 'INTEGER'),
    (table: 'community_posts', column: 'is_favorited', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'community_posts', column: 'favorite_used', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'characters', column: 'emotion_mode', def: "TEXT NOT NULL DEFAULT 'none'"),
    (table: 'characters', column: 'emotion_instructions', def: 'TEXT'),
    (table: 'characters', column: 'source_data', def: 'TEXT'),
    (table: 'character_books', column: 'source_data', def: 'TEXT'),
    (table: 'cover_images', column: 'source_data', def: 'TEXT'),
    (table: 'chat_prompts', column: 'source_data', def: 'TEXT'),
    (table: 'prompt_items', column: 'source_data', def: 'TEXT'),
    (table: 'chat_messages', column: 'source_data', def: 'TEXT'),
    (table: 'chat_rooms', column: 'source_data', def: 'TEXT'),
    (table: 'characters', column: 'risu_display', def: 'TEXT'),
    (table: 'characters', column: 'last_chat_settings', def: 'TEXT'),
    (table: 'chat_messages', column: 'emotion', def: 'TEXT'),
    (table: 'chat_messages', column: 'versions', def: 'TEXT'),
    (table: 'chat_rooms', column: 'risu_vars', def: 'TEXT'),
    (table: 'chat_messages', column: 'risu_vars', def: 'TEXT'),
    (table: 'chat_messages', column: 'version_index', def: 'INTEGER NOT NULL DEFAULT 0'),
    (table: 'chat_message_metadata', column: 'agent_summarized', def: 'INTEGER NOT NULL DEFAULT 0'),
  ];

  Future<void> _createDB(Database db, int version) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const intType = 'INTEGER NOT NULL';
    const textType = 'TEXT NOT NULL';
    const textTypeNullable = 'TEXT';
    const boolType = 'INTEGER NOT NULL DEFAULT 0';

    await db.execute('''
      CREATE TABLE characters (
        source_data TEXT,
        id $idType,
        name $textType,
        nickname $textTypeNullable,
        creator_notes $textTypeNullable,
        tags $textTypeNullable,
        description $textTypeNullable,
        selected_cover_image_id $textTypeNullable,
        created_at $textType,
        updated_at $textType,
        is_draft $boolType,
        sort_order INTEGER,
        community_name $textTypeNullable,
        community_mood $textTypeNullable,
        community_language $textTypeNullable,
        world_start_date $textTypeNullable,
        emotion_mode TEXT NOT NULL DEFAULT 'none',
        emotion_instructions $textTypeNullable,
        risu_display $textTypeNullable,
        last_chat_settings $textTypeNullable
      )
    ''');

    // 캐릭터 북 폴더 테이블
    await db.execute('''
      CREATE TABLE character_book_folders (
        id $idType,
        character_id $intType,
        name $textType,
        `order` $intType,
        is_expanded $boolType,
        FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE
      )
    ''');

    // 캐릭터 북 테이블
    await db.execute('''
      CREATE TABLE character_books (
        source_data TEXT,
        id $idType,
        character_id $intType,
        folder_id INTEGER,
        name $textType,
        `order` $intType,
        is_expanded $boolType,
        enabled $textType,
        keys $textTypeNullable,
        key_condition $textType,
        secondary_keys $textTypeNullable,
        insertion_order $intType,
        content $textTypeNullable,
        category TEXT NOT NULL DEFAULT 'other',
        one_line_description TEXT,
        auto_summary_insert INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE,
        FOREIGN KEY (folder_id) REFERENCES character_book_folders (id) ON DELETE CASCADE
      )
    ''');

    // 페르소나 테이블
    await db.execute('''
      CREATE TABLE personas (
        id $idType,
        character_id $intType,
        name $textType,
        `order` $intType,
        is_expanded $boolType,
        content $textTypeNullable,
        FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE
      )
    ''');

    // 시작설정 테이블
    await db.execute('''
      CREATE TABLE start_scenarios (
        id $idType,
        character_id $intType,
        name $textType,
        `order` $intType,
        is_expanded $boolType,
        start_setting $textTypeNullable,
        start_message $textTypeNullable,
        FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE
      )
    ''');

    // 표지 이미지 테이블
    await db.execute('''
      CREATE TABLE cover_images (
        source_data TEXT,
        id $idType,
        character_id $intType,
        name $textType,
        `order` $intType,
        is_expanded $boolType,
        image_data BLOB,
        path TEXT,
        image_type TEXT DEFAULT 'cover',
        character_book_id INTEGER,
        FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE,
        FOREIGN KEY (character_book_id) REFERENCES character_books (id) ON DELETE CASCADE
      )
    ''');

    // 인덱스 생성 (성능 향상)
    await db.execute('''
      CREATE INDEX idx_character_id_character_book_folders
      ON character_book_folders (character_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_character_id_character_books
      ON character_books (character_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_folder_id_character_books
      ON character_books (folder_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_character_id_personas
      ON personas (character_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_character_id_start_scenarios
      ON start_scenarios (character_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_character_id_cover_images
      ON cover_images (character_id)
    ''');

    // 채팅 프롬프트 테이블
    await db.execute('''
      CREATE TABLE chat_prompts (
        source_data TEXT,
        id $idType,
        name $textType,
        description $textTypeNullable,
        supported_model $textType DEFAULT 'ALL',
        parameters $textTypeNullable,
        is_selected $boolType,
        is_default $boolType,
        customized_default_name TEXT,
        role TEXT DEFAULT 'system',
        use_english_prompt $boolType,
        `order` $intType DEFAULT 0,
        created_at $textType,
        updated_at $textType
      )
    ''');

    // 프롬프트 아이템 폴더 테이블
    await db.execute('''
      CREATE TABLE prompt_item_folders (
        id $idType,
        chat_prompt_id $intType,
        name $textType,
        `order` $intType DEFAULT 0,
        is_expanded $boolType DEFAULT 1,
        FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
      )
    ''');

    // 프롬프트 항목 테이블
    await db.execute('''
      CREATE TABLE prompt_items (
        source_data TEXT,
        id $idType,
        chat_prompt_id $intType,
        folder_id INTEGER,
        role $textType DEFAULT 'system',
        is_output_format INTEGER NOT NULL DEFAULT 0,
        content $textTypeNullable,
        content_english $textTypeNullable,
        name $textTypeNullable,
        `order` $intType DEFAULT 0,
        enabled $intType DEFAULT 1,
        chat_setting_mode $textType DEFAULT 'basic',
        include_start_position INTEGER,
        chat_range_type $textType DEFAULT 'recent',
        recent_chat_count INTEGER,
        chat_start_position INTEGER,
        chat_end_position INTEGER,
        enable_mode $textType DEFAULT 'enabled',
        condition_id INTEGER,
        condition_value $textTypeNullable,
        FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE,
        FOREIGN KEY (folder_id) REFERENCES prompt_item_folders (id) ON DELETE CASCADE
      )
    ''');

    // 프롬프트 아이템 폴더 인덱스
    await db.execute('''
      CREATE INDEX idx_chat_prompt_id_prompt_item_folders
      ON prompt_item_folders (chat_prompt_id)
    ''');

    // 프롬프트 아이템 인덱스
    await db.execute('''
      CREATE INDEX idx_chat_prompt_id_prompt_items
      ON prompt_items (chat_prompt_id)
    ''');

    await db.execute('''
      CREATE INDEX idx_folder_id_prompt_items
      ON prompt_items (folder_id)
    ''');

    // 프롬프트 정규식 규칙 테이블
    await db.execute('''
      CREATE TABLE prompt_regex_rules (
        id $idType,
        chat_prompt_id $intType,
        name $textType,
        target $textType DEFAULT 'disabled',
        pattern $textTypeNullable,
        replacement $textTypeNullable,
        `order` $intType DEFAULT 0,
        FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_chat_prompt_id_prompt_regex_rules
      ON prompt_regex_rules (chat_prompt_id)
    ''');

    // 프롬프트 조건 테이블
    await db.execute('''
      CREATE TABLE prompt_conditions (
        id $idType,
        chat_prompt_id $intType,
        name $textType DEFAULT '',
        type $textType DEFAULT 'toggle',
        variable_name $textTypeNullable,
        `order` $intType DEFAULT 0,
        FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_chat_prompt_id_prompt_conditions
      ON prompt_conditions (chat_prompt_id)
    ''');

    // 프롬프트 조건 옵션 테이블
    await db.execute('''
      CREATE TABLE prompt_condition_options (
        id $idType,
        condition_id $intType,
        name $textType DEFAULT '',
        `order` $intType DEFAULT 0,
        FOREIGN KEY (condition_id) REFERENCES prompt_conditions (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_condition_id_prompt_condition_options
      ON prompt_condition_options (condition_id)
    ''');

    // 프롬프트 조건 프리셋 테이블
    await db.execute('''
      CREATE TABLE prompt_condition_presets (
        id $idType,
        chat_prompt_id $intType,
        name $textType DEFAULT '기본',
        is_default $boolType,
        `order` $intType DEFAULT 0,
        FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_chat_prompt_id_prompt_condition_presets
      ON prompt_condition_presets (chat_prompt_id)
    ''');

    // 프롬프트 조건 프리셋 값 테이블
    await db.execute('''
      CREATE TABLE prompt_condition_preset_values (
        id $idType,
        preset_id $intType,
        condition_id $intType,
        value $textType DEFAULT '',
        custom_value $textTypeNullable,
        FOREIGN KEY (preset_id) REFERENCES prompt_condition_presets (id) ON DELETE CASCADE,
        FOREIGN KEY (condition_id) REFERENCES prompt_conditions (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_preset_id_prompt_condition_preset_values
      ON prompt_condition_preset_values (preset_id)
    ''');

    // 채팅방 테이블
    await db.execute('''
      CREATE TABLE chat_rooms (
        module_ids TEXT,
        source_data TEXT,
        id $idType,
        branch_parent_id INTEGER,
        branch_message_id INTEGER,
        branch_position INTEGER,
        chat_draft TEXT,
        risu_vars TEXT,
        community_draft TEXT,
        character_id $intType,
        name $textType,
        selected_chat_prompt_id INTEGER,
        selected_persona_id INTEGER,
        selected_start_scenario_id INTEGER,
        total_token_count INTEGER NOT NULL DEFAULT 0,
        memo TEXT NOT NULL DEFAULT '',
        summary TEXT NOT NULL DEFAULT '',
        pin_mode TEXT NOT NULL DEFAULT 'auto',
        auto_pin_by_date INTEGER NOT NULL DEFAULT 1,
        auto_pin_by_location INTEGER NOT NULL DEFAULT 1,
        auto_pin_by_ai INTEGER NOT NULL DEFAULT 0,
        auto_pin_by_message_count INTEGER,
        selected_condition_preset_id INTEGER,
        selected_model_id TEXT,
        model_preset TEXT NOT NULL DEFAULT 'primary',
        show_images INTEGER NOT NULL DEFAULT 1,
        created_at $textType,
        updated_at $textType,
        FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE,
        FOREIGN KEY (selected_chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE SET NULL,
        FOREIGN KEY (selected_persona_id) REFERENCES personas (id) ON DELETE SET NULL,
        FOREIGN KEY (selected_start_scenario_id) REFERENCES start_scenarios (id) ON DELETE SET NULL
      )
    ''');

    // 채팅 메시지 테이블
    await db.execute('''
      CREATE TABLE chat_messages (
        source_data TEXT,
        id $idType,
        chat_room_id $intType,
        role $textType,
        content $textType,
        token_count INTEGER NOT NULL DEFAULT 0,
        created_at $textType,
        edited_at $textTypeNullable,
        usage_metadata $textTypeNullable,
        model_id $textTypeNullable,
        emotion $textTypeNullable,
        versions $textTypeNullable,
        version_index INTEGER NOT NULL DEFAULT 0,
        risu_vars TEXT,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
      )
    ''');

    // 인덱스 생성
    await db.execute('''
      CREATE INDEX idx_character_id_chat_rooms
      ON chat_rooms (character_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_chat_room_id_messages
      ON chat_messages (chat_room_id)
    ''');

    // 채팅 로그 테이블
    await db.execute('''
      CREATE TABLE chat_logs (
        id $idType,
        timestamp $textType,
        type $textType,
        request $textType,
        response $textType,
        chat_room_id INTEGER,
        character_id INTEGER,
        model_name TEXT,
        request_ok INTEGER,
        elapsed_ms INTEGER,
        input_tokens INTEGER,
        output_tokens INTEGER,
        estimated_cost REAL,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE,
        FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE
      )
    ''');

    // 인덱스 생성
    await db.execute('''
      CREATE INDEX idx_timestamp_chat_logs
      ON chat_logs (timestamp DESC)
    ''');

    // 채팅 메시지 메타데이터 테이블
    await db.execute('''
      CREATE TABLE chat_message_metadata (
        id $idType,
        chat_message_id $intType,
        chat_room_id $intType,
        location $textTypeNullable,
        date $textTypeNullable,
        time $textTypeNullable,
        is_pinned $boolType,
        agent_summarized $boolType,
        created_at $textType,
        FOREIGN KEY (chat_message_id) REFERENCES chat_messages (id) ON DELETE CASCADE,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_chat_message_id_metadata
      ON chat_message_metadata (chat_message_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_chat_room_id_metadata
      ON chat_message_metadata (chat_room_id)
    ''');

    // Auto summary settings table
    await db.execute('''
      CREATE TABLE auto_summary_settings (
        id $idType,
        chat_room_id $intType,
        is_enabled $boolType DEFAULT 1,
        is_agent_enabled $boolType DEFAULT 1,
        use_sub_model $boolType DEFAULT 0,
        summary_model $textType DEFAULT 'gemini-2.0-flash-exp',
        token_threshold INTEGER NOT NULL DEFAULT 5000,
        summary_prompt $textType,
        parameters $textTypeNullable,
        summary_prompt_items $textTypeNullable,
        created_at $textType,
        updated_at $textType,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_chat_room_id_auto_summary_settings
      ON auto_summary_settings (chat_room_id)
    ''');

    // Chat summaries table
    await db.execute('''
      CREATE TABLE chat_summaries (
        id $idType,
        chat_room_id $intType,
        start_pin_message_id $intType,
        end_pin_message_id $intType,
        summary_content $textType,
        token_count INTEGER NOT NULL DEFAULT 0,
        created_at $textType,
        updated_at $textType,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE,
        FOREIGN KEY (start_pin_message_id) REFERENCES chat_messages (id) ON DELETE CASCADE,
        FOREIGN KEY (end_pin_message_id) REFERENCES chat_messages (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_chat_room_id_chat_summaries
      ON chat_summaries (chat_room_id)
    ''');

    await db.execute('''
      CREATE INDEX idx_start_pin_message_id_chat_summaries
      ON chat_summaries (start_pin_message_id)
    ''');

    await db.execute('''
      CREATE INDEX idx_end_pin_message_id_chat_summaries
      ON chat_summaries (end_pin_message_id)
    ''');

    // Agent entries table
    await db.execute('''
      CREATE TABLE agent_entries (
        id $idType,
        chat_room_id $intType,
        entry_type $textType,
        name $textType,
        data $textType,
        is_active $boolType DEFAULT 1,
        related_names $textTypeNullable,
        created_at $textType,
        updated_at $textType,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_agent_entries_chat_room
      ON agent_entries (chat_room_id)
    ''');

    await db.execute('''
      CREATE INDEX idx_agent_entries_type
      ON agent_entries (chat_room_id, entry_type)
    ''');

    await db.execute('''
      CREATE INDEX idx_agent_entries_active
      ON agent_entries (chat_room_id, is_active)
    ''');

    // Community tables
    await db.execute('''
      CREATE TABLE community_posts (
        id $idType,
        community_draft TEXT,
        chat_room_id $intType,
        author $textType,
        title $textType,
        time $textType,
        content $textType,
        created_at $textType,
        is_favorited $boolType,
        favorite_used $boolType,
        favorite_used_at TEXT,
        favorited_at TEXT,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_chat_room_id_community_posts
      ON community_posts (chat_room_id)
    ''');

    await db.execute('''
      CREATE TABLE community_comments (
        id $idType,
        created_at TEXT,
        post_id $intType,
        author $textType,
        time $textType,
        content $textType,
        FOREIGN KEY (post_id) REFERENCES community_posts (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_post_id_community_comments
      ON community_comments (post_id)
    ''');

    // Diary tables
    await db.execute('''
      CREATE TABLE diary_entries (
        id $idType,
        chat_room_id $intType,
        author $textType,
        title $textType,
        content $textType,
        date $textType,
        created_at $textType,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_diary_entries_chat_room_date
      ON diary_entries (chat_room_id, date)
    ''');

    // News tables
    await db.execute('''
      CREATE TABLE news_articles (
        id $idType,
        chat_room_id $intType,
        topic $textType,
        tone $textType,
        author $textType,
        title $textType,
        time $textType,
        content $textType,
        created_at $textType,
        agent_entry_id INTEGER,
        FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE,
        FOREIGN KEY (agent_entry_id) REFERENCES agent_entries (id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_news_articles_chat_room
      ON news_articles (chat_room_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_news_articles_agent_entry
      ON news_articles (agent_entry_id)
    ''');

    // Auxiliary prompts. One row per prompt_key; seeded
    // lazily from bundled text assets on first read.
    await db.execute('''
      CREATE TABLE auxiliary_prompts (
        id $idType,
        prompt_key TEXT NOT NULL UNIQUE,
        content_native TEXT NOT NULL DEFAULT '',
        content_english TEXT NOT NULL DEFAULT '',
        use_english INTEGER NOT NULL DEFAULT 0,
        updated_at $textType,
        role TEXT NOT NULL DEFAULT 'system',
        additional_messages TEXT NOT NULL DEFAULT '[]',
        is_output_format INTEGER NOT NULL DEFAULT 0,
        shared_prompt TEXT,
        catalog TEXT NOT NULL DEFAULT '{}',
        generation TEXT NOT NULL DEFAULT '{}',
        revisions TEXT NOT NULL DEFAULT '{}'
      )
    ''');
    await _createSharedPrompts(db);
    await ModuleLibrary.create(db);
    await TrashSchema.create(db);
  }

  Future<void> _createSharedPrompts(Database db) => db.execute('''
    CREATE TABLE IF NOT EXISTS shared_prompts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL COLLATE NOCASE UNIQUE,
      messages TEXT NOT NULL
    )
  ''');

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const intType = 'INTEGER NOT NULL';
    const textType = 'TEXT NOT NULL';
    const textTypeNullable = 'TEXT';

    const boolType = 'INTEGER NOT NULL DEFAULT 0';

    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE chat_prompts (
          id $idType,
          name $textType,
          content $textType,
          is_selected $boolType,
          created_at $textType,
          updated_at $textType
        )
      ''');
    }

    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE chat_rooms (
          id $idType,
          character_id $intType,
          name $textType,
          selected_chat_prompt_id INTEGER,
          selected_persona_id INTEGER,
          selected_start_scenario_id INTEGER,
          created_at $textType,
          updated_at $textType,
          FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE,
          FOREIGN KEY (selected_chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE SET NULL,
          FOREIGN KEY (selected_persona_id) REFERENCES personas (id) ON DELETE SET NULL,
          FOREIGN KEY (selected_start_scenario_id) REFERENCES start_scenarios (id) ON DELETE SET NULL
        )
      ''');

      await db.execute('''
        CREATE TABLE chat_messages (
          id $idType,
          chat_room_id $intType,
          role $textType,
          content $textType,
          created_at $textType,
          edited_at $textTypeNullable,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        CREATE INDEX idx_character_id_chat_rooms
        ON chat_rooms (character_id)
      ''');

      await db.execute('''
        CREATE INDEX idx_chat_room_id_messages
        ON chat_messages (chat_room_id)
      ''');
    }

    if (oldVersion < 4) {
      await db.execute('''
        ALTER TABLE chat_prompts ADD COLUMN is_selected INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 5) {
      await db.execute('''
        ALTER TABLE characters ADD COLUMN sort_order INTEGER
      ''');
    }

    if (oldVersion < 6) {
      await db.execute('''
        ALTER TABLE chat_prompts ADD COLUMN role TEXT DEFAULT 'system'
      ''');
      await db.execute('''
        ALTER TABLE chat_prompts ADD COLUMN `order` INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 7) {
      // 기존 chat_prompts 데이터를 임시 테이블로 백업
      await db.execute('''
        CREATE TABLE chat_prompts_backup (
          id INTEGER,
          name TEXT,
          content TEXT,
          role TEXT,
          is_selected INTEGER,
          `order` INTEGER,
          created_at TEXT,
          updated_at TEXT
        )
      ''');

      await db.execute('''
        INSERT INTO chat_prompts_backup
        SELECT id, name, content, role, is_selected, `order`, created_at, updated_at
        FROM chat_prompts
      ''');

      // 기존 chat_prompts 테이블 삭제
      await db.execute('DROP TABLE chat_prompts');

      // 새로운 chat_prompts 테이블 생성
      await db.execute('''
        CREATE TABLE chat_prompts (
          id $idType,
          name $textType,
          is_selected $boolType,
          `order` $intType DEFAULT 0,
          created_at $textType,
          updated_at $textType
        )
      ''');

      // prompt_items 테이블 생성
      await db.execute('''
        CREATE TABLE prompt_items (
          id $idType,
          chat_prompt_id $intType,
          role $textType DEFAULT 'system',
          content $textTypeNullable,
          `order` $intType DEFAULT 0,
          FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
        )
      ''');

      // 백업 데이터를 새 구조로 마이그레이션
      await db.execute('''
        INSERT INTO chat_prompts (id, name, is_selected, `order`, created_at, updated_at)
        SELECT id, name, is_selected, `order`, created_at, updated_at
        FROM chat_prompts_backup
      ''');

      // 각 chat_prompt에 대해 prompt_item 생성
      await db.execute('''
        INSERT INTO prompt_items (chat_prompt_id, role, content, `order`)
        SELECT id, role, content, 0
        FROM chat_prompts_backup
        WHERE content IS NOT NULL AND content != ''
      ''');

      // 백업 테이블 삭제
      await db.execute('DROP TABLE chat_prompts_backup');
    }

    if (oldVersion < 8) {
      // chat_prompts 테이블에 새 컬럼 추가
      await db.execute('''
        ALTER TABLE chat_prompts ADD COLUMN description $textTypeNullable
      ''');

      await db.execute('''
        ALTER TABLE chat_prompts ADD COLUMN supported_model $textType DEFAULT 'ALL'
      ''');

      await db.execute('''
        ALTER TABLE chat_prompts ADD COLUMN parameters $textTypeNullable
      ''');
    }

    if (oldVersion < 9) {
      await db.execute('''
        ALTER TABLE prompt_items ADD COLUMN name $textTypeNullable
      ''');
    }

    if (oldVersion < 10) {
      await db.execute('''
        CREATE TABLE chat_logs (
          id $idType,
          timestamp $textType,
          type $textType,
          request $textType,
          response $textType,
          chat_room_id INTEGER,
          character_id INTEGER,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE,
          FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        CREATE INDEX idx_timestamp_chat_logs
        ON chat_logs (timestamp DESC)
      ''');
    }

    if (oldVersion < 11) {
      // image_path 컬럼을 image_data BLOB로 변경
      await db.execute('ALTER TABLE cover_images RENAME TO cover_images_old');

      await db.execute('''
        CREATE TABLE cover_images (
          id $idType,
          character_id $intType,
          name $textType,
          `order` $intType,
          is_expanded $boolType,
          image_data BLOB,
          FOREIGN KEY (character_id) REFERENCES characters (id) ON DELETE CASCADE
        )
      ''');

      // 기존 데이터는 image_path가 있었으므로 삭제 (바이너리로 재저장 필요)
      await db.execute('DROP TABLE cover_images_old');
    }

    if (oldVersion < 12) {
      // summary 컬럼을 creator_notes로 변경
      await db.execute('ALTER TABLE characters RENAME COLUMN summary TO creator_notes');
    }

    if (oldVersion < 13) {
      // world_setting 컬럼을 description으로 변경
      await db.execute('ALTER TABLE characters RENAME COLUMN world_setting TO description');
    }

    if (oldVersion < 14) {
      // keywords 컬럼을 tags로 변경
      await db.execute('ALTER TABLE characters RENAME COLUMN keywords TO tags');
    }

    if (oldVersion < 15) {
      // lorebooks 테이블의 컬럼명 변경 (테이블명은 아직 lorebooks)
      await db.execute('ALTER TABLE lorebooks RENAME COLUMN activation_condition TO enabled');
      await db.execute('ALTER TABLE lorebooks RENAME COLUMN activation_keys TO keys');
    }

    if (oldVersion < 16) {
      // lorebook_folders -> character_book_folders 테이블명 변경
      await db.execute('ALTER TABLE lorebook_folders RENAME TO character_book_folders');

      // lorebooks -> character_books 테이블명 변경 및 컬럼명 변경
      await db.execute('ALTER TABLE lorebooks RENAME TO character_books');
      await db.execute('ALTER TABLE character_books RENAME COLUMN deployment_order TO insertion_order');

      // 인덱스 재생성
      await db.execute('DROP INDEX IF EXISTS idx_character_id_lorebook_folders');
      await db.execute('DROP INDEX IF EXISTS idx_character_id_lorebooks');
      await db.execute('DROP INDEX IF EXISTS idx_folder_id_lorebooks');

      await db.execute('''
        CREATE INDEX idx_character_id_character_book_folders
        ON character_book_folders (character_id)
      ''');
      await db.execute('''
        CREATE INDEX idx_character_id_character_books
        ON character_books (character_id)
      ''');
      await db.execute('''
        CREATE INDEX idx_folder_id_character_books
        ON character_books (folder_id)
      ''');
    }

    if (oldVersion < 17) {
      // 프롬프트 아이템 폴더 테이블 생성
      await db.execute('''
        CREATE TABLE prompt_item_folders (
          id $idType,
          chat_prompt_id $intType,
          name $textType,
          `order` $intType DEFAULT 0,
          is_expanded $boolType DEFAULT 1,
          FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
        )
      ''');

      // prompt_items 테이블에 folder_id 컬럼 추가
      await db.execute('''
        ALTER TABLE prompt_items ADD COLUMN folder_id INTEGER REFERENCES prompt_item_folders (id) ON DELETE CASCADE
      ''');

      // 인덱스 생성
      await db.execute('''
        CREATE INDEX idx_chat_prompt_id_prompt_item_folders
        ON prompt_item_folders (chat_prompt_id)
      ''');

      await db.execute('''
        CREATE INDEX idx_chat_prompt_id_prompt_items
        ON prompt_items (chat_prompt_id)
      ''');

      await db.execute('''
        CREATE INDEX idx_folder_id_prompt_items
        ON prompt_items (folder_id)
      ''');
    }

    if (oldVersion < 18) {
      // chat_messages 테이블에 token_count 컬럼 추가
      await db.execute('''
        ALTER TABLE chat_messages ADD COLUMN token_count INTEGER NOT NULL DEFAULT 0
      ''');

      // chat_rooms 테이블에 total_token_count 컬럼 추가
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN total_token_count INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 19) {
      final columns = await db.rawQuery('PRAGMA table_info(prompt_items)');
      final columnNames = columns.map((c) => c['name'] as String).toSet();

      final textType = 'TEXT NOT NULL';

      if (!columnNames.contains('chat_setting_mode')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN chat_setting_mode $textType DEFAULT 'basic'
        ''');
      }
      if (!columnNames.contains('include_start_position')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN include_start_position INTEGER
        ''');
      }
      if (!columnNames.contains('chat_range_type')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN chat_range_type $textType DEFAULT 'recent'
        ''');
      }
      if (!columnNames.contains('recent_chat_count')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN recent_chat_count INTEGER
        ''');
      }
      if (!columnNames.contains('chat_start_position')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN chat_start_position INTEGER
        ''');
      }
      if (!columnNames.contains('chat_end_position')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN chat_end_position INTEGER
        ''');
      }
    }

    if (oldVersion < 20) {
      // chat_messages 테이블에 usage_metadata 컬럼 추가
      await db.execute('''
        ALTER TABLE chat_messages ADD COLUMN usage_metadata TEXT
      ''');
    }

    if (oldVersion < 21) {
      await db.execute('''
        CREATE TABLE chat_message_metadata (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          chat_message_id INTEGER NOT NULL,
          chat_room_id INTEGER NOT NULL,
          location TEXT,
          date TEXT,
          time TEXT,
          created_at TEXT NOT NULL,
          FOREIGN KEY (chat_message_id) REFERENCES chat_messages (id) ON DELETE CASCADE,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        CREATE INDEX idx_chat_message_id_metadata
        ON chat_message_metadata (chat_message_id)
      ''');
      await db.execute('''
        CREATE INDEX idx_chat_room_id_metadata
        ON chat_message_metadata (chat_room_id)
      ''');
    }

    if (oldVersion < 22) {
      await db.execute('''
        ALTER TABLE chat_messages ADD COLUMN model_id TEXT
      ''');
    }

    if (oldVersion < 23) {
      await db.execute('''
        ALTER TABLE chat_message_metadata ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 24) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN memo TEXT NOT NULL DEFAULT ''
      ''');
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN summary TEXT NOT NULL DEFAULT ''
      ''');
    }

    if (oldVersion < 25) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN pin_mode TEXT NOT NULL DEFAULT 'auto'
      ''');
    }

    if (oldVersion < 26) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN auto_pin_by_date INTEGER NOT NULL DEFAULT 1
      ''');
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN auto_pin_by_location INTEGER NOT NULL DEFAULT 1
      ''');
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN auto_pin_by_ai INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 27) {
      await db.execute('''
        CREATE TABLE auto_summary_settings (
          id $idType,
          chat_room_id $intType,
          is_enabled $boolType DEFAULT 1,
          summary_model $textType DEFAULT 'gemini-2.0-flash-exp',
          token_threshold INTEGER NOT NULL DEFAULT 5000,
          summary_prompt $textType,
          created_at $textType,
          updated_at $textType,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        CREATE INDEX idx_chat_room_id_auto_summary_settings
        ON auto_summary_settings (chat_room_id)
      ''');

      await db.execute('''
        CREATE TABLE chat_summaries (
          id $idType,
          chat_room_id $intType,
          start_pin_message_id $intType,
          end_pin_message_id $intType,
          summary_content $textType,
          token_count INTEGER NOT NULL DEFAULT 0,
          created_at $textType,
          updated_at $textType,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE,
          FOREIGN KEY (start_pin_message_id) REFERENCES chat_messages (id) ON DELETE CASCADE,
          FOREIGN KEY (end_pin_message_id) REFERENCES chat_messages (id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        CREATE INDEX idx_chat_room_id_chat_summaries
        ON chat_summaries (chat_room_id)
      ''');

      await db.execute('''
        CREATE INDEX idx_start_pin_message_id_chat_summaries
        ON chat_summaries (start_pin_message_id)
      ''');

      await db.execute('''
        CREATE INDEX idx_end_pin_message_id_chat_summaries
        ON chat_summaries (end_pin_message_id)
      ''');
    }

    if (oldVersion < 28) {
      await db.execute('''
        ALTER TABLE auto_summary_settings ADD COLUMN parameters TEXT
      ''');
      await db.execute('''
        ALTER TABLE auto_summary_settings ADD COLUMN summary_prompt_items TEXT
      ''');
    }

    if (oldVersion < 29) {
      await db.execute('''
        ALTER TABLE chat_prompts ADD COLUMN is_default INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 30) {
      await db.execute('''
        CREATE TABLE prompt_regex_rules (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          chat_prompt_id INTEGER NOT NULL,
          name TEXT NOT NULL,
          target TEXT NOT NULL DEFAULT 'disabled',
          pattern TEXT,
          replacement TEXT,
          `order` INTEGER NOT NULL DEFAULT 0,
          FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_chat_prompt_id_prompt_regex_rules
        ON prompt_regex_rules (chat_prompt_id)
      ''');
    }

    if (oldVersion < 31) {
      await db.execute('''
        ALTER TABLE character_books ADD COLUMN secondary_keys TEXT
      ''');
    }

    if (oldVersion < 32) {
      await db.execute('''
        ALTER TABLE characters ADD COLUMN nickname TEXT
      ''');
    }

    if (oldVersion < 33) {
      final columns = await db.rawQuery('PRAGMA table_info(prompt_items)');
      final columnNames = columns.map((c) => c['name'] as String).toSet();

      if (!columnNames.contains('enabled')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN enabled INTEGER NOT NULL DEFAULT 1
        ''');
      }
    }

    if (oldVersion < 34) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN auto_pin_by_message_count INTEGER
      ''');
    }

    if (oldVersion < 35) {
      await db.execute('''
        CREATE TABLE prompt_conditions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          chat_prompt_id INTEGER NOT NULL,
          name TEXT NOT NULL DEFAULT '',
          type TEXT NOT NULL DEFAULT 'toggle',
          variable_name TEXT,
          `order` INTEGER NOT NULL DEFAULT 0,
          FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_chat_prompt_id_prompt_conditions
        ON prompt_conditions (chat_prompt_id)
      ''');
      await db.execute('''
        CREATE TABLE prompt_condition_options (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          condition_id INTEGER NOT NULL,
          name TEXT NOT NULL DEFAULT '',
          `order` INTEGER NOT NULL DEFAULT 0,
          FOREIGN KEY (condition_id) REFERENCES prompt_conditions (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_condition_id_prompt_condition_options
        ON prompt_condition_options (condition_id)
      ''');
    }

    if (oldVersion < 36) {
      final columns = await db.rawQuery('PRAGMA table_info(prompt_items)');
      final columnNames = columns.map((c) => c['name'] as String).toSet();

      if (!columnNames.contains('enable_mode')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN enable_mode TEXT NOT NULL DEFAULT 'enabled'
        ''');
        // Migrate existing enabled=0 to enable_mode='disabled'
        await db.execute('''
          UPDATE prompt_items SET enable_mode = 'disabled' WHERE enabled = 0
        ''');
      }
      if (!columnNames.contains('condition_id')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN condition_id INTEGER
        ''');
      }
      if (!columnNames.contains('condition_value')) {
        await db.execute('''
          ALTER TABLE prompt_items ADD COLUMN condition_value TEXT
        ''');
      }
    }

    if (oldVersion < 37) {
      await db.execute('''
        CREATE TABLE prompt_condition_presets (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          chat_prompt_id INTEGER NOT NULL,
          name TEXT NOT NULL DEFAULT '기본',
          is_default INTEGER NOT NULL DEFAULT 0,
          `order` INTEGER NOT NULL DEFAULT 0,
          FOREIGN KEY (chat_prompt_id) REFERENCES chat_prompts (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_chat_prompt_id_prompt_condition_presets
        ON prompt_condition_presets (chat_prompt_id)
      ''');
      await db.execute('''
        CREATE TABLE prompt_condition_preset_values (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          preset_id INTEGER NOT NULL,
          condition_id INTEGER NOT NULL,
          value TEXT NOT NULL DEFAULT '',
          custom_value TEXT,
          FOREIGN KEY (preset_id) REFERENCES prompt_condition_presets (id) ON DELETE CASCADE,
          FOREIGN KEY (condition_id) REFERENCES prompt_conditions (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_preset_id_prompt_condition_preset_values
        ON prompt_condition_preset_values (preset_id)
      ''');
    }

    if (oldVersion < 38) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN selected_condition_preset_id INTEGER
      ''');
    }

    if (oldVersion < 39) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN selected_model_id TEXT
      ''');
    }

    if (oldVersion < 40) {
      await db.execute('''
        ALTER TABLE chat_logs ADD COLUMN model_name TEXT
      ''');
    }

    if (oldVersion < 41) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS community_posts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          character_id INTEGER NOT NULL,
          author TEXT NOT NULL,
          title TEXT NOT NULL,
          time TEXT NOT NULL,
          content TEXT NOT NULL,
          created_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS community_comments (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          post_id INTEGER NOT NULL,
          author TEXT NOT NULL,
          time TEXT NOT NULL,
          content TEXT NOT NULL,
          FOREIGN KEY (post_id) REFERENCES community_posts (id) ON DELETE CASCADE
        )
      ''');
    }

    if (oldVersion < 42) {
      // Clear orphaned comments before dropping posts (FK CASCADE doesn't work on DROP TABLE)
      await db.execute('DELETE FROM community_comments');
      // Recreate community_posts with chat_room_id instead of character_id
      await db.execute('DROP TABLE IF EXISTS community_posts');
      await db.execute('''
        CREATE TABLE community_posts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          chat_room_id INTEGER NOT NULL,
          author TEXT NOT NULL,
          title TEXT NOT NULL,
          time TEXT NOT NULL,
          content TEXT NOT NULL,
          created_at TEXT NOT NULL,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE INDEX IF NOT EXISTS idx_chat_room_id_community_posts
        ON community_posts (chat_room_id)
      ''');
    }

    if (oldVersion < 43) {
      await db.execute('ALTER TABLE characters ADD COLUMN community_name TEXT');
      await db.execute('ALTER TABLE characters ADD COLUMN community_mood TEXT');
      await db.execute('ALTER TABLE characters ADD COLUMN community_language TEXT');
    }

    if (oldVersion < 44) {
      await db.execute('ALTER TABLE cover_images ADD COLUMN path TEXT');
    }

    if (oldVersion < 45) {
      await db.execute("ALTER TABLE cover_images ADD COLUMN image_type TEXT DEFAULT 'cover'");
    }

    if (oldVersion < 46) {
      await db.execute('''
        ALTER TABLE auto_summary_settings ADD COLUMN use_sub_model INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 47) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN model_preset TEXT NOT NULL DEFAULT 'primary'
      ''');
    }

    if (oldVersion < 48) {
      await db.execute('''
        ALTER TABLE auto_summary_settings ADD COLUMN is_agent_enabled INTEGER NOT NULL DEFAULT 0
      ''');

      await db.execute('''
        CREATE TABLE agent_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          chat_room_id INTEGER NOT NULL,
          entry_type TEXT NOT NULL,
          name TEXT NOT NULL,
          data TEXT NOT NULL,
          is_active INTEGER NOT NULL DEFAULT 1,
          related_names TEXT,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        CREATE INDEX idx_agent_entries_chat_room
        ON agent_entries (chat_room_id)
      ''');

      await db.execute('''
        CREATE INDEX idx_agent_entries_type
        ON agent_entries (chat_room_id, entry_type)
      ''');

      await db.execute('''
        CREATE INDEX idx_agent_entries_active
        ON agent_entries (chat_room_id, is_active)
      ''');
    }

    if (oldVersion < 49) {
      await db.execute('''
        ALTER TABLE community_posts ADD COLUMN is_favorited INTEGER NOT NULL DEFAULT 0
      ''');
      await db.execute('''
        ALTER TABLE community_posts ADD COLUMN favorite_used INTEGER NOT NULL DEFAULT 0
      ''');
    }

    if (oldVersion < 50) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS diary_entries (
          id $idType,
          chat_room_id $intType,
          author $textType,
          title $textType,
          content $textType,
          date $textType,
          created_at $textType,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE INDEX IF NOT EXISTS idx_diary_entries_chat_room_date
        ON diary_entries (chat_room_id, date)
      ''');
    }

    if (oldVersion < 51) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS news_articles (
          id $idType,
          chat_room_id $intType,
          topic $textType,
          tone $textType,
          author $textType,
          title $textType,
          time $textType,
          content $textType,
          created_at $textType,
          agent_entry_id INTEGER,
          FOREIGN KEY (chat_room_id) REFERENCES chat_rooms (id) ON DELETE CASCADE,
          FOREIGN KEY (agent_entry_id) REFERENCES agent_entries (id) ON DELETE SET NULL
        )
      ''');
      await db.execute('''
        CREATE INDEX IF NOT EXISTS idx_news_articles_chat_room
        ON news_articles (chat_room_id)
      ''');
      await db.execute('''
        CREATE INDEX IF NOT EXISTS idx_news_articles_agent_entry
        ON news_articles (agent_entry_id)
      ''');
    }

    if (oldVersion < 52) {
      await db.execute('''
        ALTER TABLE chat_rooms ADD COLUMN show_images INTEGER NOT NULL DEFAULT 1
      ''');
    }

    if (oldVersion < 53) {
      // Defensive schema reconciliation: for every column ever added via an
      // ALTER TABLE migration, check PRAGMA table_info and add the column if
      // it's missing. This repairs databases whose `_createDB` definition
      // drifted behind the migration history (discovered when fresh web
      // installs failed on `cover_images.image_type`).
      for (final entry in _migratedColumns) {
        await _ensureColumn(db, entry.table, entry.column, entry.def);
      }
    }

    if (oldVersion < 54) {
      await _ensureColumn(db, 'characters', 'world_start_date', 'TEXT');
    }

    if (oldVersion < 55) {
      // 설정집(character_books) 카테고리 체계 도입.
      // 기존 항목은 모두 '기타'(other)로 분류되고, content는 레거시 평문으로
      // 남아 있다가 모델 레이어에서 other-category 'setting' 필드로 해석된다.
      await _ensureColumn(
        db,
        'character_books',
        'category',
        "TEXT NOT NULL DEFAULT 'other'",
      );
      await _ensureColumn(
        db,
        'character_books',
        'one_line_description',
        'TEXT',
      );
      await _ensureColumn(
        db,
        'character_books',
        'auto_summary_insert',
        'INTEGER NOT NULL DEFAULT 1',
      );
    }

    if (oldVersion < 56) {
      // 설정집 등장인물별 이미지 지원. cover_images 레코드가 특정
      // character_books 항목에 속하도록 nullable FK를 추가한다.
      // image_type='characterBook'인 행만 이 FK를 사용한다.
      await _ensureColumn(
        db,
        'cover_images',
        'character_book_id',
        'INTEGER',
      );
    }

    if (oldVersion < 57) {
      // 프롬프트의 자국어/영어 이중 저장 지원. chat_prompts에 플래그,
      // prompt_items에 영어 원문을 덧붙인다. 플래그 off일 때는 기존
      // content가 그대로 사용된다.
      await _ensureColumn(
        db,
        'chat_prompts',
        'use_english_prompt',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _ensureColumn(
        db,
        'prompt_items',
        'content_english',
        'TEXT',
      );
    }

    if (oldVersion < 58) {
      // 보조(비채팅) 시스템 프롬프트를 사용자 편집 가능하게 전환.
      // 기존에 에셋 .txt에서 직접 읽던 Flan 에이전트, 에이전트 요약,
      // SNS/일기/뉴스/번역 프롬프트를 이 테이블에 저장한다.
      await db.execute('''
        CREATE TABLE IF NOT EXISTS auxiliary_prompts (
          id $idType,
          prompt_key TEXT NOT NULL UNIQUE,
          content_native TEXT NOT NULL DEFAULT '',
          content_english TEXT NOT NULL DEFAULT '',
          use_english INTEGER NOT NULL DEFAULT 0,
          updated_at $textType
        )
      ''');
    }

    if (oldVersion < 59) {
      // Emotion images (RisuAI compatible): per-character mode and the
      // expression picked for each AI message.
      await _ensureColumn(
          db, 'characters', 'emotion_mode', "TEXT NOT NULL DEFAULT 'none'");
      await _ensureColumn(db, 'characters', 'emotion_instructions', 'TEXT');
      await _ensureColumn(db, 'chat_messages', 'emotion', 'TEXT');
    }

    if (oldVersion < 60) {
      // Earlier replies of a regenerated AI message, kept so the user can
      // switch back to them.
      await _ensureColumn(db, 'chat_messages', 'versions', 'TEXT');
      await _ensureColumn(
          db, 'chat_messages', 'version_index', 'INTEGER NOT NULL DEFAULT 0');
    }

    if (oldVersion < 61) {
      // Which pins the agent summary has covered, so a missed range is
      // caught up later. Nothing records which past pins were covered, so
      // existing pins count as done instead of being summarized twice.
      await _ensureColumn(db, 'chat_message_metadata', 'agent_summarized',
          'INTEGER NOT NULL DEFAULT 0');
      await db.execute(
          'UPDATE chat_message_metadata SET agent_summarized = 1 WHERE is_pinned = 1');
    }

    if (oldVersion < 62) {
      // Only read the HTTP preamble and error prefix. A full logged prompt
      // can exceed Android's cursor window. Preserve the remaining payload
      // in SQLite, counting Unicode characters with SQLite's own substr.
      for (final column in ['request', 'response']) {
        var lastId = 0;
        while (true) {
          final rows = await db.rawQuery(
            'SELECT id, substr($column, 1, 4096) AS prefix FROM chat_logs '
            'WHERE id > ? AND $column LIKE ? ORDER BY id LIMIT 32',
            [lastId, column == 'request' ? 'POST %' : 'Error:%'],
          );
          if (rows.isEmpty) break;
          for (final row in rows) {
            lastId = row['id'] as int;
            final prefix = row['prefix'] as String;
            final clean = LogRedaction.clean(prefix);
            if (clean == prefix) continue;
            await db.rawUpdate(
              'UPDATE chat_logs SET $column = ? || substr($column, 4097) WHERE id = ?',
              [clean, lastId],
            );
          }
        }
      }
    }

    if (oldVersion < 63) {
      // Some earlier installs only had 'role' after a migration. Restore
      // requires matching column names on both old and fresh databases.
      await _ensureColumn(db, 'chat_prompts', 'role', "TEXT DEFAULT 'system'");
      await _ensureColumn(db, 'chat_prompts', 'customized_default_name', 'TEXT');
      await PromptPersistence.markLegacyEdits(db);
    }

    if (oldVersion < 64) {
      // This table is created in v58, after the v53 column sweep.
      await _ensureColumn(db, 'auxiliary_prompts', 'role',
          "TEXT NOT NULL DEFAULT 'system'");
      await _ensureColumn(db, 'auxiliary_prompts', 'additional_messages',
          "TEXT NOT NULL DEFAULT '[]'");
    }
    if (oldVersion < 65) {
      for (final t in ['chat_rooms','community_posts']) {
        await _ensureColumn(db, t, 'community_draft', 'TEXT');
      }
    }
    if (oldVersion < 66) {
      for (final column in ['catalog', 'generation']) {
        await _ensureColumn(db, 'auxiliary_prompts', column,
            "TEXT NOT NULL DEFAULT '{}'");
      }
    }
    if (oldVersion < 67) {
      await _ensureColumn(db, 'auxiliary_prompts', 'revisions',
          "TEXT NOT NULL DEFAULT '{}'");
    }
    if (oldVersion < 68) {
      for (final column in ['request_ok', 'elapsed_ms', 'input_tokens', 'output_tokens']) {
        await _ensureColumn(db, 'chat_logs', column, 'INTEGER');
      }
      await _ensureColumn(db, 'chat_logs', 'estimated_cost', 'REAL');
    }
    if (oldVersion < 69) {
      for (final column in ['branch_parent_id', 'branch_message_id', 'branch_position']) {
        await _ensureColumn(db, 'chat_rooms', column, 'INTEGER');
      }
    }
    if (oldVersion < 70) {
      await _ensureColumn(db, 'chat_rooms', 'chat_draft', 'TEXT');
      await _ensureColumn(db, 'community_comments', 'created_at', 'TEXT');
      await _ensureColumn(db, 'community_posts', 'favorite_used_at', 'TEXT');
      await _ensureColumn(db, 'community_posts', 'favorited_at', 'TEXT');
      await TrashSchema.create(db);
    }
    if (oldVersion < 71) {
      await _ensureColumn(db, 'characters', 'risu_display', 'TEXT');
    }
    if (oldVersion < 72) {
      await _ensureColumn(db, 'chat_rooms', 'risu_vars', 'TEXT');
      await _ensureColumn(db, 'chat_messages', 'risu_vars', 'TEXT');
    }
    if (oldVersion < 73) {
      // auxiliary_prompts is created after the v53 column sweep.
      for (final table in ['prompt_items', 'auxiliary_prompts']) {
        await _ensureColumn(db, table, 'is_output_format', 'INTEGER NOT NULL DEFAULT 0');
      }
    }
    if (oldVersion < 74) {
      await _ensureColumn(db, 'auxiliary_prompts', 'shared_prompt', 'TEXT');
      await _createSharedPrompts(db);
    }
    if (oldVersion < 75) {
      await _ensureColumn(db, 'characters', 'last_chat_settings', 'TEXT');
      await _ensureColumn(db, 'trash_characters', 'last_chat_settings', 'TEXT');
      await ChatDefaults.backfill(db);
    }
    if (oldVersion < 77) {
      await ModuleLibrary.create(db);
      await _ensureColumn(db, 'chat_rooms', 'module_ids', 'TEXT');
      await _ensureColumn(db, 'trash_chat_rooms', 'module_ids', 'TEXT');
    }
    if (oldVersion < 76) {
      for (final entry in _migratedColumns.where((e) => e.column == 'source_data')) {
        await _ensureColumn(db, entry.table, entry.column, entry.def);
        if (TrashSchema.tables.contains(entry.table)) {
          await _ensureColumn(db, 'trash_${entry.table}', entry.column, entry.def);
        }
      }
    }
  }

  // ==================== 캐릭터 CRUD ====================

  Future<int> createCharacter(Character character) async {
    final db = await database;
    final map = character.toMap();
    map.remove('id'); // id는 자동 생성되므로 제거
    return await db.insert('characters', map);
  }

  Future<Character?> readCharacter(int id) async {
    final db = await database;
    final maps = await db.query(
      'characters',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return Character.fromMap(maps.first);
    }
    return null;
  }

  Future<List<Character>> readAllCharacters() async {
    final db = await database;
    const orderBy = 'created_at DESC';
    final result = await db.query('characters', orderBy: orderBy);
    return result.map((map) => Character.fromMap(map)).toList();
  }

  Future<List<Character>> readDraftCharacters() async {
    final db = await database;
    final result = await db.query(
      'characters',
      where: 'is_draft = ?',
      whereArgs: [1],
      orderBy: 'updated_at DESC',
    );
    return result.map((map) => Character.fromMap(map)).toList();
  }

  // A drawer or agent can be holding an older copy of an object. Do not
  // revert unrelated fields that have since changed in another editor.
  Future<int> _updateEditedFields(
    String table,
    Map<String, dynamic> values,
    Map<String, dynamic>? previous,
  ) async {
    final id = values.remove('id');
    if (previous != null) {
      if (previous['id'] != id) throw ArgumentError('Different records');
      values.removeWhere((key, value) => previous[key] == value);
    }
    if (values.isEmpty) return 0;
    final db = await database;
    return db.update(table, values, where: 'id = ?', whereArgs: [id]);
  }

  Future<int> updateCharacter(Character character, {Character? previous}) {
    return _updateEditedFields(
      'characters', character.toMap(), previous?.toMap(),
    );
  }

  Future<void> updateCharacterOrder(Iterable<int> characterIds) async {
    final ids = characterIds.toList(growable: false);
    if (ids.isEmpty) return;
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Duplicate character in order');
    }
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var index = 0; index < ids.length; index++) {
        batch.update(
          'characters',
          {'sort_order': index},
          where: 'id = ?',
          whereArgs: [ids[index]],
        );
      }
      final counts = await batch.commit();
      if (counts.any((count) => count != 1)) {
        throw StateError('Character removed during reorder');
      }
    });
  }

  Future<int> deleteCharacter(int id) async {
    if (id <= 0) return 0;
    final db = await database;
    final paths = <String>[];
    final result = await db.transaction<int>((txn) async {
      final exists = await txn.query('characters',
          columns: ['id'], where: 'id = ?', whereArgs: [id]);
      if (exists.isEmpty) return 0;
      for (final row in await txn.query('auxiliary_prompts', where: "catalog != '{}'")) {
        final catalog = AuxiliaryCatalog.fromRow(row);
        if (catalog.assignments.remove(id) != null) {
          await txn.update('auxiliary_prompts', {'catalog': catalog.encode()},
              where: 'id = ?', whereArgs: [row['id']]);
        }
      }
      final images = await txn.query('cover_images',
          columns: ['path'], where: 'character_id = ?', whereArgs: [id]);
      paths.addAll(images.map((row) => row['path']).whereType<String>());
      final rooms = await txn.query('chat_rooms',
          columns: ['id'], where: 'character_id = ?', whereArgs: [id]);
      for (final room in rooms) {
        await _deleteRoom(txn, room['id'] as int);
      }
      for (final table in [
        'chat_logs',
        'cover_images',
        'character_books',
        'character_book_folders',
        'personas',
        'start_scenarios',
      ]) {
        await txn.delete(table, where: 'character_id = ?', whereArgs: [id]);
      }
      return txn.delete('characters', where: 'id = ?', whereArgs: [id]);
    });
    if (result != 0) {
      await deleteUnusedImageFiles(paths);
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.remove('autosave_character_$id');
      } catch (_) {
        debugPrint('Could not remove the draft for a deleted character.');
      }
    }
    return result;
  }

  // ==================== 캐릭터 북 폴더 CRUD ====================

  Future<int> createCharacterBookFolder(CharacterBookFolder characterBookFolder) async {
    final db = await database;
    final map = characterBookFolder.toMap();
    map.remove('id'); // id는 자동 생성되므로 제거
    return await db.insert('character_book_folders', map);
  }

  Future<List<CharacterBookFolder>> readCharacterBookFolders(int characterId) async {
    final db = await database;
    final result = await db.query(
      'character_book_folders',
      where: 'character_id = ?',
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CharacterBookFolder.fromMap(map)).toList();
  }

  Future<int> updateCharacterBookFolder(CharacterBookFolder characterBookFolder) async {
    final db = await database;
    return await db.update(
      'character_book_folders',
      characterBookFolder.toMap(),
      where: 'id = ?',
      whereArgs: [characterBookFolder.id],
    );
  }

  Future<int> deleteCharacterBookFolder(int id) async {
    final db = await database;
    // Collect file paths for images owned by books inside this folder.
    // Schema CASCADEs book_folders → books → cover_images, but the pragma
    // isn't enabled, so everything must be cleaned manually.
    final books = await db.query(
      'character_books',
      columns: ['id'],
      where: 'folder_id = ?',
      whereArgs: [id],
    );
    final bookIds = books.map((b) => b['id'] as int).toList();
    final imageRows = bookIds.isEmpty
        ? <Map<String, Object?>>[]
        : await db.query(
            'cover_images',
            columns: ['path'],
            where:
                'character_book_id IN (${List.filled(bookIds.length, '?').join(',')}) '
                "AND path IS NOT NULL AND path != ''",
            whereArgs: bookIds,
          );

    final result = await db.transaction<int>((txn) async {
      if (bookIds.isNotEmpty) {
        final placeholders = List.filled(bookIds.length, '?').join(',');
        await txn.delete(
          'cover_images',
          where: 'character_book_id IN ($placeholders)',
          whereArgs: bookIds,
        );
        await txn.delete(
          'character_books',
          where: 'folder_id = ?',
          whereArgs: [id],
        );
      }
      return await txn.delete(
        'character_book_folders',
        where: 'id = ?',
        whereArgs: [id],
      );
    });

    await deleteUnusedImageFiles(imageRows.map((row) => row['path']).whereType<String>());
    return result;
  }

  // ==================== 캐릭터 북 CRUD ====================

  Future<int> createCharacterBook(CharacterBook characterBook) async {
    final db = await database;
    final map = characterBook.toMap();
    map.remove('id'); // id는 자동 생성되므로 제거
    return await db.insert('character_books', map);
  }

  Future<List<CharacterBook>> readCharacterBooks(int characterId) async {
    final db = await database;
    final result = await db.query(
      'character_books',
      where: 'character_id = ?',
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CharacterBook.fromMap(map)).toList();
  }

  Future<List<CharacterBook>> readCharacterBooksByFolder(int folderId) async {
    final db = await database;
    final result = await db.query(
      'character_books',
      where: 'folder_id = ?',
      whereArgs: [folderId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CharacterBook.fromMap(map)).toList();
  }

  Future<List<CharacterBook>> readStandaloneCharacterBooks(int characterId) async {
    final db = await database;
    final result = await db.query(
      'character_books',
      where: 'character_id = ? AND folder_id IS NULL',
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CharacterBook.fromMap(map)).toList();
  }

  Future<int> updateCharacterBook(CharacterBook characterBook) async {
    final db = await database;
    return await db.update(
      'character_books',
      characterBook.toMap(),
      where: 'id = ?',
      whereArgs: [characterBook.id],
    );
  }

  Future<int> deleteCharacterBook(int id) async {
    final db = await database;
    final imageRows = await db.query(
      'cover_images',
      columns: ['path'],
      where: "character_book_id = ? AND path IS NOT NULL AND path != ''",
      whereArgs: [id],
    );

    final result = await db.transaction<int>((txn) async {
      // Manual cascade: FK enforcement is off on this connection.
      await txn.delete(
        'cover_images',
        where: 'character_book_id = ?',
        whereArgs: [id],
      );
      return await txn.delete(
        'character_books',
        where: 'id = ?',
        whereArgs: [id],
      );
    });

    await deleteUnusedImageFiles(imageRows.map((row) => row['path']).whereType<String>());
    return result;
  }

  // ==================== 페르소나 CRUD ====================

  Future<int> createPersona(Persona persona) async {
    final db = await database;
    final map = persona.toMap();
    map.remove('id'); // id는 자동 생성되므로 제거
    return await db.insert('personas', map);
  }

  Future<Persona?> readPersona(int id) async {
    final db = await database;
    final maps = await db.query(
      'personas',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return Persona.fromMap(maps.first);
    }
    return null;
  }

  Future<List<Persona>> readPersonas(int characterId) async {
    final db = await database;
    final result = await db.query(
      'personas',
      where: 'character_id = ?',
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => Persona.fromMap(map)).toList();
  }

  Future<int> updatePersona(Persona persona, {Persona? previous}) {
    return _updateEditedFields('personas', persona.toMap(), previous?.toMap());
  }

  Future<int> deletePersona(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.update('chat_rooms', {'selected_persona_id': null},
          where: 'selected_persona_id = ?', whereArgs: [id]);
      return txn.delete('personas', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ==================== 시작설정 CRUD ====================

  Future<int> createStartScenario(StartScenario scenario) async {
    final db = await database;
    final map = scenario.toMap();
    map.remove('id'); // id는 자동 생성되므로 제거
    return await db.insert('start_scenarios', map);
  }

  Future<List<StartScenario>> readStartScenarios(int characterId) async {
    final db = await database;
    final result = await db.query(
      'start_scenarios',
      where: 'character_id = ?',
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => StartScenario.fromMap(map)).toList();
  }

  Future<StartScenario?> readStartScenario(int id) async {
    final db = await database;
    final result = await db.query(
      'start_scenarios',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (result.isEmpty) return null;
    return StartScenario.fromMap(result.first);
  }

  Future<int> updateStartScenario(StartScenario scenario) async {
    final db = await database;
    return await db.update(
      'start_scenarios',
      scenario.toMap(),
      where: 'id = ?',
      whereArgs: [scenario.id],
    );
  }

  Future<int> deleteStartScenario(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.update('chat_rooms', {'selected_start_scenario_id': null},
          where: 'selected_start_scenario_id = ?', whereArgs: [id]);
      return txn.delete('start_scenarios', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ==================== 표지 이미지 CRUD ====================

  Future<int> createCoverImage(CoverImage coverImage) async {
    final db = await database;
    final map = coverImage.toMap();
    map.remove('id'); // id는 자동 생성되므로 제거
    return await db.insert('cover_images', map);
  }

  Future<List<CoverImage>> readCoverImages(int characterId) async {
    final db = await database;
    final result = await db.query(
      'cover_images',
      where: "character_id = ? AND (image_type IS NULL OR image_type = 'cover')",
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CoverImage.fromMap(map)).toList();
  }

  Future<List<CoverImage>> readAdditionalImages(
    int characterId, {bool includeBytes = true}
  ) async {
    final db = await database;
    final result = await db.query(
      'cover_images',
      columns: includeBytes ? null : [
        'id', 'character_id', 'name', '`order`', 'path', 'image_type', 'source_data',
      ],
      where: "character_id = ? AND image_type = 'additional'",
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CoverImage.fromMap(map)).toList();
  }

  Future<List<CoverImage>> readCardMedia(int characterId, {bool includeBytes = true}) async {
    final rows = await (await database).query('cover_images',
      columns: includeBytes ? null : ['id', 'character_id', 'name', '`order`', 'path', 'image_type', 'source_data'],
      where: "character_id = ? AND image_type IN ('audio','video')",
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return rows.map(CoverImage.fromMap).toList();
  }

  Future<Uint8List?> readAssetBytes(int characterId, int imageId) async {
    final db = await database;
    final rows = await db.query(
      'cover_images',
      columns: ['image_data'],
      where: "character_id = ? AND id = ? AND image_type IN ('additional','audio','video')",
      whereArgs: [characterId, imageId],
      limit: 1,
    );
    return rows.firstOrNull?['image_data'] as Uint8List?;
  }

  /// Asset macros need names only. A web card can include thousands of BLOBs.
  Future<List<String>> readAssetNames(int characterId) async {
    final db = await database;
    final rows = await db.query(
      'cover_images',
      columns: ['name'],
      where: "character_id = ? AND image_type IN ('additional','audio','video') AND name <> ''",
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return [for (final row in rows) row['name'] as String];
  }

  Future<List<CoverImage>> readEmotionImages(int characterId) async {
    final db = await database;
    final result = await db.query(
      'cover_images',
      where: "character_id = ? AND image_type = 'emotion'",
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CoverImage.fromMap(map)).toList();
  }

  Future<List<CoverImage>> readBackgroundImages(int characterId) async {
    final db = await database;
    final result = await db.query(
      'cover_images',
      where: "character_id = ? AND image_type = 'background'",
      whereArgs: [characterId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CoverImage.fromMap(map)).toList();
  }

  /// 설정집(등장인물) 항목에 귀속된 이미지 목록.
  /// `<img="characterName_imageName">` 태그 렌더링 시 참조된다.
  Future<List<CoverImage>> readCharacterBookImages(int characterBookId) async {
    final db = await database;
    final result = await db.query(
      'cover_images',
      where: "image_type = 'characterBook' AND character_book_id = ?",
      whereArgs: [characterBookId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => CoverImage.fromMap(map)).toList();
  }

  Future<int> updateCoverImage(CoverImage coverImage) async {
    final db = await database;
    return await db.update(
      'cover_images',
      coverImage.toMap(),
      where: 'id = ?',
      whereArgs: [coverImage.id],
    );
  }

  Future<int> deleteCoverImage(int id) async {
    final db = await database;
    final removedPaths = <String>[];
    final count = await db.transaction((txn) async {
      final rows = await txn.query('cover_images',
          columns: ['path'], where: 'id = ?', whereArgs: [id]);
      removedPaths.addAll(rows.map((r) => r['path']).whereType<String>());
      await txn.update('characters', {'selected_cover_image_id': null},
          where: 'selected_cover_image_id = ?', whereArgs: [id.toString()]);
      return txn.delete('cover_images', where: 'id = ?', whereArgs: [id]);
    });
    await deleteUnusedImageFiles(removedPaths);
    return count;
  }

  /// Only run after a successful commit. Copies can share an image file.
  Future<void> deleteUnusedImageFiles(Iterable<String> paths) async {
    if (kIsWeb || paths.isEmpty) return;
    try {
      final db = await database;
      final rows = await db.rawQuery('''
        SELECT path FROM cover_images WHERE path IS NOT NULL
        UNION SELECT path FROM trash_cover_images WHERE path IS NOT NULL
      ''');
      final used = rows.map((row) => normalize(row['path'] as String)).toSet();
      for (final path in paths.toSet()) {
        if (path.isEmpty || used.contains(normalize(path))) continue;
        try {
          await CharacterImageStorage.deleteImage(path);
        } catch (_) {
          debugPrint('Could not remove an unused character image.');
        }
      }
    } catch (_) {
      // File cleanup must not report a committed edit as a failed save.
      debugPrint('Could not verify remaining character image references.');
    }
  }

  // ==================== 채팅 프롬프트 CRUD ====================

  Future<int> createChatPrompt(ChatPrompt prompt) async {
    final db = await database;
    final map = prompt.toMap();
    map.remove('id');
    return await db.insert('chat_prompts', map);
  }

  Future<ChatPrompt?> readChatPrompt(int id) async {
    final db = await database;
    final maps = await db.query(
      'chat_prompts',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      final prompt = ChatPrompt.fromMap(maps.first);
      final items = await readOrderedPromptItems(id);
      return prompt.copyWith(items: _applyEnglishContentIfEnabled(prompt, items));
    }
    return null;
  }

  // When the prompt's useEnglishPrompt flag is on, swap each item's `content`
  // with its `contentEnglish` so that every downstream consumer (prompt
  // builder, token counting, agent context, etc.) sees the English text
  // without needing to know about the flag. Falls through to native content
  // when the English field is empty or null.
  List<PromptItem> _applyEnglishContentIfEnabled(
    ChatPrompt prompt,
    List<PromptItem> items,
  ) {
    if (!prompt.useEnglishPrompt) return items;
    return items.map((item) {
      final en = item.contentEnglish;
      if (en == null || en.isEmpty) return item;
      return item.copyWith(content: en);
    }).toList();
  }

  Future<List<ChatPrompt>> readAllChatPrompts({bool includeItems = true}) async {
    final db = await database;
    const orderBy = 'is_default DESC, `order` ASC, created_at DESC';
    final result = await db.query('chat_prompts', orderBy: orderBy);
    final prompts = result.map((map) => ChatPrompt.fromMap(map)).toList();
    if (!includeItems) return prompts;

    for (var prompt in prompts) {
      final items = await readOrderedPromptItems(prompt.id!);
      prompt.items.addAll(_applyEnglishContentIfEnabled(prompt, items));
    }

    return prompts;
  }

  Future<int> updateChatPrompt(ChatPrompt prompt) async {
    final db = await database;
    return db.transaction((txn) async {
      await PromptPersistence.markEdited(txn, prompt.id!);
      return txn.update(
        'chat_prompts',
        prompt.toMap(),
        where: 'id = ?',
        whereArgs: [prompt.id],
      );
    });
  }

  Future<int> deleteChatPrompt(int id) async {
    return PromptPersistence(await database).delete(id);
  }

  Future<bool> hasDefaultChatPrompts() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM chat_prompts WHERE is_default = 1',
    );
    return (result.first['cnt'] as int) > 0;
  }

  Future<void> setSelectedChatPrompt(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update(
        'chat_prompts',
        {'is_selected': 0},
      );
      await txn.update(
        'chat_prompts',
        {'is_selected': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  // ==================== 프롬프트 아이템 폴더 CRUD ====================

  Future<int> createPromptItemFolder(PromptItemFolder folder) async {
    final db = await database;
    final map = folder.toMap();
    map.remove('id');
    return await db.insert('prompt_item_folders', map);
  }

  Future<List<PromptItemFolder>> readPromptItemFolders(int chatPromptId) async {
    final db = await database;
    final result = await db.query(
      'prompt_item_folders',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => PromptItemFolder.fromMap(map)).toList();
  }

  Future<int> updatePromptItemFolder(PromptItemFolder folder) async {
    final db = await database;
    return await db.update(
      'prompt_item_folders',
      folder.toMap(),
      where: 'id = ?',
      whereArgs: [folder.id],
    );
  }

  Future<int> deletePromptItemFolder(int id) async {
    final db = await database;
    return await db.delete(
      'prompt_item_folders',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== 프롬프트 항목 CRUD ====================

  Future<int> createPromptItem(PromptItem item) async {
    final db = await database;
    final map = item.toMap();
    map.remove('id');
    return await db.insert('prompt_items', map);
  }

  Future<PromptItem?> readPromptItem(int id) async {
    final db = await database;
    final maps = await db.query(
      'prompt_items',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return PromptItem.fromMap(maps.first);
    }
    return null;
  }

  Future<List<PromptItem>> readPromptItemsByChatPrompt(int chatPromptId) async {
    final db = await database;
    const orderBy = '`order` ASC';
    final result = await db.query(
      'prompt_items',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
      orderBy: orderBy,
    );
    return result.map((map) => PromptItem.fromMap(map)).toList();
  }

  /// Load prompt items in correct display order:
  /// standalone items and folders interleaved by order,
  /// with folder children expanded in place.
  Future<List<PromptItem>> readOrderedPromptItems(int chatPromptId) async {
    final standaloneItems = await readStandalonePromptItems(chatPromptId);
    final folders = await readPromptItemFolders(chatPromptId);

    // Load children for each folder
    for (final folder in folders) {
      folder.items.addAll(await readPromptItemsByFolder(folder.id!));
    }

    // Merge standalone items and folders by order, expanding folders in place
    final result = <PromptItem>[];
    int si = 0, fi = 0;

    while (si < standaloneItems.length || fi < folders.length) {
      final hasStandalone = si < standaloneItems.length;
      final hasFolder = fi < folders.length;

      if (hasStandalone && (!hasFolder || standaloneItems[si].order <= folders[fi].order)) {
        result.add(standaloneItems[si++]);
      } else {
        result.addAll(folders[fi++].items);
      }
    }

    return result;
  }

  Future<List<PromptItem>> readPromptItemsByFolder(int folderId) async {
    final db = await database;
    final result = await db.query(
      'prompt_items',
      where: 'folder_id = ?',
      whereArgs: [folderId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => PromptItem.fromMap(map)).toList();
  }

  Future<List<PromptItem>> readStandalonePromptItems(int chatPromptId) async {
    final db = await database;
    final result = await db.query(
      'prompt_items',
      where: 'chat_prompt_id = ? AND folder_id IS NULL',
      whereArgs: [chatPromptId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => PromptItem.fromMap(map)).toList();
  }

  Future<int> updatePromptItem(PromptItem item) async {
    final db = await database;
    return await db.update(
      'prompt_items',
      item.toMap(),
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  Future<int> deletePromptItem(int id) async {
    final db = await database;
    return await db.delete(
      'prompt_items',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<ChatPrompt?> readSelectedChatPrompt() async {
    final db = await database;
    final maps = await db.query(
      'chat_prompts',
      where: 'is_selected = ?',
      whereArgs: [1],
      limit: 1,
    );

    if (maps.isNotEmpty) {
      return ChatPrompt.fromMap(maps.first);
    }
    return null;
  }

  // ==================== 프롬프트 정규식 규칙 CRUD ====================

  Future<int> createPromptRegexRule(PromptRegexRule rule) async {
    final db = await database;
    final map = rule.toMap();
    map.remove('id');
    return await db.insert('prompt_regex_rules', map);
  }

  Future<List<PromptRegexRule>> readPromptRegexRules(int chatPromptId) async {
    final db = await database;
    final result = await db.query(
      'prompt_regex_rules',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => PromptRegexRule.fromMap(map)).toList();
  }

  Future<int> deletePromptRegexRule(int id) async {
    final db = await database;
    return await db.delete(
      'prompt_regex_rules',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deletePromptRegexRulesByPrompt(int chatPromptId) async {
    final db = await database;
    await db.delete(
      'prompt_regex_rules',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
    );
  }

  // ==================== 프롬프트 조건 CRUD ====================

  Future<int> createPromptCondition(PromptCondition condition) async {
    final db = await database;
    final map = condition.toMap();
    map.remove('id');
    return await db.insert('prompt_conditions', map);
  }

  Future<List<PromptCondition>> readPromptConditions(int chatPromptId) async {
    final db = await database;
    final result = await db.query(
      'prompt_conditions',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => PromptCondition.fromMap(map)).toList();
  }

  Future<void> deletePromptConditionsByPrompt(int chatPromptId) async {
    final db = await database;
    await db.delete(
      'prompt_conditions',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
    );
  }

  // ==================== 프롬프트 조건 옵션 CRUD ====================

  Future<int> createPromptConditionOption(PromptConditionOption option) async {
    final db = await database;
    final map = option.toMap();
    map.remove('id');
    return await db.insert('prompt_condition_options', map);
  }

  Future<List<PromptConditionOption>> readPromptConditionOptions(int conditionId) async {
    final db = await database;
    final result = await db.query(
      'prompt_condition_options',
      where: 'condition_id = ?',
      whereArgs: [conditionId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => PromptConditionOption.fromMap(map)).toList();
  }

  // ==================== 프롬프트 조건 프리셋 CRUD ====================

  Future<int> createPromptConditionPreset(PromptConditionPreset preset) async {
    final db = await database;
    final map = preset.toMap();
    map.remove('id');
    return await db.insert('prompt_condition_presets', map);
  }

  Future<List<PromptConditionPreset>> readPromptConditionPresets(int chatPromptId) async {
    final db = await database;
    final result = await db.query(
      'prompt_condition_presets',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
      orderBy: '`order` ASC',
    );
    return result.map((map) => PromptConditionPreset.fromMap(map)).toList();
  }

  Future<void> deletePromptConditionPresetsByPrompt(int chatPromptId) async {
    final db = await database;
    await db.delete(
      'prompt_condition_presets',
      where: 'chat_prompt_id = ?',
      whereArgs: [chatPromptId],
    );
  }

  // ==================== 프롬프트 조건 프리셋 값 CRUD ====================

  Future<int> createPromptConditionPresetValue(PromptConditionPresetValue value) async {
    final db = await database;
    final map = value.toMap();
    map.remove('id');
    return await db.insert('prompt_condition_preset_values', map);
  }

  Future<List<PromptConditionPresetValue>> readPromptConditionPresetValues(int presetId) async {
    final db = await database;
    final result = await db.query(
      'prompt_condition_preset_values',
      where: 'preset_id = ?',
      whereArgs: [presetId],
    );
    return result.map((map) => PromptConditionPresetValue.fromMap(map)).toList();
  }

  Future<void> replacePromptConditionPresetValues(
      int presetId, List<PromptConditionPresetValue> values) async {
    final rows = [
      for (final value in values)
        value.toMap()..remove('id')..['preset_id'] = presetId,
    ];
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('prompt_condition_preset_values',
          where: 'preset_id = ?', whereArgs: [presetId]);
      for (final row in rows) {
        await txn.insert('prompt_condition_preset_values', row);
      }
    });
  }

  Future<void> deletePromptConditionPresetValuesByPreset(int presetId) async {
    final db = await database;
    await db.delete(
      'prompt_condition_preset_values',
      where: 'preset_id = ?',
      whereArgs: [presetId],
    );
  }

  // ==================== 채팅방 CRUD ====================

  Future<ChatDefaults> readChatDefaults(int characterId) async =>
      ChatDefaults.read(await database, characterId);

  Future<ChatRoom> prepareNewChat(int characterId, {int? personaId, int? scenarioId}) async {
    final prefs = await SharedPreferences.getInstance();
    return (await database).transaction((tx) async {
      final defaults = await ChatDefaults.read(tx, characterId);
      return defaults.prepare(tx,
          defaultPinCount: prefs.getInt('default_auto_pin_by_message_count') ?? 10,
          personaId: personaId, scenarioId: scenarioId);
    });
  }

  Future<int> createChatRoom(ChatRoom chatRoom) async {
    final db = await database;
    final map = chatRoom.toMap();
    map.remove('id');
    return await db.insert('chat_rooms', map);
  }

  static const int agentCharacterId = -1;

  Future<int> getOrCreateAgentChatRoom() async {
    final db = await database;
    final maps = await db.query(
      'chat_rooms',
      where: 'character_id = ?',
      whereArgs: [agentCharacterId],
      limit: 1,
    );

    if (maps.isNotEmpty) {
      return maps.first['id'] as int;
    }

    final chatRoom = ChatRoom(
      characterId: agentCharacterId,
      name: 'Flan Agent',
    );

    final map = chatRoom.toMap();
    map.remove('id');
    return await db.insert('chat_rooms', map);
  }

  Future<ChatRoom?> readChatRoom(int id) async {
    final db = await database;
    final maps = await db.query(
      'chat_rooms',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return ChatRoom.fromMap(maps.first);
    }
    return null;
  }

  Future<List<ChatRoom>> readChatRoomsByCharacter(int characterId) async {
    final db = await database;
    final result = await db.query(
      'chat_rooms',
      where: 'character_id = ?',
      whereArgs: [characterId],
      orderBy: 'updated_at DESC',
    );
    return result.map((map) => ChatRoom.fromMap(map)).toList();
  }

  /// Only persist the fields edited by this caller. Token totals are derived
  /// from messages and may already have changed on a different async path.
  Future<int> updateChatRoom(ChatRoom chatRoom, {ChatRoom? previous}) async {
    final values = chatRoom.toMap()
      ..remove('id')
      ..remove('created_at')
      ..remove('branch_parent_id')
      ..remove('branch_message_id')
      ..remove('branch_position')
      ..remove('total_token_count');
    if (previous != null) {
      if (previous.id != chatRoom.id) throw ArgumentError('Different rooms');
      final before = previous.toMap();
      values.removeWhere((key, value) => before[key] == value);
    }
    if (values.isEmpty) return 0;
    final db = await database;
    return db.update('chat_rooms', values,
        where: 'id = ?', whereArgs: [chatRoom.id]);
  }

  /// A just-opened room can have a draft or published posts before its first turn.
  Future<void> discardEmptyRoom(int id) async {
    await (await database).transaction((tx) async {
      final rooms = await tx.rawQuery('''
        SELECT id FROM chat_rooms WHERE id=? AND chat_draft IS NULL
          AND community_draft IS NULL AND memo='' AND summary=''
          AND NOT EXISTS (SELECT 1 FROM trash_items WHERE room_id=chat_rooms.id)
          AND NOT EXISTS (SELECT 1 FROM chat_messages WHERE chat_room_id=chat_rooms.id)
          AND NOT EXISTS (SELECT 1 FROM community_posts WHERE chat_room_id=chat_rooms.id)
          AND NOT EXISTS (SELECT 1 FROM diary_entries WHERE chat_room_id=chat_rooms.id)
          AND NOT EXISTS (SELECT 1 FROM news_articles WHERE chat_room_id=chat_rooms.id)
      ''', [id]);
      if (rooms.isNotEmpty) await _deleteRoom(tx, id);
    });
  }

  Future<int> deleteChatRoom(int id) async {
    if (id <= 0) return 0;
    final db = await database;
    return db.transaction((txn) => _deleteRoom(txn, id));
  }

  // Foreign keys are not enforced on existing databases. Keep the global
  // summary preferences (room 0) independent of actual room deletions.
  Future<int> _deleteRoom(Transaction txn, int id) async {
    if (id <= 0) return 0;
    await _deleteRoomPosts(txn, id);
    for (final table in [
      'chat_message_metadata',
      'chat_summaries',
      'chat_messages',
      'chat_logs',
      'auto_summary_settings',
      'news_articles',
      'agent_entries',
      'diary_entries',
    ]) {
      await txn.delete(table, where: 'chat_room_id = ?', whereArgs: [id]);
    }
    // A branch owns an independent copy. Preserve its original position
    // while detaching the deleted parent, including on older databases.
    await txn.update('chat_rooms', {
      'branch_parent_id': null, 'branch_message_id': null,
    }, where: 'branch_parent_id = ?', whereArgs: [id]);
    return txn.delete('chat_rooms', where: 'id = ?', whereArgs: [id]);
  }

  // ==================== 채팅 메시지 CRUD ====================

  Future<String> readChatDraft(int room) async {
    final rows = await (await database).query('chat_rooms',
        columns: ['chat_draft'], where: 'id=?', whereArgs: [room]);
    return rows.firstOrNull?['chat_draft'] as String? ?? '';
  }

  Future<void> saveChatDraft(int room, String text) async {
    await (await database).update('chat_rooms',
        {'chat_draft': text.isEmpty ? null : text},
        where: 'id=?', whereArgs: [room]);
  }

  /// Sending from a route that has already closed must still consume its
  /// draft. A later draft, a retry, or a failed insert must leave it intact.
  Future<int> saveOutgoingMessage(ChatMessage message, String draft,
      Iterable<int> favorites, {RisuScript? cardScript, ChatRoom? sentWith}) async {
    final room = message.chatRoomId;
    return (await database).transaction((tx) async {
      final rows = await tx.query('chat_rooms',
          columns: ['character_id', if (sentWith == null) ...ChatDefaults.fields],
          where: 'id=?', whereArgs: [room]);
      if (rows.isEmpty) throw StateError('Missing room');
      if (sentWith != null && (sentWith.id != room ||
          sentWith.characterId != rows.single['character_id'])) {
        throw ArgumentError('Settings from another room');
      }
      final data = message.toMap()..remove('id');
      var id = message.id;
      if (id == null) {
        id = await tx.insert('chat_messages', data);
        if (cardScript != null) {
          await RisuState.apply(tx, room, cardScript, 'onInput', message: message.content);
        }
      } else if (await tx.update('chat_messages', data,
          where: 'id=? AND chat_room_id=? AND role=?',
          whereArgs: [id, room, 'user']) != 1) {
        throw StateError('Missing user message');
      }
      if (message.role == MessageRole.user) {
        await ChatDefaults.remember(tx, sentWith?.toMap() ?? rows.single);
      }
      await tx.update('chat_rooms', {'chat_draft': null},
          where: 'id=? AND chat_draft=?', whereArgs: [room, draft]);
      for (final post in favorites) {
        await tx.update('community_posts', {
          'favorite_used': 1,
          'favorite_used_at': DateTime.now().toIso8601String(),
        },
            where: 'id=? AND chat_room_id=?', whereArgs: [post, room]);
      }
      return id;
    });
  }

  Future<int> createChatMessage(ChatMessage message) async {
    final db = await database;
    final map = message.toMap();
    map.remove('id');
    return await db.insert('chat_messages', map);
  }

  /// Commit the reply and its derived data together. A retry after a failed
  /// metadata write must not append a second reply or lose the old version.
  Future<({int id, bool pinned})> saveGeneratedReply(
    ChatMessage reply, {
    required int userId,
    required int? pinInterval,
    ChatMessage? original,
    RisuScript? cardScript,
  }) async {
    final room = reply.chatRoomId;
    return (await database).transaction((tx) async {
      final destination = await GenerationDestination.room(tx, room);
      if (destination == null) throw StateError('Missing room');
      // The request captured the source before sending. It may no longer be
      // visible, but an ID belonging to another room must never be accepted.
      final otherRoom = await tx.rawQuery(
        'SELECT id FROM chat_messages WHERE id=? AND chat_room_id<>? '
        'UNION ALL SELECT id FROM trash_chat_messages WHERE id=? AND chat_room_id<>?',
        [userId, room, userId, room],
      );
      if (otherRoom.isNotEmpty) throw StateError('Wrong source room');

      final messages = destination.table('chat_messages');
      final metadataTable = destination.table('chat_message_metadata');
      int? updatedId;
      if (original != null) {
        if (original.chatRoomId != room) throw StateError('Wrong reply room');
        final changed = await tx.update(
          messages, reply.toMap()..remove('id'),
          where: 'id=? AND chat_room_id=? AND content=? AND version_index=?${destination.scope}',
          whereArgs: [original.id!, room, original.content, original.versionIndex],
        );
        if (changed == 1) {
          updatedId = original.id;
          await tx.delete(metadataTable,
              where: 'chat_message_id=?${destination.scope}', whereArgs: [updatedId]);
        } else if ((await tx.query(messages, columns: ['id'],
            where: 'id=?${destination.scope}', whereArgs: [original.id])).isNotEmpty) {
          throw StateError('Reply changed while generating');
        }
      }
      final int id;
      if (updatedId == null) {
        // A deleted regeneration target stays deleted. Publish just the new
        // answer, without copying the old version history into the room.
        final fresh = original == null ? reply : ChatMessage(
          chatRoomId: room,
          role: MessageRole.assistant,
          content: reply.content,
          tokenCount: reply.tokenCount,
          modelId: reply.modelId,
          usageMetadata: reply.usageMetadata,
          emotion: reply.emotion,
          createdAt: reply.editedAt ?? DateTime.now(),
        );
        id = await destination.insert(tx, 'chat_messages', fresh.toMap()..remove('id'));
        if (cardScript != null) {
          await RisuState.apply(tx, room, cardScript, 'onOutput',
              message: reply.content, destination: destination);
        }
      } else {
        id = updatedId;
      }
      final metadata = MetadataParser.buildMetadata(
        chatMessageId: id,
        chatRoomId: room,
        content: reply.content,
        previous: await _latestMetadata(tx, room, destination),
      );
      final pinned = pinInterval != null && pinInterval > 0 &&
          await _countSincePin(tx, room, destination) >= pinInterval;
      // The archive mirrors columns but has no defaults of its own.
      final fields = (pinned ? metadata.copyWith(isPinned: true) : metadata).toMap()
        ..remove('id')
        ..['agent_summarized'] = 0;
      await destination.insert(tx, 'chat_message_metadata', fields);
      await refreshRoomTokens(tx, room,
          markUpdated: updatedId == null, destination: destination);
      return (id: id, pinned: pinned);
    });
  }

  Future<ChatMessage?> readChatMessage(int id) async {
    final db = await database;
    final maps = await db.query(
      'chat_messages',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return ChatMessage.fromMap(maps.first);
    }
    return null;
  }

  Future<List<ChatMessage>> readChatMessagesByChatRoom(int chatRoomId) async {
    final db = await database;
    final result = await db.query(
      'chat_messages',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at ASC, id ASC',
    );
    return result.map((map) => ChatMessage.fromMap(map)).toList();
  }

  Future<ChatMessage?> readLastChatMessage(int chatRoomId) async {
    final db = await database;
    final result = await db.query(
      'chat_messages',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at DESC, id DESC',
      limit: 1,
    );
    if (result.isEmpty) return null;
    return ChatMessage.fromMap(result.first);
  }

  /// Returns the last message whose content is not empty after removing metadata tags.
  Future<ChatMessage?> readLastDisplayableChatMessage(int chatRoomId) async {
    final db = await database;
    final result = await db.query(
      'chat_messages',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at DESC, id DESC',
      limit: 20,
    );
    if (result.isEmpty) return null;
    for (final map in result) {
      final message = ChatMessage.fromMap(map);
      final displayContent = MetadataParser.removeMetadataTags(message.content);
      if (displayContent.isNotEmpty) return message;
    }
    return ChatMessage.fromMap(result.first);
  }

  Future<int> countAssistantMessages(int chatRoomId) async {
    final db = await database;
    final result = await db.rawQuery(
      "SELECT COUNT(*) FROM chat_messages WHERE chat_room_id = ? AND role = 'assistant'",
      [chatRoomId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<({List<ChatRoomSummary> summaries, int queriedCount})> readChatRoomSummaries({int? characterId, int? limit, int? offset}) async {
    final db = await database;
    final List<Map<String, dynamic>> maps;
    if (characterId != null) {
      maps = await db.query(
        'chat_rooms',
        where: 'character_id = ?',
        whereArgs: [characterId],
        orderBy: 'updated_at DESC',
        limit: limit,
        offset: offset,
      );
    } else {
      maps = await db.query(
        'chat_rooms',
        orderBy: 'updated_at DESC',
        limit: limit,
        offset: offset,
      );
    }
    final chatRooms = maps.map((map) => ChatRoom.fromMap(map)).toList();

    final List<ChatRoomSummary> summaries = [];
    for (final (summariesIndex, chatRoom) in chatRooms.indexed) {
      final results = await Future.wait([
        readCharacter(chatRoom.characterId),
        readCoverImages(chatRoom.characterId),
        readLastDisplayableChatMessage(chatRoom.id!),
        countAssistantMessages(chatRoom.id!),
      ]);

      final character = results[0] as Character?;
      if (character == null) continue;

      final coverImages = results[1] as List<CoverImage>;
      summaries.add(ChatRoomSummary(
        chatRoom: chatRoom,
        draft: maps[summariesIndex]['chat_draft'] as String?,
        character: character,
        coverImage: coverImages.isNotEmpty ? coverImages.first : null,
        lastMessage: results[2] as ChatMessage?,
        messageCount: results[3] as int,
        tokenCount: chatRoom.totalTokenCount,
      ));
    }
    return (summaries: summaries, queriedCount: chatRooms.length);
  }

  Future<List<ChatMessage>> readRecentAssistantMessages(int chatRoomId, int count) async {
    final db = await database;
    final result = await db.query(
      'chat_messages',
      where: "chat_room_id = ? AND role = 'assistant'",
      whereArgs: [chatRoomId],
      orderBy: 'created_at DESC, id DESC',
      limit: count,
    );
    return result.reversed.map((map) => ChatMessage.fromMap(map)).toList();
  }

  Future<List<ChatMessage>> readChatMessagesRecent(int chatRoomId, int count) async {
    final db = await database;
    final limit = count * 2;
    final result = await db.query(
      'chat_messages',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    return result.reversed.map((map) => ChatMessage.fromMap(map)).toList();
  }

  Future<List<ChatMessage>> readChatMessagesMiddle(int chatRoomId, int start, int end) async {
    final db = await database;
    final offset = (start - 1) * 2;
    final limit = (end - start + 1) * 2;
    final result = await db.rawQuery(
      'SELECT * FROM chat_messages WHERE chat_room_id = ? ORDER BY created_at DESC LIMIT ? OFFSET ?',
      [chatRoomId, limit, offset],
    );
    return result.reversed.map((map) => ChatMessage.fromMap(map)).toList();
  }

  Future<List<ChatMessage>> readChatMessagesOld(int chatRoomId, int recentExcludeCount) async {
    final db = await database;
    final excludeCount = recentExcludeCount * 2;
    final total = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM chat_messages WHERE chat_room_id = ?',
      [chatRoomId],
    )) ?? 0;
    final take = total - excludeCount;
    if (take <= 0) return [];
    final result = await db.query(
      'chat_messages',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at ASC, id ASC',
      limit: take,
    );
    return result.map((map) => ChatMessage.fromMap(map)).toList();
  }

  Future<int> updateChatMessage(ChatMessage message) async {
    final db = await database;
    return await db.update(
      'chat_messages',
      message.toMap(),
      where: 'id = ?',
      whereArgs: [message.id],
    );
  }

  Future<int> updateChatMessageEmotion(int id, String? emotion) async {
    return GenerationDestination.updateResult(
        await database, 'chat_messages', id, {'emotion': emotion});
  }

  Future<int> deleteChatMessage(int id) async {
    if (id <= 0) return 0;
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query('chat_messages', columns: ['chat_room_id'],
          where: 'id = ?', whereArgs: [id]);
      if (rows.isEmpty) return 0;
      final roomId = rows.single['chat_room_id'] as int;
      await txn.delete('chat_message_metadata',
          where: 'chat_message_id = ?', whereArgs: [id]);
      await txn.delete('chat_summaries',
          where: 'start_pin_message_id = ? OR end_pin_message_id = ?',
          whereArgs: [id, id]);
      final deleted = await txn.delete('chat_messages',
          where: 'id = ?', whereArgs: [id]);
      await refreshRoomTokens(txn, roomId);
      return deleted;
    });
  }

  Future<void> refreshRoomTokens(DatabaseExecutor db, int roomId,
      {bool markUpdated = false,
      GenerationDestination destination = GenerationDestination.live}) async {
    await db.rawUpdate('''
      UPDATE ${destination.table('chat_rooms')}
         SET total_token_count = (SELECT COALESCE(SUM(token_count), 0)
                                    FROM ${destination.table('chat_messages')}
                                   WHERE chat_room_id = ?${destination.scope})
             ${markUpdated ? ', updated_at = ?' : ''}
       WHERE id = ?
    ''', [roomId, if (markUpdated) DateTime.now().toIso8601String(), roomId]);
  }

  Future<void> updateChatRoomTotalTokenCount(int chatRoomId,
      {bool markUpdated = false}) async {
    await refreshRoomTokens(await database, chatRoomId, markUpdated: markUpdated);
  }

  // ==================== 채팅 로그 CRUD ====================

  Future<List<RequestUsage>> requestUsage() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT type, COUNT(*) AS attempts, SUM(1-request_ok) AS failures,
        SUM(input_tokens) AS input, SUM(output_tokens) AS output,
        AVG(elapsed_ms) AS mean, SUM(estimated_cost) AS cost,
        COUNT(estimated_cost) AS priced
      FROM chat_logs WHERE request_ok IS NOT NULL
      GROUP BY type ORDER BY MAX(timestamp) DESC, type
    ''');
    return rows.map(RequestUsage.fromRow).toList();
  }

  Future<int> createChatLog(ChatLog log, {RequestMeasurement? measurement}) async {
    final db = await database;
    final map = log.toMap();
    if (measurement != null) map.addAll(measurement.toMap());
    map.remove('id');
    final room = log.chatRoomId;
    if (room == null) return db.insert('chat_logs', map);
    return db.transaction((tx) async {
      // Deleting a room also deletes its API logs. A late request must not
      // write the removed conversation back into the live log viewer.
      final active = await tx.query('chat_rooms',
          columns: ['id'], where: 'id=?', whereArgs: [room]);
      if (active.isEmpty) return 0;
      return tx.insert('chat_logs', map);
    });
  }

  static const _chatLogListColumns = [
    'id', 'timestamp', 'type', 'chat_room_id', 'character_id', 'model_name',
  ];

  Future<List<ChatLog>> readAllChatLogs() async {
    final db = await database;
    final result = await db.query(
      'chat_logs',
      columns: _chatLogListColumns,
      orderBy: 'timestamp DESC',
    );
    return result.map((map) => ChatLog.fromMap(map)).toList();
  }

  Future<List<ChatLog>> readChatLogsPaged({
    required int limit,
    required int offset,
  }) async {
    final db = await database;
    final result = await db.query(
      'chat_logs',
      columns: _chatLogListColumns,
      orderBy: 'timestamp DESC',
      limit: limit,
      offset: offset,
    );
    return result.map((map) => ChatLog.fromMap(map)).toList();
  }

  Future<ChatLog?> readChatLog(int id) async {
    final db = await database;
    final result = await db.query(
      'chat_logs',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (result.isEmpty) return null;
    return ChatLog.fromMap(result.first);
  }

  Future<List<ChatLog>> readChatLogsByChatRoom(int chatRoomId) async {
    final db = await database;
    final result = await db.query(
      'chat_logs',
      columns: _chatLogListColumns,
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'timestamp DESC',
    );
    return result.map((map) => ChatLog.fromMap(map)).toList();
  }

  Future<List<ChatLog>> readChatLogsByCharacter(int characterId) async {
    final db = await database;
    final result = await db.query(
      'chat_logs',
      columns: _chatLogListColumns,
      where: 'character_id = ?',
      whereArgs: [characterId],
      orderBy: 'timestamp DESC',
    );
    return result.map((map) => ChatLog.fromMap(map)).toList();
  }

  Future<int> deleteChatLog(int id) async {
    final db = await database;
    return await db.delete(
      'chat_logs',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteAllChatLogs() async {
    final db = await database;
    return await db.delete('chat_logs');
  }

  Future<int> deleteOldChatLogs() async {
    final db = await database;
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    return await db.delete(
      'chat_logs',
      where: 'timestamp < ?',
      whereArgs: [cutoff.toIso8601String()],
    );
  }

  // ==================== 채팅 메시지 메타데이터 CRUD ====================

  Future<int> createChatMessageMetadata(ChatMessageMetadata metadata) async {
    final db = await database;
    final map = metadata.toMap();
    map.remove('id');
    return await db.insert('chat_message_metadata', map);
  }

  Future<ChatMessageMetadata?> readChatMessageMetadataByMessage(int chatMessageId) async {
    final db = await database;
    final maps = await db.query(
      'chat_message_metadata',
      where: 'chat_message_id = ?',
      whereArgs: [chatMessageId],
      limit: 1,
    );

    if (maps.isNotEmpty) {
      return ChatMessageMetadata.fromMap(maps.first);
    }
    return null;
  }

  Future<List<ChatMessageMetadata>> readChatMessageMetadataByChatRoom(int chatRoomId) async {
    final db = await database;
    final result = await db.query(
      'chat_message_metadata',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at ASC',
    );
    return result.map((map) => ChatMessageMetadata.fromMap(map)).toList();
  }

  Future<ChatMessageMetadata?> readLatestChatMessageMetadata(int chatRoomId) async =>
      _latestMetadata(await database, chatRoomId);

  Future<ChatMessageMetadata?> _latestMetadata(DatabaseExecutor db, int chatRoomId,
      [GenerationDestination destination = GenerationDestination.live]) async {
    final maps = await db.query(
      destination.table('chat_message_metadata'),
      where: 'chat_room_id = ?${destination.scope}',
      whereArgs: [chatRoomId],
      orderBy: 'created_at DESC',
      limit: 1,
    );

    if (maps.isNotEmpty) {
      return ChatMessageMetadata.fromMap(maps.first);
    }
    return null;
  }

  Future<List<ChatMessageMetadata>> getChatMessageMetadataList(int chatRoomId) async {
    final db = await database;
    final maps = await db.query(
      'chat_message_metadata',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at ASC',
    );
    return maps.map((map) => ChatMessageMetadata.fromMap(map)).toList();
  }

  Future<int> updateChatMessageMetadata(ChatMessageMetadata metadata) async {
    final db = await database;
    return await db.update(
      'chat_message_metadata',
      metadata.toMap(),
      where: 'id = ?',
      whereArgs: [metadata.id],
    );
  }

  /// Pins of a chat room in message order, with whether the agent summary
  /// has covered the range ending at each.
  Future<List<({int metadataId, int messageId, bool agentSummarized})>>
      getAgentSummaryPins(int chatRoomId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT m.id AS metadata_id, m.chat_message_id, m.agent_summarized
      FROM chat_message_metadata m
      JOIN chat_messages c ON c.id = m.chat_message_id
      WHERE m.chat_room_id = ? AND m.is_pinned = 1
      ORDER BY c.created_at ASC, c.id ASC
    ''', [chatRoomId]);
    return [
      for (final row in rows)
        (
          metadataId: row['metadata_id'] as int,
          messageId: row['chat_message_id'] as int,
          agentSummarized: (row['agent_summarized'] as int? ?? 0) == 1,
        ),
    ];
  }

  Future<void> markPinsAgentSummarized(List<int> metadataIds) async {
    if (metadataIds.isEmpty) return;
    final db = await database;
    final placeholders = List.filled(metadataIds.length, '?').join(', ');
    await db.transaction((tx) async {
      for (final table in ['chat_message_metadata', 'trash_chat_message_metadata']) {
        await tx.rawUpdate(
          'UPDATE $table SET agent_summarized = 1 WHERE id IN ($placeholders)',
          metadataIds,
        );
      }
    });
  }

  Future<int> countMetadataSinceLastPin(int chatRoomId) async =>
      _countSincePin(await database, chatRoomId);

  Future<int> _countSincePin(DatabaseExecutor db, int chatRoomId,
      [GenerationDestination destination = GenerationDestination.live]) async {
    final table = destination.table('chat_message_metadata');
    final scope = 'chat_room_id = ?${destination.scope}';
    final lastPin = await db.query(
      table,
      columns: ['created_at'],
      where: '$scope AND is_pinned = 1',
      whereArgs: [chatRoomId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    final result = await db.rawQuery(
      'SELECT COUNT(*) FROM $table WHERE $scope'
      '${lastPin.isEmpty ? '' : ' AND created_at > ?'}',
      [chatRoomId, if (lastPin.isNotEmpty) lastPin.first['created_at']],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<int> deleteChatMessageMetadata(int id) async {
    final db = await database;
    return await db.delete(
      'chat_message_metadata',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteChatMessageMetadataByMessage(int chatMessageId) async {
    final db = await database;
    return await db.delete(
      'chat_message_metadata',
      where: 'chat_message_id = ?',
      whereArgs: [chatMessageId],
    );
  }

  Future<int> countPinnedMetadataByChatRoom(int chatRoomId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM chat_message_metadata WHERE chat_room_id = ? AND is_pinned = 1',
      [chatRoomId],
    );
    return result.first['cnt'] as int;
  }

  Future<ChatMessageMetadata?> readPinnedMetadataForScene(int chatRoomId, int sceneIndex) async {
    final db = await database;
    final result = await db.query(
      'chat_message_metadata',
      where: 'chat_room_id = ? AND is_pinned = 1',
      whereArgs: [chatRoomId],
      orderBy: 'created_at ASC',
      limit: 1,
      offset: sceneIndex,
    );
    if (result.isNotEmpty) {
      return ChatMessageMetadata.fromMap(result.first);
    }
    return null;
  }

  // ==================== 자동 요약 설정 CRUD ====================

  Future<int> createAutoSummarySettings(AutoSummarySettings settings) async {
    final db = await database;
    final map = settings.toMap();
    map.remove('id');
    return await db.insert('auto_summary_settings', map);
  }

  Future<AutoSummarySettings?> getAutoSummarySettings(int chatRoomId) async {
    final db = await database;
    final result = await db.query(
      'auto_summary_settings',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
    );
    if (result.isNotEmpty) {
      return AutoSummarySettings.fromMap(result.first);
    }
    return null;
  }

  Future<int> updateAutoSummarySettings(AutoSummarySettings settings) async {
    final db = await database;
    return await db.update(
      'auto_summary_settings',
      settings.toMap(),
      where: 'id = ?',
      whereArgs: [settings.id],
    );
  }

  Future<int> deleteAutoSummarySettings(int id) async {
    final db = await database;
    return await db.delete(
      'auto_summary_settings',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== 채팅 요약 CRUD ====================

  Future<int> createChatSummary(ChatSummary summary, {bool replaceExisting = false}) async {
    return (await database).transaction((tx) async {
      final destination = await GenerationDestination.summary(
          tx, summary.chatRoomId, summary.startPinMessageId, summary.endPinMessageId);
      final fields = summary.toMap()..remove('id');
      if (replaceExisting) {
        // Regeneration targets a specific summary. "Summarize up to" instead
        // targets the existing summary ending at this pin, if there is one.
        final table = destination.table('chat_summaries');
        final key = summary.id == null ? 'end_pin_message_id' : 'id';
        final rows = await tx.query(table,
            columns: ['id'],
            where: 'chat_room_id=? AND $key=?${destination.scope}',
            whereArgs: [summary.chatRoomId, summary.id ?? summary.endPinMessageId],
            orderBy: 'created_at ASC, id ASC', limit: 1);
        if (rows.isNotEmpty) {
          final id = rows.single['id'] as int;
          await tx.update(table, fields..remove('created_at'),
              where: 'id=?', whereArgs: [id]);
          return id;
        }
      }
      return destination.insert(tx, 'chat_summaries', fields);
    });
  }

  Future<List<ChatSummary>> getChatSummaries(int chatRoomId) async {
    final db = await database;
    final result = await db.query(
      'chat_summaries',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'created_at ASC',
    );
    return result.map((map) => ChatSummary.fromMap(map)).toList();
  }

  Future<ChatSummary?> getChatSummary(int id) async {
    final db = await database;
    final result = await db.query(
      'chat_summaries',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (result.isNotEmpty) {
      return ChatSummary.fromMap(result.first);
    }
    return null;
  }

  Future<int> updateChatSummary(ChatSummary summary) async {
    return GenerationDestination.updateResult(
        await database, 'chat_summaries', summary.id!, summary.toMap());
  }

  Future<int> deleteChatSummary(int id) async {
    final db = await database;
    return await db.delete(
      'chat_summaries',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== Agent 엔트리 CRUD ====================

  Future<int> createAgentEntry(AgentEntry entry) async {
    return (await database).transaction((tx) async {
      final destination = await GenerationDestination.room(tx, entry.chatRoomId);
      if (destination == null) throw StateError('Missing room');
      return destination.insert(tx, 'agent_entries', entry.toMap()..remove('id'));
    });
  }

  Future<List<AgentEntry>> getAgentEntries(
    int chatRoomId, {
    AgentEntryType? type,
    bool? isActive,
  }) async {
    final db = await database;
    String where = 'chat_room_id = ?';
    final whereArgs = <dynamic>[chatRoomId];

    if (type != null) {
      where += ' AND entry_type = ?';
      whereArgs.add(type.name);
    }
    if (isActive != null) {
      where += ' AND is_active = ?';
      whereArgs.add(isActive ? 1 : 0);
    }

    final result = await db.query(
      'agent_entries',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'created_at ASC',
    );
    return result.map((map) => AgentEntry.fromMap(map)).toList();
  }

  Future<AgentEntry?> getAgentEntryByName(
    int chatRoomId,
    String name,
    AgentEntryType type, {
    bool forMerge = false,
  }) async {
    final db = await database;
    Future<AgentEntry?> lookup(DatabaseExecutor db, String table) async {
      final result = await db.query(
        table,
        where: 'chat_room_id = ? AND name = ? AND entry_type = ?',
        whereArgs: [chatRoomId, name, type.name],
        limit: 1,
      );
      return result.isEmpty ? null : AgentEntry.fromMap(result.first);
    }
    if (!forMerge) return lookup(db, 'agent_entries');
    return db.transaction((tx) async {
      final destination = await GenerationDestination.room(tx, chatRoomId);
      if (destination == null) return null;
      return lookup(tx, destination.table('agent_entries'));
    });
  }

  Future<int> updateAgentEntry(AgentEntry entry) async {
    return GenerationDestination.updateResult(
        await database, 'agent_entries', entry.id!, entry.toMap());
  }

  Future<int> deleteAgentEntry(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.update('news_articles', {'agent_entry_id': null},
          where: 'agent_entry_id = ?', whereArgs: [id]);
      return txn.delete('agent_entries', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<int> setAgentEntryActive(int id, bool isActive) async {
    final db = await database;
    return await db.update(
      'agent_entries',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deactivateAllAgentEntries(int chatRoomId) async {
    final db = await database;
    return await db.update(
      'agent_entries',
      {
        'is_active': 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
    );
  }

  // ==================== 통계 ====================

  Future<List<Map<String, dynamic>>> getMessageStatsByDateAndModel({
    DateTime? from,
    DateTime? to,
  }) async {
    final db = await database;

    String whereClause =
        "role = 'assistant' AND usage_metadata IS NOT NULL AND model_id IS NOT NULL";
    final whereArgs = <dynamic>[];

    if (from != null) {
      whereClause += ' AND created_at >= ?';
      whereArgs.add(from.toIso8601String());
    }
    if (to != null) {
      whereClause += ' AND created_at <= ?';
      whereArgs.add(to.toIso8601String());
    }

    return await db.rawQuery(
      '''
      SELECT
        strftime('%Y-%m-%d', created_at) as date,
        model_id,
        COUNT(*) as message_count,
        SUM(COALESCE(json_extract(usage_metadata, '\$.promptTokenCount'), 0)) as prompt_tokens,
        SUM(COALESCE(json_extract(usage_metadata, '\$.candidatesTokenCount'), 0)) as output_tokens,
        SUM(COALESCE(json_extract(usage_metadata, '\$.cachedContentTokenCount'), 0)) as cached_tokens,
        SUM(COALESCE(json_extract(usage_metadata, '\$.thoughtsTokenCount'), 0)) as thinking_tokens
      FROM chat_messages
      WHERE $whereClause
      GROUP BY date, model_id
      ORDER BY date DESC, model_id
    ''',
      whereArgs.isNotEmpty ? whereArgs : null,
    );
  }

  // ==================== 백업 및 복구 ====================

  Future<String> getDatabaseFilePath() async {
    final dbPath = await getDatabasesPath();
    return join(dbPath, 'flan.db');
  }

  /// Run migrations on an isolated copy before touching live data.
  Future<Database> openBackupCopy(String path) => openDatabase(
    path,
    singleInstance: false,
    version: schemaVersion,
    onCreate: (_, __) async => throw const FormatException('Invalid Flan database'),
    onUpgrade: _upgradeDB,
  );

  Future<void> closeDatabase() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }

  Future<void> reopenDatabase() async {
    await closeDatabase();
    _database = await _initDB('flan.db');
  }

  // ==================== 프롬프트 JSON 임포트 ====================

  Future<int> insertChatPromptFromJson(
    ChatPrompt prompt,
    Map<String, dynamic> jsonData,
  ) async {
    return PromptPersistence(await database).insertFromJson(prompt, jsonData);
  }

  // ==================== 커뮤니티 CRUD ====================

  Future<int> createCommunityPost(CommunityPost post) async {
    final db = await database;
    final map = post.toMap();
    map.remove('id');
    return await db.insert('community_posts', map);
  }

  Future<int> createCommunityComment(CommunityComment comment) async {
    final db = await database;
    final map = comment.toMap();
    map.remove('id');
    return await db.insert('community_comments', map);
  }

  Future<List<CommunityPost>> readCommunityPosts(int chatRoomId) async {
    final db = await database;

    final postMaps = await db.query(
      'community_posts',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      // Newest posted first; `time` is the story time shown on the post,
      // which need not follow posting order.
      orderBy: 'created_at DESC, id DESC',
    );
    final posts = postMaps.map((m) => CommunityPost.fromMap(m)).toList();

    if (posts.isEmpty) return posts;

    final postIds = posts.map((p) => p.id!).toList();
    final placeholders = List.filled(postIds.length, '?').join(', ');
    final commentMaps = await db.rawQuery(
      'SELECT * FROM community_comments WHERE post_id IN ($placeholders)',
      postIds,
    );
    final comments = commentMaps.map((m) => CommunityComment.fromMap(m)).toList();

    for (final post in posts) {
      post.comments = comments.where((c) => c.postId == post.id).toList();
    }

    return posts;
  }

  /// Rewrites only the given text columns of one row, e.g. after the user
  /// fixes a typo in a generated post, comment, diary entry or article.
  Future<void> _updateText(
    String table,
    int id,
    Map<String, String> values,
  ) async {
    final db = await database;
    await db.update(table, values, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateCommunityPostText(
    int id, {
    required String author,
    required String title,
    required String content,
  }) =>
      _updateText('community_posts', id,
          {'author': author, 'title': title, 'content': content});

  Future<void> updateCommunityCommentText(
    int id, {
    required String author,
    required String content,
  }) =>
      _updateText('community_comments', id, {'author': author, 'content': content});

  Future<void> updateDiaryEntryText(
    int id, {
    required String title,
    required String content,
  }) =>
      _updateText('diary_entries', id, {'title': title, 'content': content});

  Future<void> updateNewsArticleText(
    int id, {
    required String title,
    required String content,
  }) =>
      _updateText('news_articles', id, {'title': title, 'content': content});

  Future<void> deleteCommunityComment(int commentId) async {
    final db = await database;
    await db.delete('community_comments', where: 'id = ?', whereArgs: [commentId]);
  }

  Future<void> deleteCommunityPost(int postId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('community_comments', where: 'post_id = ?', whereArgs: [postId]);
      await txn.delete('community_posts', where: 'id = ?', whereArgs: [postId]);
    });
  }

  Future<void> _deleteRoomPosts(Transaction txn, int chatRoomId) async {
    await txn.delete('community_comments',
        where: 'post_id IN (SELECT id FROM community_posts WHERE chat_room_id = ?)',
        whereArgs: [chatRoomId]);
    await txn.delete('community_posts',
        where: 'chat_room_id = ?', whereArgs: [chatRoomId]);
  }

  Future<void> deleteCommunityPosts(int chatRoomId) async {
    final db = await database;
    await db.transaction((txn) => _deleteRoomPosts(txn, chatRoomId));
  }

  Future<void> togglePostFavorite(int postId, bool isFavorited) async {
    final db = await database;
    await db.update(
      'community_posts',
      {
        'is_favorited': isFavorited ? 1 : 0,
        'favorited_at': isFavorited ? DateTime.now().toIso8601String() : null,
      },
      where: 'id = ?',
      whereArgs: [postId],
    );
  }

  Future<List<CommunityPost>> readUnusedFavoritePosts(int chatRoomId) async {
    final db = await database;
    final maps = await db.query(
      'community_posts',
      where: 'chat_room_id = ? AND is_favorited = 1 AND favorite_used = 0',
      whereArgs: [chatRoomId],
      orderBy: 'time ASC',
    );
    final posts = maps.map((m) => CommunityPost.fromMap(m)).toList();

    if (posts.isNotEmpty) {
      final postIds = posts.map((p) => p.id!).toList();
      final placeholders = List.filled(postIds.length, '?').join(', ');
      final commentMaps = await db.rawQuery(
        'SELECT * FROM community_comments WHERE post_id IN ($placeholders)',
        postIds,
      );
      final comments = commentMaps.map((m) => CommunityComment.fromMap(m)).toList();
      for (final post in posts) {
        post.comments = comments.where((c) => c.postId == post.id).toList();
      }
    }

    return posts;
  }

  Future<void> markFavoritePostsAsUsed(List<int> postIds) async {
    if (postIds.isEmpty) return;
    final db = await database;
    final placeholders = List.filled(postIds.length, '?').join(', ');
    await db.rawUpdate(
      'UPDATE community_posts SET favorite_used = 1, favorite_used_at = ? WHERE id IN ($placeholders)',
      [DateTime.now().toIso8601String(), ...postIds],
    );
  }

  // ==================== 다이어리 CRUD ====================

  Future<int> createDiaryEntry(DiaryEntry entry) async {
    final db = await database;
    final map = entry.toMap();
    map.remove('id');
    return await db.insert('diary_entries', map);
  }

  /// Replace a day only if its entries still match what the user saw before
  /// generation. A late response must not overwrite edits or recreate a room.
  Future<bool> replaceDiaryDay({
    required int chatRoomId,
    required String date,
    required List<DiaryEntry> expected,
    required List<DiaryEntry> entries,
  }) async {
    if (entries.isEmpty ||
        entries.any((e) => e.chatRoomId != chatRoomId ||
            e.date != date || e.content.trim().isEmpty)) {
      throw ArgumentError('Invalid diary entries');
    }
    final db = await database;
    return db.transaction((txn) async {
      final destination = await GenerationDestination.room(txn, chatRoomId);
      if (destination == null) return false;
      final table = destination.table('diary_entries');
      final where = 'chat_room_id = ? AND date = ?${destination.scope}';
      final args = [chatRoomId, date];
      final rows = await txn.query(table, where: where, whereArgs: args);
      // Deleted entries need not come back. Protect every surviving entry
      // from being overwritten if it was edited or added during generation.
      final previous = {for (final entry in expected) entry.id: entry.toMap()};
      for (final row in rows) {
        final stored = DiaryEntry.fromMap(row);
        if (!mapEquals(previous[stored.id], stored.toMap())) return false;
      }
      await txn.delete(table, where: where, whereArgs: args);
      for (final entry in entries) {
        await destination.insert(txn, 'diary_entries', entry.toMap()..remove('id'));
      }
      return true;
    });
  }

  Future<List<DiaryEntry>> readDiaryEntries(int chatRoomId) async {
    final db = await database;
    final maps = await db.query(
      'diary_entries',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'date DESC, created_at DESC',
    );
    return maps.map((m) => DiaryEntry.fromMap(m)).toList();
  }

  Future<List<DiaryEntry>> readDiaryEntriesByDate(int chatRoomId, String date) async {
    final db = await database;
    final maps = await db.query(
      'diary_entries',
      where: 'chat_room_id = ? AND date = ?',
      whereArgs: [chatRoomId, date],
      orderBy: 'created_at ASC',
    );
    return maps.map((m) => DiaryEntry.fromMap(m)).toList();
  }

  Future<List<String>> readDiaryDates(int chatRoomId) async {
    final db = await database;
    final maps = await db.rawQuery(
      'SELECT DISTINCT date FROM diary_entries WHERE chat_room_id = ? ORDER BY date DESC',
      [chatRoomId],
    );
    return maps.map((m) => m['date'] as String).toList();
  }

  Future<void> deleteDiaryEntry(int id) async {
    final db = await database;
    await db.delete('diary_entries', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteDiaryEntries(int chatRoomId) async {
    final db = await database;
    await db.delete('diary_entries', where: 'chat_room_id = ?', whereArgs: [chatRoomId]);
  }

  // ==================== 뉴스 CRUD ====================

  Future<int> createNewsArticle(NewsArticle article) async {
    final db = await database;
    final map = article.toMap();
    map.remove('id');
    return await db.insert('news_articles', map);
  }

  Future<List<NewsArticle>> readNewsArticles(int chatRoomId) async {
    final db = await database;
    final maps = await db.query(
      'news_articles',
      where: 'chat_room_id = ?',
      whereArgs: [chatRoomId],
      orderBy: 'time DESC',
    );
    return maps.map((m) => NewsArticle.fromMap(m)).toList();
  }

  Future<List<int>> getNewsArticleAgentEntryIds(int chatRoomId) async {
    final db = await database;
    final maps = await db.rawQuery(
      'SELECT DISTINCT agent_entry_id FROM news_articles WHERE chat_room_id = ? AND agent_entry_id IS NOT NULL',
      [chatRoomId],
    );
    return maps.map((m) => m['agent_entry_id'] as int).toList();
  }

  Future<void> deleteNewsArticle(int id) async {
    final db = await database;
    await db.delete('news_articles', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteNewsArticles(int chatRoomId) async {
    final db = await database;
    await db.delete('news_articles', where: 'chat_room_id = ?', whereArgs: [chatRoomId]);
  }

  // ==================== 보조 프롬프트 ====================

  Future<List<AuxiliaryPrompt>> readPromptHistory(AuxiliaryPromptKey key, int id) async {
    final db = await database;
    final rows = await db.query('auxiliary_prompts',
        where: 'prompt_key = ?', whereArgs: [key.storageKey]);
    if (rows.isEmpty) return [];
    return AuxiliaryHistory.fromRow(rows.single,
        AuxiliaryCatalog.fromRow(rows.single)).versions(id);
  }

  Future<AuxiliaryCatalog?> readCatalog(AuxiliaryPromptKey key) async {
    final db = await database;
    // Generation never needs to read previous prompts.
    final rows = await db.query('auxiliary_prompts',
        columns: const ['id', 'prompt_key', 'content_native','content_english',
          'use_english','updated_at','role','is_output_format','additional_messages','generation','catalog','shared_prompt'],
        where: 'prompt_key = ?', whereArgs: [key.storageKey]);
    return rows.isEmpty ? null : AuxiliaryCatalog.fromRow(rows.single);
  }

  Future<AuxiliaryCatalog> updateCatalog(
    AuxiliaryPromptKey key,
    void Function(AuxiliaryCatalog) edit,
  ) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query('auxiliary_prompts',
          where: 'prompt_key = ?', whereArgs: [key.storageKey]);
      final catalog = AuxiliaryCatalog.fromRow(rows.single);
      final history = AuxiliaryHistory.fromRow(rows.single, catalog);
      final before = Map.of(catalog.named);
      edit(catalog);
      for (final e in before.entries) {
        final after = catalog.named[e.key];
        if (after == null) {
          history.remove(e.key);
        } else if (!identical(e.value.prompt, after.prompt)) {
          history.remember(e.key, e.value.prompt, after.prompt);
        }
      }
      await txn.update('auxiliary_prompts',
          {'catalog': catalog.encode(), 'revisions': history.encode()},
          where: 'prompt_key = ?', whereArgs: [key.storageKey]);
      return catalog;
    });
  }

  Future<AuxiliaryPrompt?> readAuxiliaryPromptByKey(String promptKey) async {
    final db = await database;
    final rows = await db.query(
      'auxiliary_prompts',
      where: 'prompt_key = ?',
      whereArgs: [promptKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AuxiliaryPrompt.fromMap(rows.first);
  }

  Future<void> seedAuxiliaryPrompt(AuxiliaryPrompt prompt) async {
    final db = await database;
    await db.insert(
      'auxiliary_prompts',
      prompt.toMap()..remove('id'),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> saveAuxiliaryPrompts(List<AuxiliaryPrompt> prompts, {bool clearSelections = false}) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final prompt in prompts) {
        final map = prompt.toMap()..remove('id');
        final rows = await txn.query('auxiliary_prompts',
            where: 'prompt_key = ?', whereArgs: [prompt.key.storageKey]);
        if (rows.isNotEmpty) {
          final catalog = AuxiliaryCatalog.fromRow({...rows.single, ...map});
          final history = AuxiliaryHistory.fromRow(rows.single, catalog);
          try {
            history.remember(0, AuxiliaryPrompt.fromMap(rows.single), prompt);
          } on FormatException {
            // A valid replacement can repair a malformed old body. Do not
            // propagate invalid messages into the revision list.
          }
          map['revisions'] = history.encode();
          if (clearSelections) {
            catalog.assign(null);
            catalog.assignments.clear();
            map['catalog'] = catalog.encode();
          }
        }
        final updated = await txn.update(
          'auxiliary_prompts',
          map,
          where: 'prompt_key = ?',
          whereArgs: [prompt.key.storageKey],
        );
        if (updated == 0) await txn.insert('auxiliary_prompts', map);
      }
    });
  }

  Future<int> upsertAuxiliaryPrompt(AuxiliaryPrompt prompt) async {
    await saveAuxiliaryPrompts([prompt]);
    return (await readAuxiliaryPromptByKey(prompt.key.storageKey))!.id!;
  }

  // ==================== 유틸리티 ====================

  Future<void> close() async {
    final db = await database;
    await db.close();
  }
}
