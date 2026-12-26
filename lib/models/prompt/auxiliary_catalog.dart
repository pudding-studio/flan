import 'dart:convert';

import 'auxiliary_prompt.dart';

typedef NamedPrompt = ({String name, AuxiliaryPrompt prompt});

/// Zero is the original editable prompt. A missing assignment inherits the
/// global choice, whereas an explicit zero pins the original prompt.
class AuxiliaryCatalog {
  final AuxiliaryPrompt base;
  final Map<int, NamedPrompt> named = {};
  final Map<int, int> assignments = {};
  int selected = 0;
  int _next = 1;

  AuxiliaryCatalog._(this.base);

  bool has(int id) => id == 0 || named.containsKey(id);
  AuxiliaryPrompt prompt(int id) => id == 0 ? base : named[id]!.prompt;
  AuxiliaryPrompt resolve(int? characterId) =>
      prompt(assignments[characterId] ?? selected);

  String _name(String name, [int? except]) {
    final value = name.trim();
    if (value.isEmpty ||
        named.entries.any(
          (e) =>
              e.key != except &&
              e.value.name.toLowerCase() == value.toLowerCase(),
        )) {
      throw const FormatException('Invalid or duplicate preset name');
    }
    return value;
  }

  int add(String name, AuxiliaryPrompt value) {
    if (value.key != base.key) throw const FormatException('Wrong prompt type');
    final id = _next;
    named[id] = (name: _name(name), prompt: value);
    _next++;
    return id;
  }

  void replace(int id, AuxiliaryPrompt value) {
    if (value.key != base.key || !named.containsKey(id)) {
      throw const FormatException('Unknown preset');
    }
    named[id] = (name: named[id]!.name, prompt: value);
  }

  void rename(int id, String name) {
    named[id] = (name: _name(name, id), prompt: named[id]!.prompt);
  }

  void remove(int id) {
    if (named.remove(id) == null) throw const FormatException('Unknown preset');
    if (selected == id) selected = 0;
    assignments.removeWhere((_, v) => v == id);
  }

  void assign(int? id, {int? characterId}) {
    if (id != null && !has(id)) throw const FormatException('Unknown preset');
    if (characterId == null) {
      selected = id ?? 0;
    } else if (characterId <= 0 || !base.key.supportsCharacter) {
      throw const FormatException('Invalid character');
    } else if (id == null) {
      assignments.remove(characterId);
    } else {
      assignments[characterId] = id;
    }
  }

  String encode() => jsonEncode({
    'next': _next,
    'selected': selected,
    'assignments': {
      for (final e in assignments.entries) e.key.toString(): e.value,
    },
    'presets': [
      for (final e in named.entries)
        {
          'id': e.key,
          'name': e.value.name,
          'value': e.value.prompt.toMap()..remove('id'),
        },
    ],
  });

  factory AuxiliaryCatalog.fromRow(Map<String, dynamic> row) {
    final catalog = AuxiliaryCatalog._(AuxiliaryPrompt.fromMap(row));
    final data =
        jsonDecode(row['catalog'] as String? ?? '{}') as Map<String, dynamic>;
    if (data.isEmpty) return catalog;
    catalog._next = data['next'] as int;
    if (catalog._next < 1) throw const FormatException('Invalid sequence');
    for (final e in data['presets'] as List) {
      final id = e['id'] as int;
      final value = AuxiliaryPrompt.fromMap(e['value']);
      if (id <= 0 ||
          id >= catalog._next ||
          catalog.has(id) ||
          value.key != catalog.base.key) {
        throw const FormatException('Invalid preset');
      }
      catalog.named[id] = (name: catalog._name(e['name']), prompt: value);
    }
    catalog.assign(data['selected'] as int);
    (data['assignments'] as Map<String, dynamic>).forEach((k, v) {
      catalog.assign(v as int, characterId: int.parse(k));
    });
    return catalog;
  }
}
