/// A lightweight room reference. Listing hundreds of branches does not
/// require loading their messages or private notes.
class BranchRoom {
  final int id;
  final int characterId;
  final String character;
  final String name;
  final int? parent;
  final int? position;
  final bool hasSource;

  const BranchRoom({
    required this.id,
    required this.characterId,
    required this.character,
    required this.name,
    this.parent,
    this.position,
    this.hasSource = true,
  });

  factory BranchRoom.fromRow(Map<String, Object?> row) => BranchRoom(
    id: row['id'] as int,
    characterId: row['character_id'] as int,
    character: row['character_name'] as String,
    name: row['name'] as String,
    parent: row['branch_parent_id'] as int?,
    position: row['branch_position'] as int?,
    hasSource: row['source_found'] == 1,
  );
}

class BranchLine {
  final BranchRoom room;
  final BranchRoom? parent;
  final int depth;
  final bool hasChildren;
  // Bit zero marks a following sibling. Higher bits continue ancestor lines.
  final int rails;
  const BranchLine(
    this.room,
    this.parent,
    this.depth,
    this.hasChildren,
    this.rails,
  );

  bool get detached =>
      parent == null && (room.parent != null || room.position != null);
}

class BranchTree {
  final _rooms = <int, BranchRoom>{};
  final _parent = <int, int>{};
  final _children = <int?, List<int>>{};

  BranchTree(Iterable<BranchRoom> rooms) {
    for (final room in rooms) {
      _rooms[room.id] = room;
    }
    for (final room in _rooms.values) {
      final parent = _rooms[room.parent];
      if (parent != null &&
          parent.id != room.id &&
          parent.characterId == room.characterId) {
        _parent[room.id] = parent.id;
      }
    }
    // Break one edge of each cycle in malformed imported data.
    final visited = <int>{};
    for (final id in _rooms.keys) {
      if (visited.contains(id)) continue;
      final path = <int>{};
      int? cursor = id;
      while (cursor != null && !visited.contains(cursor)) {
        if (!path.add(cursor)) {
          _parent.remove(cursor);
          break;
        }
        cursor = _parent[cursor];
      }
      visited.addAll(path);
    }
    for (final id in _rooms.keys) {
      (_children[_parent[id]] ??= []).add(id);
    }
  }

  List<BranchLine> visible([Set<int> collapsed = const {}]) {
    final result = <BranchLine>[];
    final stack = <({int id, int depth, int rails})>[
      for (final root in (_children[null] ?? const <int>[]).reversed)
        (id: root, depth: 0, rails: 0),
    ];
    while (stack.isNotEmpty) {
      final next = stack.removeLast();
      final room = _rooms[next.id]!;
      final children = _children[next.id] ?? const <int>[];
      result.add(
        BranchLine(
          room,
          _rooms[_parent[room.id]],
          next.depth,
          children.isNotEmpty,
          next.rails,
        ),
      );
      if (collapsed.contains(room.id)) continue;
      for (var i = children.length - 1; i >= 0; i--) {
        final rails =
            ((next.rails << 1) & 0xff) | (i < children.length - 1 ? 1 : 0);
        stack.add((id: children[i], depth: next.depth + 1, rails: rails));
      }
    }
    return result;
  }
}
