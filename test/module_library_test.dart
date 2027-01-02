import 'dart:typed_data';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flan/database/database_helper.dart';
import 'package:flan/database/module_library.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/services/chat_branch_service.dart';
import 'package:flan/utils/card_rules.dart';
import 'package:flan/utils/cbs/cbs_context.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'chat_fixture.dart';
import 'test_database.dart';

Future<Uint8List> moduleFile(
  String name,
  String pattern,
  String replacement,
) async {
  final table = await rootBundle.load('assets/risu/rpack_map.bin');
  final raw = utf8.encode(
    jsonEncode({
      'type': 'risuModule',
      'module': {
        'name': name,
        'lorebook': [
          {'key': 'cat', 'content': '$name lore', 'alwaysActive': true},
        ],
        'regex': [
          {'type': 'editprocess', 'in': pattern, 'out': replacement},
          {'type': 'editdisplay', 'in': 'show', 'out': 'visible'},
        ],
      },
    }),
  );
  final n = ByteData(4)..setUint32(0, raw.length, Endian.little);
  return Uint8List.fromList([
    111,
    0,
    ...n.buffer.asUint8List(),
    for (final b in raw) table.getUint8(b),
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  test(
    'RISUM and CHARX activate in room order, branch changes remain independent',
    () async {
      final db = await helper.database;
      final chat = await seedChat(db, 'A');
      final character = (await helper.readCharacter(chat.character))!;
      final library = ModuleLibrary(db);
      final a = await ExternalModule.read(
        'a.risum',
        await moduleFile('A', 'one', 'two'),
      );
      final archive =
          Archive()..addFile(
            ArchiveFile.bytes(
              'module.risum',
              await moduleFile('B', 'two', 'three'),
            ),
          );
      final b = await ExternalModule.read(
        'b.charx',
        Uint8List.fromList(ZipEncoder().encode(archive)),
      );
      final first = await library.add(a, allowRules: true);
      final second = await library.add(b, allowRules: true);
      expect((await library.active(chat.room)).modules, isEmpty);
      await library.select(chat.room, [first, second]);
      final branch = await ChatBranchService.instance.createBranch(
        source: (await helper.readChatRoom(chat.room))!,
        messages: await helper.readChatMessagesByChatRoom(chat.room),
        metadataMap: {},
        branchAtIndex: 0,
      );
      expect(await library.selected(branch), [first, second]);
      await library.select(branch, [second, first]);
      final original = await library.active(chat.room);
      final copy = await library.active(branch);
      String run(ActiveModules m) =>
          m.rules(character).apply('one', CardStage.request, role: 'user');
      expect(run(original), 'three');
      expect(run(copy), 'two');
      expect(original.books(chat.character).map((b) => b.content), [
        'A lore',
        'B lore',
      ]);
      expect(copy.books(chat.character).map((b) => b.content), [
        'B lore',
        'A lore',
      ]);
      expect(
        original.display(character)!.apply('show', CbsContext()),
        'visible',
      );
      await library.delete(first);
      expect((await library.active(branch)).modules.single.name, 'B');
      expect((await library.active(chat.room)).modules.single.name, 'B');
    },
  );
  test(
    'reject malformed module, leave unapproved request rules inactive',
    () async {
      await expectLater(
        ExternalModule.read('a.risum', Uint8List(3)),
        throwsFormatException,
      );
      final module = await ExternalModule.read(
        'm.risum',
        await moduleFile('A', 'one', 'two'),
      );
      expect(module.usesRules, true);
      final rules = ActiveModules([module]).rules(Character(name: 'A'));
      expect(rules.apply('one', CardStage.request, role: 'user'), 'one');
    },
  );
}
