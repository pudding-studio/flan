import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/screens/character/character_screen.dart';
import 'package:flan/screens/chat/chat_room_screen.dart';
import 'package:flan/screens/chat/widgets/chat_message_bubble.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/services/character_bundle.dart';
import 'package:flan/services/character_save_service.dart';
import 'package:flan/services/flan_character_file.dart';
import 'package:flan/utils/cbs/cbs_context.dart';
import 'package:flan/utils/character_card_parser.dart';
import 'package:flan/utils/character_exporter.dart';
import 'package:flan/utils/character_importer.dart';
import 'package:flan/utils/risu_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

final _png = img.encodePng(img.Image(width: 3, height: 3));

Future<Uint8List> _module() async {
  final map = await rootBundle.load('assets/risu/rpack_map.bin');
  final raw = utf8.encode(
    jsonEncode({
      'type': 'risuModule',
      'module': {
        'regex': [
          {
            'type': 'editdisplay',
            'in': r'\[face:(.*?)\]',
            'out': r'<img src="{{raw::$1}}">',
          },
          {'type': 'editoutput', 'in': 'text', 'out': 'rewritten'},
          {'type': 'editdisplay', 'in': 'x', 'out': 'off', 'disabled': true},
        ],
        'trigger': [
          {
            'type': 'start',
            'effect': [
              {
                'type': 'triggerlua',
                'code': 'function choose(id) setChatVar(id,"lang","en") end',
              },
            ],
          },
          {'code': 'untrusted'},
        ],
      },
    }),
  );
  final length = ByteData(4)..setUint32(0, raw.length, Endian.little);
  return Uint8List.fromList([
    111,
    0,
    ...length.buffer.asUint8List(),
    for (final b in raw) map.getUint8(b),
    0,
    1,
    2,
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final db = DatabaseHelper.instance;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('flan-asset-images');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(pathProvider, (call) async => dir.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(pathProvider, null);
      await dir.delete(recursive: true);
    });
  });

  test(
    'CHARX loads module rules, stores local files and keeps metadata on export',
    () async {
      final manifest = {
        'spec': 'chara_card_v3',
        'data': {
          'name': 'Mira',
          'extensions': {
            'risuai': {
              'defaultVariables': 'LowSpec=0',
              'backgroundHTML':
                  '<style>.box{color:red}</style><script>discard()</script>',
            },
          },
          'assets': [
            {
              'type': 'x-risu-asset',
              'uri': 'embeded://assets/1.png',
              'name': 'smile',
            },
            {'type': 'x-risu-asset', 'uri': 'data:image/png;base64,%%%%'},
            {'type': 'x-risu-asset', 'uri': 'embeded://assets/missing.png'},
            {'type': 'x-risu-asset', 'uri': 'embedded://assets/Wave.png'},
            {'type': 'x-risu-asset', 'uri': 'embedded://assets/song.mp3'},
            {'type': 'icon', 'name': 'main', 'uri': 'ccdefault:'},
          ],
        },
      };
      final zip =
          Archive()
            ..addFile(ArchiveFile.string('card.json', jsonEncode(manifest)))
            ..addFile(ArchiveFile.bytes('module.risum', await _module()))
            ..addFile(ArchiveFile.bytes('assets/1.png', _png))
            ..addFile(ArchiveFile.bytes('assets/Wave.png', _png))
            ..addFile(ArchiveFile.bytes('assets/song.mp3', [1, 2, 3]));
      final bundle = await CharacterImporter.read(
        'Mira.charx',
        Uint8List.fromList(ZipEncoder().encode(zip)),
        'cover',
      );
      expect(bundle.images.map((i) => i.name), ['smile', 'Wave']);
      expect(await bundle.images.first.resolveImageData(), _png);
      final id = await CharacterImporter.saveImport(bundle);
      final saved = (await db.readCharacter(id))!;
      expect(await db.readAssetNames(id), ['smile', 'Wave']);
      expect(saved.risuDisplay, isNot(contains('untrusted')));
      expect(saved.risuDisplay, isNot(contains('discard')));
      expect(saved.risuDisplay, isNot(contains('rewritten')));
      final metadata = saved.copyWith(name: 'new').risuDisplay;
      final display = RisuDisplay.parse(metadata);
      expect(display.variables, {'LowSpec': '0'});
      expect(display.styles, contains('color:red'));
      expect(display.script.run('choose', {}), {'lang': 'en'});
      expect(
        display.apply('text [face:smile]', CbsContext()),
        'text <img src="{{raw::smile}}">',
      );
      final flan = FlanCharacterFile.decode(
        await FlanCharacterFile.encode(bundle, _png),
      );
      expect(flan.character.risuDisplay, metadata);
      final card = CharacterCardParser.toCharacterCardV3(character: saved);
      expect(
        CharacterCardParser.parseCharacterCard(card).risuDisplay,
        metadata,
      );
    },
  );

  test(
    'CHARX audio and video survive DB and Flan export, excluding playlists',
    () async {
      final files = {
        'track.wav': Uint8List.fromList('RIFF0000WAVEfmt '.codeUnits),
        'movie.mp4': Uint8List.fromList('0000ftypisom0000'.codeUnits),
        'bad.mp3': Uint8List.fromList(
          '#EXTM3U\nhttps://example.invalid/media'.codeUnits,
        ),
      };
      final manifest = {
        'spec': 'chara_card_v3',
        'data': {
          'name': 'Offline',
          'assets': [
            for (final file in files.keys)
              {
                'type': 'x-risu-asset',
                'uri': 'embeded://assets/$file',
                'name': file.split('.').first,
              },
          ],
        },
      };
      final archive =
          Archive()
            ..addFile(ArchiveFile.string('card.json', jsonEncode(manifest)));
      for (final file in files.entries) {
        archive.addFile(ArchiveFile.bytes('assets/${file.key}', file.value));
      }
      final bundle = await CharacterImporter.read(
        'Demo.charx',
        Uint8List.fromList(ZipEncoder().encode(archive)),
        'cover',
      );
      expect(bundle.images.map((i) => i.imageType), ['audio', 'video']);
      final id = await CharacterImporter.saveImport(bundle);
      expect(await db.readAssetNames(id), ['track', 'movie']);
      expect(await db.readAdditionalImages(id), isEmpty);
      final media = await db.readCardMedia(id, includeBytes: false);
      expect(media.map((m) => m.name), ['track', 'movie']);
      expect(await media.first.resolveImageData(), files['track.wav']);
      expect(await media.last.resolveImageData(), files['movie.mp4']);
      await CharacterSaveService.save(
        character: (await db.readCharacter(id))!.copyWith(name: 'Edited'),
        folders: [],
        standaloneBooks: [],
        personas: [],
        scenarios: [],
        covers: [],
        additional: [],
        backgrounds: [],
        emotions: [],
      );
      final saved = await CharacterBundle.load(id);
      expect(saved.images.where((i) => i.isMedia), hasLength(2));
      for (final format
          in {'flan': 'flan', 'v3_charx': 'charx', 'v3_json': 'json'}.entries) {
        final encoded = await CharacterExporter.encodeCard(saved, format.key);
        final restored = await CharacterImporter.read(
          'copy.${format.value}',
          encoded,
          'cover',
        );
        final items = {
          for (final i in restored.images)
            if (i.isMedia) i.imageType: i,
        };
        expect(items.keys, unorderedEquals(['audio', 'video']));
        expect(await items['audio']!.resolveImageData(), files['track.wav']);
        expect(await items['video']!.resolveImageData(), files['movie.mp4']);
      }
      final invalid = FlanCharacterFile.fromJson({
        'format': 'flan_v1',
        'name': 'Wrong media type',
        'coverImages': [
          CoverImage(
            characterId: 0,
            name: 'fake',
            order: 0,
            imageType: 'video',
            imageData: files['bad.mp3'],
          ).toJson(),
        ],
      });
      expect(invalid.images, isEmpty);
    },
  );

  test(
    'V2 extra image tuples and inline rules work without a module',
    () async {
      final data = {
        'spec': 'chara_card_v2',
        'data': {
          'name': 'Card',
          'extensions': {
            'risuai': {
              'customScripts': [
                {'type': 'editdisplay', 'in': 'smile', 'out': '{{img::face}}'},
              ],
              'additionalAssets': [
                ['face', base64Encode(_png), 'png'],
                ['broken', '%%%%'],
                ['view', '__asset:4', 'png'],
                ['badge', 'data:image/png;base64,${base64Encode(_png)}'],
              ],
            },
          },
        },
      };
      final images = await CharacterCardParser.parseAssets(
        data,
        0,
        'Card',
        pngAssets: {'4': _png},
      );
      expect(images.map((i) => i.name), ['face', 'view', 'badge']);
      expect(images.every((i) => i.imageType == 'additional'), isTrue);
      final card = CharacterCardParser.parseCharacterCard(
        data,
        moduleRules: [],
      );
      expect(
        RisuDisplay.parse(card.risuDisplay).apply('smile', CbsContext()),
        '{{img::face}}',
      );
    },
  );

  test(
    'a truncated or oversized module does not invalidate the card',
    () async {
      final module = await _module();
      expect(await RisuDisplay.moduleRules(module.sublist(0, 10)), isNull);
      expect(
        await RisuDisplay.moduleRules(
          Uint8List.fromList([111, 0, 1, 0, 100, 0]),
        ),
        isNull,
      );
      expect(await RisuDisplay.moduleRules(Uint8List(0)), isNull);
    },
  );

  test(
    'v70 migration preserves old characters and image reads are scoped',
    () async {
      final id = await db.createCharacter(Character(name: 'Old'));
      final raw = await db.database;
      await raw.execute('ALTER TABLE characters DROP COLUMN risu_display');
      await raw.setVersion(70);
      await db.closeDatabase();
      final old = (await db.readCharacter(id))!;
      expect(old.name, 'Old');
      expect(old.risuDisplay, isNull);
      final other = await db.createCharacter(
        Character(name: 'New', risuDisplay: '{}'),
      );
      final image = await db.createCoverImage(
        CoverImage(
          characterId: id,
          name: 'badge',
          order: 0,
          imageData: _png,
          imageType: 'additional',
        ),
      );
      final index = await db.readAdditionalImages(id, includeBytes: false);
      expect(index.single.id, image);
      expect(index.single.imageData, isNull);
      expect(await db.readAssetBytes(id, image), _png);
      expect(await db.readAssetBytes(other, image), isNull);
      expect(await db.readAssetNames(other), isEmpty);
      expect((await db.readCharacter(other))!.risuDisplay, '{}');
    },
  );

  testWidgets('chat displays a saved asset and panel without modifying history', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'app_locale': 'ko',
      'tutorial_completed': true,
    });
    const source = '[status:Offline 7]';
    late int room;
    await tester.runAsync(() async {
      final character = await db.createCharacter(
        Character(
          name: 'Risu Demo',
          risuDisplay: RisuDisplay.encode({
            'backgroundHTML':
                '<script>function selectMode(){setVar("choice","Activated");}</script>',
            'defaultVariables': 'choice=Inactive',
            'customScripts': [
              {
                'type': 'editdisplay',
                'in': r'\[status:(.*?)\]',
                'out':
                    r'<div><b>$1</b><img src="{{raw::Badge}}">'
                    r'{{button::Activate::selectMode}}<div>{{getvar::choice}}</div></div>',
              },
            ],
          }),
        ),
      );
      await db.createCoverImage(
        CoverImage(
          characterId: character,
          name: 'Badge',
          order: 0,
          imageType: 'additional',
          imageData: _png,
        ),
      );
      room = await db.createChatRoom(
        ChatRoom(characterId: character, name: 'Demo', showImages: true),
      );
      await db.createChatMessage(
        ChatMessage(
          chatRoomId: room,
          role: MessageRole.assistant,
          content: source,
        ),
      );
    });
    Future<void> waitFor(Finder finder) async {
      for (int i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(finder, findsWidgets);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const MyApp());
    await waitFor(find.text('Risu Demo'));
    Navigator.of(tester.element(find.byType(CharacterScreen))).push(
      MaterialPageRoute<void>(builder: (_) => ChatRoomScreen(chatRoomId: room)),
    );
    final bubble = find.byType(ChatMessageBubble);
    await waitFor(find.descendant(of: bubble, matching: find.byType(Image)));
    expect(find.textContaining('Offline 7', findRichText: true), findsWidgets);
    await waitFor(find.text('Activate'));
    expect(find.textContaining('Inactive', findRichText: true), findsWidgets);
    await tester.ensureVisible(find.text('Activate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activate'));
    await waitFor(find.textContaining('Activated', findRichText: true));
    expect(tester.widget<ChatMessageBubble>(bubble).message.content, source);
    await tester.runAsync(() async {
      expect(
        (await db.readChatMessagesByChatRoom(room)).single.content,
        source,
      );
    });
  });
}
