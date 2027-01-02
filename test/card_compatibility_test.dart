import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flan/utils/card_fields.dart';

import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/character_book_folder.dart';
import 'package:flan/utils/character_importer.dart';
import 'package:flan/utils/lorebook_codec.dart';
import 'test_database.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/services/character_bundle.dart';
import 'package:flan/utils/character_card_parser.dart';
import 'package:flan/utils/character_exporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List png() => img.encodePng(img.Image(width: 8, height: 8));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late String root;

  setUp(() async {
    root = await getDatabasesPath();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => root);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  });

  test('World Info object and array share flags, ID and book metadata', () {
    final books = LorebookCodec.read({
      '42': {
        'comment': 'One',
        'key': ['cat'],
        'keysecondary': ['gold'],
        'selective': true,
        'disable': true,
        'constant': true,
        'order': 78,
        'content': 'x',
        'matchWholeWords': true,
        'position': 4,
      },
    }, -1);
    final out = LorebookCodec.worldInfo([...books, ...books]);
    expect(out, hasLength(2));
    expect(out['42']['disable'], true);
    expect(out['42']['position'], 4);
    expect(out['42']['matchWholeWords'], true);
    final one = LorebookCodec.read(out, 0).first;
    expect(one.secondaryKeys, ['gold']);
    expect(one.insertionOrder, 78);
    expect(one.enabled, CharacterBookActivationCondition.disabled);
    expect(one.name, 'One');
  });
  final fields = {
    'personality': 'cheerful',
    'scenario': 'meeting',
    'mes_example': 'example',
    'creator': 'Test',
    'character_version': '1',
    'system_prompt': 'system',
    'post_history_instructions': 'after',
    'group_only_greetings': ['group'],
  };
  for (final format in ['v2_png', 'v3_png']) {
    test(
      'Imported fields, malformed sibling and stable activation via DB and $format',
      () async {
        final bytes = utf8.encode(
          jsonEncode({
            'spec': 'chara_card_v3',
            'spec_version': '3.0',
            'data': {
              'name': 'A',
              'description': 'D',
              'first_mes': 'solo',
              ...fields,
              'extensions': {
                'vendor': {'a': 1},
                'depth_prompt': {'depth': 3, 'prompt': 'instruct'},
              },
              'character_book': {
                'scan_depth': 5,
                'extensions': {'custom': true},
                'entries': [
                  {
                    'keys': ['/ca{1,3}t/i'],
                    'use_regex': true,
                    'secondary_keys': ['gold'],
                    'content': 'first',
                    'selective': true,
                  },
                  'bad',
                  {'content': 3},
                  {
                    'keys': [],
                    'enabled': true,
                    'constant': true,
                    'content': 'always',
                  },
                ],
              },
            },
          }),
        );
        final card = await CharacterImporter.read('a.json', bytes, 'A');
        expect(card.invalidEntries, [2, 3]);
        final bundle = await CharacterBundle.load(
          await CharacterImporter.saveImport(card),
        );
        expect(bundle.startScenarios, hasLength(1));
        expect(bundle.character.description, 'D');
        final image = await CharacterExporter.encodeCard(bundle, format);
        final data =
            CharacterCardParser.extractMetadataFromPng(image)!['data'] as Map;
        for (final e in fields.entries) {
          if (e.key != 'group_only_greetings' || format == 'v3_png') {
            expect(data[e.key], e.value, reason: e.key);
          }
        }
        expect(data['extensions']['vendor']['a'], 1);
        final book = data['character_book'];
        expect(book['extensions']['custom'], true);
        expect(book['scan_depth'], 5);
        expect(book['entries'][0]['use_regex'], true);
        final again = await CharacterImporter.read('a.png', image, 'A');
        expect(again.character.cardFields['group_only_greetings'], ['group']);
        expect(again.allCharacterBooks.first.keys, ['/ca{1,3}t/i']);
        expect(again.allCharacterBooks.first.secondaryKeys, ['gold']);
        expect(
          again.allCharacterBooks.last.enabled,
          CharacterBookActivationCondition.enabled,
        );
      },
    );
  }
  test('V1 flat card is accepted, unrelated JSON is rejected', () async {
    final raw = {
      'name': 'A',
      'description': 'abc',
      'first_mes': 'hi',
      'personality': 'p',
      'scenario': 's',
      'mes_example': 'e',
    };
    expect(
      (await CharacterImporter.read(
        'a.json',
        utf8.encode(jsonEncode(raw)),
        'A',
      )).character.description,
      'abc',
    );
    await expectLater(
      CharacterImporter.read('a.json', utf8.encode('{"name":"A"}'), 'A'),
      throwsFormatException,
    );
  });

  for (final from in ['v2', 'v3']) {
    for (final to in ['v2', 'v3']) {
      test(
        'replace existing $from metadata with $to even inside icons',
        () async {
          final cover =
              CharacterCardParser.embedMetadataInPng(png(), {
                'spec': 'chara_card_$from',
                'data': {'name': 'old', 'description': 'secret'},
              })!;
          final bundle = CharacterBundle(
            character: Character(name: 'new'),
            images: [
              CoverImage(
                characterId: 0,
                name: 'example',
                order: 0,
                imageData: cover,
              ),
            ],
          );
          final bytes = await CharacterExporter.encodeCard(bundle, '${to}_png');
          final text = latin1.decode(bytes);
          expect('chara\u0000'.allMatches(text), hasLength(1));
          expect('ccv3\u0000'.allMatches(text), hasLength(to == 'v3' ? 1 : 0));
          final card = CharacterCardParser.extractMetadataFromPng(bytes)!;
          expect(card['data']['name'], 'new');
          expect(card['spec'], 'chara_card_$to');
          if (to == 'v3') {
            final icon =
                UriData.parse(
                  card['data']['assets'][0]['uri'],
                ).contentAsBytes();
            expect(icon, png());
          }
          expect(CharacterCardParser.cleanCardImage(bytes), png());
        },
      );
    }
  }
  test('reject truncated PNG instead of returning a stale card', () {
    final broken = png();
    expect(
      CharacterCardParser.embedMetadataInPng(
        Uint8List.sublistView(broken, 0, broken.length - 2),
        {},
      ),
      isNull,
    );
  });
}
