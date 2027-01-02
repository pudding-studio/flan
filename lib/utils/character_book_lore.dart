import 'dart:math';
import '../providers/tokenizer_provider.dart';
import 'card_fields.dart';
import 'card_pattern.dart';
import 'token_counter.dart';
import '../models/character/character_book_folder.dart';
import '../models/chat/agent_entry.dart';

/// How many of the latest chat messages (plus the new one) are scanned for
/// the keywords of key-based lorebook entries.
const int characterBookScanDepth = 4;

/// The caller supplies chronological texts, including the current input once.
/// Replaying a preview or regenerating the same turn must not reroll chance.
List<CharacterBook> selectActiveCharacterBooks(
  List<CharacterBook> books,
  Iterable<String> recentTexts, {
  JsonMap settings = const {},
  TokenizerType? tokenizer,
  int fallbackDepth = characterBookScanDepth + 1,
  String trigger = 'normal',
  Map<CharacterBook, String>? trace,
}) {
  final texts = recentTexts.toList();
  final fallback = intValue(settings['scan_depth']) ?? fallbackDepth;
  final recursive = settings['recursive_scanning'] == true;
  final entries = books.map((b) => _Lore(b, fallback)).toList();
  final included = <_Lore>{};
  final groups = <String>{};
  var budget = intValue(settings['token_budget']) ?? 0;
  final limited = budget > 0;
  final recursion = <String>[];
  final salt = texts.isEmpty ? '' : texts.last;
  double roll(String name) {
    var n = 17;
    for (final c in '$name/${texts.length}/$salt'.codeUnits) {
      n = (n * 31 + c) % 2147483647;
    }
    return Random(n).nextDouble();
  }

  final windows = <int, String>{};
  String window(int depth) => windows.putIfAbsent(
    depth,
    () => texts.skip(max(0, texts.length - depth)).join('\n'),
  );
  for (var pass = 0; pass <= (recursive ? entries.length : 0); pass++) {
    final choices = <_Lore>[];
    for (final e in entries) {
      if (included.contains(e)) continue;
      final b = e.book;
      final opt = e.opt;
      final flags = textList(opt['triggers']);
      final delay = intValue(opt['delay']) ?? 0;
      if (b.enabled == CharacterBookActivationCondition.disabled ||
          (flags.isNotEmpty && !flags.contains(trigger)) ||
          (pass > 0 && opt['exclude_recursion'] == true) ||
          (pass == 0 &&
              (opt['delay_until_recursion'] == true ||
                  (intValue(opt['delay_until_recursion']) ?? 0) > 0)) ||
          (delay > 0 && texts.length <= delay)) {
        trace?[b] = 'disabled';
        continue;
      }
      final current = window(e.depth);
      final haystack =
          recursion.isEmpty ? current : [current, ...recursion].join('\n');
      final sticky = (intValue(opt['sticky']) ?? 0).clamp(0, 100);
      final cooldown = (intValue(opt['cooldown']) ?? 0).clamp(0, 100);
      var held = false, cooling = false;
      if (sticky + cooldown > 0) {
        // Reconstruct recent activations from the retained branch only.
        var until = -1;
        for (
          var i = max(1, texts.length - sticky - cooldown);
          i < texts.length;
          i++
        ) {
          if (i <= until + cooldown && until >= 0) continue;
          if (e.matches(texts.sublist(max(0, i - e.depth), i).join('\n')) !=
              null) {
            until = i + sticky - 1;
          }
        }
        held = until >= texts.length;
        cooling = !held && until >= 0 && texts.length <= until + cooldown;
      }
      final match = held ? 'sticky' : e.matches(haystack);
      if (cooling || match == null) {
        trace?[b] = cooling ? 'cooldown' : 'no-match';
        continue;
      }
      final probability = intValue(opt['probability']) ?? 100;
      if (!held &&
          opt['useProbability'] != false &&
          opt['use_probability'] != false &&
          probability < 100 &&
          roll(b.name) * 100 >= probability) {
        trace?[b] = 'probability';
        continue;
      }
      trace?[b] = match;
      choices.add(e);
    }
    choices.sort((a, b) {
      final byPriority = b.book.insertionOrder.compareTo(a.book.insertionOrder);
      return byPriority == 0
          ? a.book.order.compareTo(b.book.order)
          : byPriority;
    });
    final old = recursion.length;
    for (final e in choices) {
      if (included.contains(e)) continue;
      final group = textValue(e.opt['group']).trim();
      if (group.isNotEmpty && groups.contains(group)) {
        trace?[e.book] = 'group';
        continue;
      }
      var selected = e;
      if (group.isNotEmpty) {
        final candidates =
            choices.where((v) => v.opt['group'] == group).toList();
        final override =
            candidates.where((v) => v.opt['groupOverride'] == true).firstOrNull;
        if (override != null) {
          selected = override;
        } else {
          int weight(_Lore v) => max(0, intValue(v.opt['groupWeight']) ?? 100);
          var pick =
              roll(group) * candidates.fold<int>(0, (a, b) => a + weight(b));
          for (final v in candidates) {
            pick -= weight(v);
            if (pick < 0) {
              selected = v;
              break;
            }
          }
        }
        groups.add(group);
        for (final v in candidates) {
          if (v != selected) trace?[v.book] = 'group';
        }
      }
      final body = selected.book.content ?? '';
      if (limited &&
          selected.opt['ignoreBudget'] != true &&
          selected.opt['ignore_budget'] != true) {
        final cost = TokenCounter.estimateTokenCount(
          body,
          tokenizer: tokenizer,
        );
        if (cost > budget) {
          trace?[selected.book] = 'budget';
          continue;
        }
        budget -= cost;
      }
      included.add(selected);
      if (selected.opt['prevent_recursion'] != true && body.isNotEmpty) {
        recursion.add(body);
      }
    }
    if (old == recursion.length) break;
  }
  final result = [
    for (final e in entries)
      if (included.contains(e)) e.book,
  ];
  if (books.any((b) => b.sourceData != null)) {
    result.sort((a, b) {
      final byOrder = b.insertionOrder.compareTo(a.insertionOrder);
      return byOrder == 0 ? a.order.compareTo(b.order) : byOrder;
    });
  }
  return result;
}

class _Lore {
  final CharacterBook book;
  final int fallback;
  late final JsonMap opt;
  late final int depth;
  _Lore(this.book, this.fallback) {
    final raw = readSource(book.sourceData);
    opt = {...raw, ...asObject(raw['extensions'])};
    depth = (intValue(opt['scan_depth']) ?? fallback).clamp(0, 10000);
  }
  String? matches(String input) {
    if (book.enabled == CharacterBookActivationCondition.enabled) {
      return 'constant';
    }
    final sensitive = opt['case_sensitive'] == true;
    final whole = opt['match_whole_words'] == true;
    bool has(String raw) {
      final key = raw.trim();
      if (key.isEmpty) return false;
      if (opt['use_regex'] == true ||
          key.startsWith('/') && key.lastIndexOf('/') > 0) {
        final regex = cardPattern(
          key,
          sensitive: key.startsWith('/') || sensitive,
        );
        return regex?.hasMatch(
              input.length <= 32768
                  ? input
                  : input.substring(input.length - 32768),
            ) ??
            false;
      }
      if (whole) {
        final pattern =
            r'(?:^|[^\p{L}\p{N}_])' + RegExp.escape(key) + r'(?![\p{L}\p{N}_])';
        return RegExp(
          pattern,
          unicode: true,
          caseSensitive: sensitive,
        ).hasMatch(input);
      }
      return sensitive
          ? input.contains(key)
          : input.toLowerCase().contains(key.toLowerCase());
    }

    final match = book.keys.where(has).firstOrNull;
    if (match == null ||
        book.secondaryKeyUsage != CharacterBookSecondaryKeyUsage.enabled ||
        book.secondaryKeys.isEmpty) {
      return match;
    }
    final keys = book.secondaryKeys;
    final valid = switch (intValue(
      opt['selectiveLogic'] ?? opt['selective_logic'],
    )) {
      1 => !keys.every(has),
      2 => !keys.any(has),
      3 => keys.every(has),
      _ => keys.any(has),
    };
    return valid ? match : null;
  }
}

/// The entry's details in the same form the agent summary shows them, or an
/// empty string when it has none beyond its name.
String characterBookDetails(CharacterBook book) {
  final data = characterBookAgentData(book);
  if (data.isEmpty) return '';
  return AgentEntry(
    chatRoomId: 0,
    entryType: characterBookAgentType(book.category),
    name: book.name,
    data: data,
  ).toReadableText().trim();
}

/// The agent entry type for a lorebook category (other → item).
AgentEntryType characterBookAgentType(CharacterBookCategory category) {
  switch (category) {
    case CharacterBookCategory.character:
      return AgentEntryType.character;
    case CharacterBookCategory.location:
      return AgentEntryType.location;
    case CharacterBookCategory.event:
      return AgentEntryType.event;
    case CharacterBookCategory.other:
      return AgentEntryType.item;
  }
}

/// Maps CharacterBook structured fields onto the AgentEntry.data schema
/// that [AgentEntry.toReadableText] already knows how to render. Fields that
/// are empty on the source book are omitted so they don't appear as blank
/// headers in the rendered prompt body.
Map<String, dynamic> characterBookAgentData(CharacterBook book) {
  final data = <String, dynamic>{};
  void putIfNotEmpty(String key, String value) {
    if (value.trim().isNotEmpty) data[key] = value;
  }

  switch (book.category) {
    case CharacterBookCategory.character:
      putIfNotEmpty('appearance', book.appearance);
      putIfNotEmpty('personality', book.personality);
      putIfNotEmpty('past', book.past);
      putIfNotEmpty('abilities', book.abilities);
      putIfNotEmpty('dialogue_style', book.dialogueStyle);
      // Gender / age aren't first-class AgentEntry.character fields today,
      // but surface them via 'appearance' as a fallback if set — keeps the
      // info visible in the prompt without requiring a schema change.
      final age = book.age.trim();
      final gender = book.gender;
      if (gender != null || age.isNotEmpty) {
        final parts = <String>[];
        if (age.isNotEmpty) parts.add(age);
        if (gender != null) {
          parts.add(
            gender == CharacterBookGender.other
                ? (book.genderOther.isNotEmpty
                    ? book.genderOther
                    : gender.displayName)
                : gender.displayName,
          );
        }
        final appearance = book.appearance.trim();
        final prefix = parts.join(', ');
        data['appearance'] =
            appearance.isEmpty ? prefix : '$prefix\n$appearance';
      }
    case CharacterBookCategory.location:
      putIfNotEmpty('features', book.setting);
    case CharacterBookCategory.event:
      putIfNotEmpty('datetime', book.eventDatetime);
      putIfNotEmpty('overview', book.eventContent);
      putIfNotEmpty('result', book.eventResult);
    case CharacterBookCategory.other:
      putIfNotEmpty('features', book.setting);
  }
  return data;
}
