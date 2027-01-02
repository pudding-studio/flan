import '../models/character/persona.dart';
import 'card_fields.dart';

class PersonaFile {
  static List<Persona> read(JsonMap json, {int start = 0}) {
    final names = asObject(json['personas']);
    final details = asObject(json['persona_descriptions']);
    final list = <Persona>[];
    for (final e in names.entries) {
      final name = textValue(e.value).trim();
      if (name.isEmpty) continue;
      final value = details[e.key];
      final description =
          value is String ? value : textValue(asObject(value)['description']);
      list.add(
        Persona(
          characterId: -1,
          name: name,
          order: start + list.length,
          content: description,
        ),
      );
    }
    if (list.isEmpty) throw const FormatException('Invalid persona backup');
    return list;
  }
}
