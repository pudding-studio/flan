import 'package:flan/models/chat/branch_tree.dart';
import 'package:flutter_test/flutter_test.dart';

BranchRoom room(int id, {int? parent, int character = 1}) => BranchRoom(
  id: id,
  characterId: character,
  name: 'r$id',
  character: 'c$character',
  parent: parent,
);

void main() {
  test('lineage is independent of display names and supports collapse', () {
    final tree = BranchTree([
      room(2, parent: 1),
      room(1),
      room(3, parent: 1),
      room(4, parent: 2),
      room(5),
    ]);
    final lines = tree.visible();
    expect(lines.map((l) => l.room.id), [1, 2, 4, 3, 5]);
    expect(lines.map((l) => l.depth), [0, 1, 2, 1, 0]);
    expect(lines.map((l) => l.rails), [0, 1, 2, 0, 0]);
    expect(tree.visible({2}).map((l) => l.room.id), [1, 2, 3, 5]);
    expect(tree.visible({1}).map((l) => l.room.id), [1, 5]);
  });

  test(
    'missing, cross-character, self and cyclic links keep all rooms reachable once',
    () {
      final lines =
          BranchTree([
            room(1, parent: 2),
            room(2, parent: 3),
            room(3, parent: 1),
            room(4, parent: 99),
            room(5, parent: 5),
            room(6, parent: 1, character: 2),
          ]).visible();
      expect(lines.map((l) => l.room.id).toSet(), {1, 2, 3, 4, 5, 6});
      expect(lines, hasLength(6));
      expect(lines.where((l) => l.detached), hasLength(4));
    },
  );

  test('very deep trees use an iterative walk and bounded rendering state', () {
    final tree = BranchTree([
      for (var i = 5000; i > 0; i--) room(i, parent: i == 1 ? null : i - 1),
    ]);
    expect(tree.visible().last.depth, 4999);
    expect(tree.visible({3}).length, 3);
  });
}
