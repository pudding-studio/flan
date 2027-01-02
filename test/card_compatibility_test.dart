import 'dart:convert';
import 'dart:typed_data';

import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/services/character_bundle.dart';
import 'package:flan/utils/character_card_parser.dart';
import 'package:flan/utils/character_exporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List png() => img.encodePng(img.Image(width: 8, height: 8));

void main() {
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
          final bytes = await CharacterExporter.encodeCard(bundle, to + '_png');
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
