import 'dart:convert';

import '../models/character/character_book_folder.dart';
import 'card_fields.dart';

class LorebookCodec {
  // Both editors use comma-separated fields. Do not split a regex, or a
  // previously imported literal containing a comma when the field is untouched.
  static List<String> keys(String text, [List<String>? previous]) {
    if (previous != null && previous.join(', ') == text) return previous;
    final parts = <String>[];
    final literal = RegExp(r'/(?:\\.|[^/\\\n])+/[imsug]*\s*(?=,|$)');
    var start = 0;
    while (start < text.length) {
      if (text[start].trim().isEmpty || text[start] == ',') {
        start++;
        continue;
      }
      final match = literal.matchAsPrefix(text, start);
      var end = match?.end ?? text.indexOf(',', start);
      if (end < 0) end = text.length;
      parts.add(text.substring(start, end).trim());
      start = end + 1;
    }
    return parts;
  }

  static List<CharacterBook> read(
    Object? entries,
    int characterId, {
    List<int>? invalid,
    bool risu = false,
  }) {
    final list = entries is Map ? entries.values.toList() : entries;
    final books = <CharacterBook>[];
    if (list is! List) {
      if (entries != null) invalid?.add(0);
      return books;
    }
    final folderNames =
        risu
            ? list
                .map(asObject)
                .where((e) => e['type'] == 'folder')
                .map((e) => e['name'] ?? e['comment'])
                .toSet()
            : const <dynamic>{};
    final ids = entries is Map ? entries.keys.toList() : null;
    for (var i = 0; i < list.length; i++) {
      final item = asObject(list[i]);
      if (item['type'] == 'folder') continue;
      if (item['content'] is! String) {
        invalid?.add(i + 1);
        continue;
      }
      final ext = {...asObject(item['extensions'])};
      final raw = {...item};
      if (ids != null) raw['uid'] ??= intValue(ids[i]);
      if (entries is Map) {
        for (final key in [
          'position',
          'depth',
          'role',
          'probability',
          'useProbability',
          'selectiveLogic',
          'group',
          'sticky',
          'cooldown',
          'delay',
          'triggers',
          'outletName',
          'groupWeight',
          'ignoreBudget',
        ]) {
          if (item[key] != null) ext[key] = item[key];
        }
        for (final pair
            in {
              'scanDepth': 'scan_depth',
              'caseSensitive': 'case_sensitive',
              'matchWholeWords': 'match_whole_words',
              'excludeRecursion': 'exclude_recursion',
              'preventRecursion': 'prevent_recursion',
              'delayUntilRecursion': 'delay_until_recursion',
            }.entries) {
          if (item[pair.key] != null) ext[pair.value] = item[pair.key];
        }
      }
      if (risu) ext.addAll(asObject(item['extentions']));
      var constant = item['constant'] == true || item['alwaysActive'] == true;
      final disabled = item['disable'] == true || item['enabled'] == false;
      final secondary =
          item['secondary_keys'] ?? item['keysecondary'] ?? item['secondkey'];
      final keys = item['keys'] ?? item['key'];
      List<String> words(Object? k) =>
          k is String ? LorebookCodec.keys(k) : textList(k);
      final primary = words(keys);
      if (primary.any(folderNames.contains)) {
        primary.removeWhere(folderNames.contains);
        constant = true;
      }
      raw['constant'] = constant;
      raw['extensions'] = ext;
      raw['use_regex'] = item['use_regex'] == true || item['useRegex'] == true;
      raw.removeWhere(
        (key, _) => const {
          'keys',
          'key',
          'secondary_keys',
          'keysecondary',
          'secondkey',
          'content',
          'name',
          'enabled',
          'disable',
          'insertion_order',
          'insertorder',
          'order',
          'selective',
          'alwaysActive',
        }.contains(key),
      );
      final title = textValue(item['name']).trim();
      final comment = textValue(item['comment']).trim();
      var body = item['content'] as String;
      if (ext['flan_category'] == 'other' && ext['flan_plain_text'] != true) {
        final old = readSource(body);
        if (old.length == 1 && old['setting'] is String) body = old['setting'];
      }
      books.add(
        CharacterBook(
          characterId: characterId,
          order: i,
          name:
              title.isNotEmpty
                  ? title
                  : (comment.isNotEmpty ? comment : 'CharacterBook ${i + 1}'),
          content: body,
          keys: primary,
          category: CharacterBookCategory.values.firstWhere(
            (e) => e.name == ext['flan_category'],
            orElse: () => CharacterBookCategory.other,
          ),
          oneLineDescription: textValue(ext['flan_one_line_description']),
          secondaryKeys: words(secondary),
          secondaryKeyUsage:
              item['selective'] == true
                  ? CharacterBookSecondaryKeyUsage.enabled
                  : CharacterBookSecondaryKeyUsage.disabled,
          enabled:
              disabled
                  ? CharacterBookActivationCondition.disabled
                  : constant
                  ? CharacterBookActivationCondition.enabled
                  : CharacterBookActivationCondition.keyBased,
          insertionOrder:
              intValue(
                item['insertion_order'] ?? item['order'] ?? item['insertorder'],
              ) ??
              0,
          autoSummaryInsert: ext['flan_auto_summary_insert'] == true,
          sourceData: jsonEncode(raw),
        ),
      );
    }
    return books;
  }

  static List<JsonMap> write(List<CharacterBook> books) {
    final ids = <int>{};
    final sources = {for (final b in books) b: readSource(b.sourceData)};
    int? sourceId(JsonMap item) => intValue(item['id'] ?? item['uid']);
    final reserved = sources.values.map(sourceId).whereType<int>().toSet();
    var next = 0;
    return books.map((book) {
      final item = sources[book]!;
      var id = sourceId(item);
      if (id == null || !ids.add(id)) {
        while (reserved.contains(next) || ids.contains(next)) {
          next++;
        }
        id = next++;
        ids.add(id);
      }
      final active = book.enabled;
      return <String, dynamic>{
        ...item,
        'id': id,
        if (item['position'] is num)
          'position': item['position'] == 0 ? 'before_char' : 'after_char',
        'name': book.name,
        'comment': book.name,
        'keys': book.keys,
        'secondary_keys': book.secondaryKeys,
        'selective':
            book.secondaryKeyUsage == CharacterBookSecondaryKeyUsage.enabled,
        'enabled': active != CharacterBookActivationCondition.disabled,
        'constant':
            active == CharacterBookActivationCondition.enabled ||
            active == CharacterBookActivationCondition.disabled &&
                item['constant'] == true,
        'use_regex': item['use_regex'] == true,
        'insertion_order': book.insertionOrder,
        'content':
            book.category == CharacterBookCategory.other &&
                    book.sourceData == null
                ? book.setting.isNotEmpty
                    ? book.setting
                    : book.content ?? ''
                : book.content ?? '',
        'extensions': {
          ...asObject(item['extensions']),
          'flan_auto_summary_insert': book.autoSummaryInsert,
          'flan_category': book.category.name,
          if (book.category == CharacterBookCategory.other)
            'flan_plain_text': true,
          'flan_one_line_description': book.oneLineDescription,
        },
      };
    }).toList();
  }

  static JsonMap worldInfo(List<CharacterBook> books) {
    final result = <String, dynamic>{};
    for (final entry in write(books)) {
      final ext = asObject(entry['extensions']);
      final uid = entry['id'];
      result[uid.toString()] = {
        ...entry,
        ...ext,
        'uid': uid,
        'key': entry['keys'],
        'keysecondary': entry['secondary_keys'],
        'position':
            ext['position'] ?? (entry['position'] == 'before_char' ? 0 : 1),
        'order': entry['insertion_order'],
        'disable': entry['enabled'] != true,
        'matchWholeWords': ext['match_whole_words'],
        'scanDepth': ext['scan_depth'],
        'caseSensitive': ext['case_sensitive'] ?? entry['case_sensitive'],
        'preventRecursion': ext['prevent_recursion'],
        'excludeRecursion': ext['exclude_recursion'],
        'delayUntilRecursion': ext['delay_until_recursion'],
      }..removeWhere(
        (k, v) => const {
          'id',
          'enabled',
          'keys',
          'secondary_keys',
          'insertion_order',
          'name',
        }.contains(k),
      );
    }
    return result;
  }
}
