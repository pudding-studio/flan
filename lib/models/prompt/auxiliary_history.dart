import 'dart:convert';

import 'auxiliary_catalog.dart';
import 'auxiliary_prompt.dart';

/// Current and previous prompts are written by the same SQLite transaction.
class AuxiliaryHistory {
  static const limit = 30;
  final _versions = <int, List<AuxiliaryPrompt>>{};

  List<AuxiliaryPrompt> versions(int id) =>
      List.unmodifiable(_versions[id] ?? const []);

  AuxiliaryHistory.fromRow(Map<String, dynamic> row, AuxiliaryCatalog catalog) {
    final data = jsonDecode(row['revisions'] as String? ?? '{}');
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid history');
    }
    for (final entry in data.entries) {
      final id = int.parse(entry.key);
      final items = entry.value;
      if (!catalog.has(id) || items is! List || items.length > limit) {
        throw const FormatException('Invalid history entry');
      }
      for (final item in items) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Invalid version');
        }
        final previous = AuxiliaryPrompt.fromMap(item);
        if (previous.key != catalog.base.key) {
          throw const FormatException('Invalid version feature');
        }
        (_versions[id] ??= []).add(previous);
      }
    }
  }

  void remove(int id) => _versions.remove(id);

  void remember(int id, AuxiliaryPrompt previous, AuxiliaryPrompt current) {
    String content(AuxiliaryPrompt p) => jsonEncode(
      p.toMap()
        ..remove('id')
        ..remove('updated_at'),
    );
    if (content(previous) == content(current)) return;
    final list = _versions[id] ??= [];
    list.insert(0, previous);
    if (list.length > limit) list.removeLast();
  }

  String encode() => jsonEncode({
    for (final e in _versions.entries)
      e.key.toString(): [for (final p in e.value) p.toMap()..remove('id')],
  });

  static void validateBackup(Map<String, dynamic> row) {
    AuxiliaryHistory.fromRow(row, AuxiliaryCatalog.fromRow(row));
  }
}
