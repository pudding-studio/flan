import 'dart:convert';

import '../models/character/character.dart';

typedef JsonMap = Map<String, dynamic>;

JsonMap asObject(Object? value) => value is JsonMap ? value : {};

JsonMap readSource(String? value) {
  if (value == null || value.isEmpty) return {};
  try {
    return asObject(jsonDecode(value));
  } on FormatException {
    return {};
  }
}

String textValue(Object? value) => value is String ? value : '';

List<String> textList(Object? value) =>
    value is List
        ? value.whereType<String>().where((s) => s.isNotEmpty).toList()
        : [];

int? intValue(Object? value) =>
    value is num
        ? value.toInt()
        : value is String
        ? int.tryParse(value)
        : null;

/// Keep source-only fields separate from editable values and asset bytes.
String retainCardFields(JsonMap data, {List? rules, List? triggers}) {
  final fields = {...data}..removeWhere(
    (key, _) => const {
      'name',
      'nickname',
      'description',
      'first_mes',
      'alternate_greetings',
      'creator_notes',
      'tags',
      'assets',
      'extensions',
      'character_book',
    }.contains(key),
  );
  fields.remove('_flanRulesApproved');
  fields.remove('_flanModules');
  final book = asObject(data['character_book']);
  if (book.isNotEmpty) {
    fields['character_book'] = {...book}..remove('entries');
  }
  final extensions = {...asObject(data['extensions'])};
  if (extensions['flan_group_only_greetings'] is List) {
    fields['group_only_greetings'] ??= extensions.remove(
      'flan_group_only_greetings',
    );
  }
  final risu =
      {...asObject(extensions['risuai'])}
        ..remove('additionalAssets')
        ..remove('emotions');
  if (risu['viewScreen'] == 'emotion') {
    risu.remove('viewScreen');
    risu.remove('inlayViewScreen');
  }
  if (rules != null && rules.isNotEmpty) risu['customScripts'] = rules;
  if (triggers != null && triggers.isNotEmpty) risu['triggerscript'] = triggers;
  if (risu.isNotEmpty) extensions['risuai'] = risu;
  fields['extensions'] = extensions;
  return jsonEncode(fields);
}

extension CardFields on Character {
  JsonMap get cardFields => readSource(sourceData);

  /// Flan templates with a single description slot still receive the profile.
  /// Instructions have their own slots and are never added here.
  String get profileText {
    final fields = cardFields;
    return [
      if (description?.isNotEmpty == true) description!,
      for (final field in ['scenario', 'personality', 'mes_example'])
        if (textValue(fields[field]).isNotEmpty)
          '<$field>\n${textValue(fields[field])}\n</$field>',
    ].join('\n\n');
  }
}
