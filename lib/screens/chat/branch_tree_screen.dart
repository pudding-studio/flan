import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chat/branch_tree.dart';
import '../../services/chat_branch_service.dart';

class BranchTreeScreen extends StatefulWidget {
  const BranchTreeScreen({super.key, this.currentId, this.characterId});
  final int? currentId;
  final int? characterId;

  static Future<int?> choose(
    BuildContext context, {
    int? currentId,
    int? characterId,
  }) => Navigator.push<int>(
    context,
    MaterialPageRoute(
      builder:
          (_) =>
              BranchTreeScreen(currentId: currentId, characterId: characterId),
    ),
  );

  @override
  State<BranchTreeScreen> createState() => _BranchTreeState();
}

class _BranchTreeState extends State<BranchTreeScreen> {
  final _collapsed = <int>{};
  final _scroll = ItemScrollController();
  late Future<BranchTree> _tree = _load();
  Future<BranchTree> _load() =>
      ChatBranchService.instance.tree(characterId: widget.characterId);

  void _locate(BranchTree tree) {
    setState(_collapsed.clear);
    final index = tree.visible().indexWhere(
      (l) => l.room.id == widget.currentId,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && index >= 0 && _scroll.isAttached) {
        _scroll.jumpTo(index: index, alignment: 0.3);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FutureBuilder<BranchTree>(
      future: _tree,
      builder: (context, snapshot) {
        final tree = snapshot.data;
        final lines = tree?.visible(_collapsed) ?? const <BranchLine>[];
        final current = lines.indexWhere((v) => v.room.id == widget.currentId);
        return Scaffold(
          appBar: AppBar(
            title: Text(l.branchTree),
            actions: [
              if (widget.currentId != null && tree != null)
                IconButton(
                  tooltip: l.branchCurrent,
                  icon: const Icon(Icons.my_location),
                  onPressed: () => _locate(tree),
                ),
            ],
          ),
          body: SafeArea(
            child:
                snapshot.hasError
                    ? Center(
                      child: TextButton(
                        onPressed:
                            () => setState(() {
                              _tree = _load();
                            }),
                        child: Text(l.commonRetry),
                      ),
                    )
                    : tree == null
                    ? const Center(child: CircularProgressIndicator())
                    : lines.isEmpty
                    ? Center(child: Text(l.chatEmptyTitle))
                    : ScrollablePositionedList.builder(
                      itemScrollController: _scroll,
                      initialScrollIndex: current < 0 ? 0 : current,
                      initialAlignment: current > 1 ? 0.3 : 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: lines.length,
                      itemBuilder: (context, i) => _line(lines[i], l),
                    ),
          ),
        );
      },
    );
  }

  Widget _line(BranchLine line, AppLocalizations l) {
    final r = line.room;
    final current = widget.currentId == r.id;
    final open = !_collapsed.contains(r.id);
    final colors = Theme.of(context).colorScheme;
    final indent = math.min(line.depth, 5);
    final subtitle = [
      if (widget.characterId == null) r.character,
      if (line.detached)
        l.branchDetached
      else if (line.parent != null)
        line.parent!.name
      else
        l.branchRoot,
      if (r.position != null) '${l.branchFrom} #${r.position}',
      if (!r.hasSource && line.parent != null) l.branchSourceGone,
      if (line.depth > 5) '${l.branchDepth} ${line.depth}',
    ].join(' · ');
    return CustomPaint(
      key: ValueKey('branch-${r.id}'),
      painter: _Connector(line, colors.outlineVariant, indent, open),
      child: Padding(
        padding: EdgeInsets.only(left: indent * 16.0 + 12, top: 3, bottom: 3),
        child: Material(
          color:
              current ? colors.secondaryContainer : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 4,
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (current)
                  Text(
                    l.branchCurrent,
                    style: Theme.of(
                      context,
                    ).textTheme.labelMedium?.copyWith(color: colors.primary),
                  ),
                Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
            subtitle: Text(subtitle),
            onTap: () => Navigator.pop(context, r.id),
            trailing:
                line.hasChildren
                    ? IconButton(
                      tooltip: open ? l.branchCollapse : l.branchExpand,
                      icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                      onPressed:
                          () => setState(() {
                            if (open) {
                              _collapsed.add(r.id);
                            } else {
                              _collapsed.remove(r.id);
                            }
                          }),
                    )
                    : Icon(current ? Icons.check_circle : Icons.chevron_right),
          ),
        ),
      ),
    );
  }
}

class _Connector extends CustomPainter {
  final BranchLine line;
  final Color color;
  final int indent;
  final bool open;
  const _Connector(this.line, this.color, this.indent, this.open);

  @override
  void paint(Canvas canvas, Size size) {
    final p =
        Paint()
          ..color = color
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
    final x = indent * 16.0 + 4;
    final y = size.height / 2;
    if (indent > 0) {
      for (var i = 0; i < indent; i++) {
        final column = x - 16 * (i + 1);
        final continues = (line.rails & (1 << i)) != 0;
        if (i == 0 || continues) {
          canvas.drawLine(
            Offset(column, 0),
            Offset(column, continues ? size.height : y),
            p,
          );
        }
      }
      canvas.drawLine(Offset(x - 16, y), Offset(x, y), p);
    }
    if (line.hasChildren && open) {
      canvas.drawLine(Offset(x, y), Offset(x, size.height), p);
    }
    canvas.drawCircle(Offset(x, y), 3, p);
  }

  @override
  bool shouldRepaint(_Connector old) =>
      old.line != line ||
      old.color != color ||
      old.indent != indent ||
      old.open != open;
}
