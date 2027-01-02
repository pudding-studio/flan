import 'dart:convert';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/character/character.dart';
import '../models/character/character_book_folder.dart';
import '../services/flan_character_file.dart';
import '../utils/card_fields.dart';
import '../utils/card_rules.dart';
import '../utils/lorebook_codec.dart';
import '../utils/risu_display.dart';

class ExternalModule {
  final String name;
  final JsonMap data;
  ExternalModule(this.name, this.data);

  static Future<ExternalModule> read(String filename, Uint8List bytes) async {
    JsonMap module = {}, card = {};
    if (filename.toLowerCase().endsWith('.charx')) {
      final archive = FlanCharacterFile.openArchive(bytes);
      final manifest = archive.findFile('card.json');
      if (manifest != null && manifest.size <= 4194304) {
        card = asObject(
          asObject(jsonDecode(utf8.decode(manifest.content)))['data'],
        );
      }
      final file = archive.findFile('module.risum');
      if (file != null && file.size <= 4194304) {
        module = asObject(await RisuDisplay.readModule(file.content));
      }
    } else {
      module = asObject(await RisuDisplay.readModule(bytes));
    }
    final ext = asObject(asObject(card['extensions'])['risuai']);
    Object? list(String key, Object? fallback) {
      final v = module[key];
      return v is List && v.isNotEmpty ? v : fallback;
    }

    final lore = list('lorebook', asObject(card['character_book'])['entries']);
    final books = LorebookCodec.read(
      lore,
      0,
      risu: identical(lore, module['lorebook']),
    );
    final rules = list('regex', ext['customScripts']);
    final triggers = list('trigger', ext['triggerscript']);
    final variables = textValue(
      module['defaultVariables'] ?? ext['defaultVariables'],
    );
    if (books.isEmpty &&
        (rules is! List || rules.isEmpty) &&
        (triggers is! List || triggers.isEmpty) &&
        variables.isEmpty) {
      throw const FormatException('No supported module content');
    }
    final title = textValue(module['name'] ?? card['name']);
    return ExternalModule(
      title.isEmpty ? p.basenameWithoutExtension(filename) : title,
      {
        'entries': LorebookCodec.write(books),
        if (rules is List) 'customScripts': rules,
        if (triggers is List) 'triggerscript': triggers,
        if (variables.isNotEmpty) 'defaultVariables': variables,
      },
    );
  }

  bool get usesRules => (data['customScripts'] as List? ?? const [])
      .whereType<Map>()
      .any((r) => r['type'] != 'editdisplay' && r['disabled'] != true);
}

class ActiveModules {
  final List<ExternalModule> modules;
  const ActiveModules(this.modules);
  List<CharacterBook> books(int characterId) => [
    for (final module in modules)
      ...LorebookCodec.read(module.data['entries'], characterId),
  ];

  RisuDisplay? display(Character character) {
    if (modules.isEmpty) {
      return character.risuDisplay == null
          ? null
          : RisuDisplay.parse(character.risuDisplay);
    }
    final base = RisuDisplay.extension(character.risuDisplay);
    final parts = [base, for (final module in modules) module.data];
    final encoded = RisuDisplay.encode({
      ...base,
      for (final k in ['customScripts', 'triggerscript'])
        k: [
          for (final part in parts)
            if (part[k] is List) ...part[k] as List,
        ],
      'defaultVariables': parts
          .map((m) => textValue(m['defaultVariables']))
          .where((s) => s.isNotEmpty)
          .join('\n'),
    });
    return encoded == null ? null : RisuDisplay.parse(encoded);
  }

  CardRules rules(Character character) {
    final rules = CardRules(character);
    for (final module in modules) {
      if (module.data['allowRules'] == true) {
        rules.addApprovedModule(module.data);
      }
    }
    return rules;
  }
}

/// Module definitions are shared, activation and order belong to one room.
/// The room column follows branches and trash through the regular row copy.
class ModuleLibrary {
  final Database db;
  const ModuleLibrary(this.db);
  static Future<void> create(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS external_modules (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, data TEXT NOT NULL)',
    );
  }

  Future<List<int>> selected(int room) async {
    final rows = await db.query(
      'chat_rooms',
      columns: ['module_ids'],
      where: 'id=?',
      whereArgs: [room],
    );
    final raw = rows.firstOrNull?['module_ids'];
    if (raw is! String || raw.isEmpty) return [];
    try {
      final value = jsonDecode(raw);
      if (value is List) return value.whereType<int>().toSet().toList();
    } on FormatException {
      // Damaged settings must not prevent a room from opening.
    }
    return [];
  }

  Future<void> select(int room, List<int> ids) async {
    await db.update(
      'chat_rooms',
      {'module_ids': jsonEncode(ids.toSet().toList())},
      where: 'id=?',
      whereArgs: [room],
    );
  }

  Future<int> add(ExternalModule module, {bool allowRules = false}) async {
    return db.insert('external_modules', {
      'name': module.name,
      'data': jsonEncode({...module.data, 'allowRules': allowRules}),
    });
  }

  Future<Map<int, String>> names() async {
    final rows = await db.query(
      'external_modules',
      columns: ['id', 'name'],
      orderBy: 'id',
    );
    return {for (final row in rows) row['id'] as int: row['name'] as String};
  }

  Future<void> delete(int id) async {
    await db.delete('external_modules', where: 'id=?', whereArgs: [id]);
  }

  Future<ActiveModules> active(int room) async {
    final ids = await selected(room);
    if (ids.isEmpty) return const ActiveModules([]);
    final rows = await db.query(
      'external_modules',
      where: 'id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
    final byId = {
      for (final row in rows)
        row['id']: ExternalModule(
          row['name'] as String,
          readSource(row['data'] as String),
        ),
    };
    return ActiveModules([
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ]);
  }
}
