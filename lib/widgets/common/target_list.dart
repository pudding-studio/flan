import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// Keep the normal feed and refresh behavior until an external navigation
/// needs to land on a specific item of unknown height.
class TargetList extends StatelessWidget {
  const TargetList({
    super.key,
    required this.initialIndex,
    required this.itemCount,
    required this.itemBuilder,
  });
  final int initialIndex, itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.symmetric(vertical: 8);
    if (initialIndex < 0) {
      return ListView.builder(
        padding: padding,
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      );
    }
    return ScrollablePositionedList.builder(
      initialScrollIndex: initialIndex,
      itemCount: itemCount,
      padding: padding,
      itemBuilder: itemBuilder,
      physics: const AlwaysScrollableScrollPhysics(),
    );
  }
}
