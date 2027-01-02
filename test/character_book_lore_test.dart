import 'package:flan/utils/lorebook_codec.dart';
// Lorebook entries in the prompt: which apply this turn, and their details.

import 'package:flan/models/character/character_book_folder.dart';
import 'package:flan/utils/character_book_lore.dart';
import 'package:flan/utils/prompt_builder.dart';
import 'package:flutter_test/flutter_test.dart';

CharacterBook _book(
  String name,
  CharacterBookActivationCondition enabled, {
  List<String> keys = const [],
  List<String> secondaryKeys = const [],
  bool secondary = false,
  CharacterBookCategory category = CharacterBookCategory.other,
}) {
  final book = CharacterBook(
    characterId: 1,
    name: name,
    order: 0,
    enabled: enabled,
    keys: keys,
    secondaryKeys: secondaryKeys,
    secondaryKeyUsage:
        secondary
            ? CharacterBookSecondaryKeyUsage.enabled
            : CharacterBookSecondaryKeyUsage.disabled,
    category: category,
    oneLineDescription: '$name line',
  );
  book.setting = '$name setting';
  return book;
}

void main() {
  test(
    'a JSON example is an editable body, IDs survive inserting an earlier entry',
    () {
      final book =
          LorebookCodec.read([
            {'content': '{"weather":"sunny"}', 'id': 0},
          ], 0).single;
      expect(book.setting, '{"weather":"sunny"}');
      book.setting = '{"setting":"this is a literal example"}';
      final file = LorebookCodec.write([
        _book('first', CharacterBookActivationCondition.enabled),
        book,
      ]);
      expect(file.last['id'], 0);
      expect(file.first['id'], 1);
      expect(file.first['content'], 'first setting');
      expect(file.last['content'], book.setting);
      expect(LorebookCodec.read(file, 0).last.setting, book.setting);
    },
  );

  test('editing keys preserves regular expression commas and raw keys', () {
    expect(LorebookCodec.keys(r'/ca{1,3}t/i, gold, /a\/,b/g'), [
      r'/ca{1,3}t/i',
      'gold',
      r'/a\/,b/g',
    ]);
    expect(LorebookCodec.keys('A, B, C', ['A, B', 'C']), ['A, B', 'C']);
    expect(LorebookCodec.keys(',  a,,b '), ['a', 'b']);
  });

  group('selection', () {
    final books = [
      _book('always', CharacterBookActivationCondition.enabled),
      _book('off', CharacterBookActivationCondition.disabled, keys: ['dragon']),
      _book(
        'dragon',
        CharacterBookActivationCondition.keyBased,
        keys: ['Dragon', '용'],
      ),
      _book(
        'castle',
        CharacterBookActivationCondition.keyBased,
        keys: ['castle'],
        secondaryKeys: ['night'],
        secondary: true,
      ),
    ];
    List<String> names(List<String> texts) =>
        selectActiveCharacterBooks(books, texts).map((b) => b.name).toList();

    test('enabled entries always apply, disabled never', () {
      expect(names(['nothing here']), ['always']);
    });

    test('key-based entries apply when a key is mentioned', () {
      expect(names(['A DRAGON appears']), ['always', 'dragon']);
      expect(names(['용이 나타났다']), ['always', 'dragon']);
    });

    test('secondary keys must also match when switched on', () {
      expect(names(['the castle']), ['always']);
      expect(names(['the castle', 'at night']), ['always', 'castle']);
    });
  });

  test('world info depth, whole words, secondary logic and timers', () {
    final books = LorebookCodec.read({
      for (final i in [0, 1, 2, 3])
        '$i': {
          'key': ['cat'],
          'keysecondary': ['a1', 'a2'],
          'selective': true,
          'selectiveLogic': i,
          'matchWholeWords': true,
          'scanDepth': 1,
          'content': 'test',
          'comment': 'logic$i',
        },
      '4': {
        'key': ['timer'],
        'content': 'sticky',
        'comment': 'timer',
        'scanDepth': 1,
        'sticky': 2,
        'cooldown': 1,
      },
      '5': {
        'key': ['cat'],
        'content': 'skip',
        'probability': 0,
        'useProbability': true,
      },
      '6': {
        'key': ['/(a+)+/'],
        'content': 'unsupported',
        'use_regex': true,
      },
    }, 0);
    List<String> active(List<String> texts) =>
        selectActiveCharacterBooks(books, texts).map((b) => b.name).toList();
    expect(active(['cat', 'scatter']), isEmpty);
    expect(active(['cat a1']), ['logic0', 'logic1']);
    expect(active(['cat a1 a2']), ['logic0', 'logic3']);
    expect(active(['cat']), ['logic1', 'logic2']);
    expect(active(['timer', 'next']), ['timer']);
    expect(active(['timer', 'next', 'timer']), isEmpty);
    expect(active(['timer', 'next', 'timer', 'timer']), ['timer']);
  });

  test('disabled entries, recursive cycles, budget and activation reasons', () {
    final books = LorebookCodec.read([
      {'constant': true, 'content': 'start', 'insertion_order': 30},
      {
        'keys': ['start'],
        'content': 'loop',
        'insertion_order': 20,
      },
      {
        'keys': ['loop'],
        'content': 'start',
        'insertion_order': 10,
      },
      {
        'keys': ['loop'],
        'content': 'excluded',
        'extensions': {'exclude_recursion': true},
      },
      {'constant': true, 'content': 'no', 'enabled': false},
    ], 0);
    final trace = <CharacterBook, String>{};
    expect(
      selectActiveCharacterBooks(
        books,
        [],
        settings: {'recursive_scanning': true},
        trace: trace,
      ),
      hasLength(3),
    );
    expect(trace[books[1]], 'start');
    expect(trace[books.last], 'disabled');
    expect(
      selectActiveCharacterBooks(
        books,
        [],
        settings: {'recursive_scanning': true, 'token_budget': 2},
      ),
      [books.first],
    );
  });

  group('prompt text', () {
    final books = [
      _book(
        'Town',
        CharacterBookActivationCondition.enabled,
        category: CharacterBookCategory.location,
      ),
      _book('Relic', CharacterBookActivationCondition.enabled),
    ];

    test('lists names and adds details where asked', () {
      final text = PromptBuilder.buildCharacterBookText(
        books,
        withDetails: (b) => b.name == 'Relic',
      );
      expect(text, contains('Town|Town line'));
      expect(text, contains('Relic|Relic line'));
      expect(text, contains('[Relic]\nFeatures: Relic setting'));
      expect(text, isNot(contains('Town setting')));
    });

    test('without the option only the index is sent', () {
      final text = PromptBuilder.buildCharacterBookText(books);
      expect(text, isNot(contains('setting')));
    });
  });
}
