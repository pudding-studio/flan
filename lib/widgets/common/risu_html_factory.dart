import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

/// No image or background can resolve outside the card's custom widgets.
class RisuHtmlFactory extends WidgetFactory {
  @override
  ImageProvider? imageProviderFromNetwork(String url) => null;
  @override
  ImageProvider? imageProviderFromAsset(String url) => null;
  @override
  ImageProvider? imageProviderFromFileUri(String url) => null;
  @override
  ImageProvider? imageProviderFromDataUri(String dataUri) => null;

  @override
  Widget? buildFlex(
    BuildTree tree,
    List<Widget> children, {
    CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.center,
    required Axis direction,
    MainAxisAlignment mainAxisAlignment = MainAxisAlignment.start,
    double spacing = 0,
    TextBaseline textBaseline = TextBaseline.alphabetic,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    final gap = spacing.clamp(0.0, 32.0);
    final columns = int.tryParse(tree.element.attributes['data-cols'] ?? '');
    if (columns != null) {
      return LayoutBuilder(
        builder: (_, constraints) {
          final width = constraints.maxWidth;
          if (!width.isFinite) {
            return Column(mainAxisSize: MainAxisSize.min, children: children);
          }
          final count = math
              .min(columns, math.max(1, (width / 78).floor()))
              .clamp(1, 6);
          final cell = math.max(0.0, (width - gap * (count - 1)) / count);
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final child in children) SizedBox(width: cell, child: child),
            ],
          );
        },
      );
    }
    if (direction == Axis.vertical) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: gap,
        crossAxisAlignment:
            crossAxisAlignment == CrossAxisAlignment.baseline
                ? CrossAxisAlignment.start
                : crossAxisAlignment,
        children: children,
      );
    }
    // Button rows must fit even in a narrow bubble with large accessibility text.
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      textDirection: textDirection,
      alignment: WrapAlignment.values.byName(mainAxisAlignment.name),
      crossAxisAlignment: switch (crossAxisAlignment) {
        CrossAxisAlignment.end => WrapCrossAlignment.end,
        CrossAxisAlignment.center => WrapCrossAlignment.center,
        _ => WrapCrossAlignment.start,
      },
      children: children,
    );
  }

  @override
  Widget? buildDecoration(
    BuildTree tree,
    Widget child, {
    BoxBorder? border,
    BorderRadius? borderRadius,
    Color? color,
    DecorationImage? image,
  }) {
    final base = super.buildDecoration(
      tree,
      child,
      border: border,
      borderRadius: borderRadius,
      color: color,
    );
    final raw = tree.element.attributes['data-gradient'];
    if (raw == null ||
        base is! Container ||
        base.decoration is! BoxDecoration) {
      return base;
    }
    final stops = raw.split('|');
    final colors = stops.skip(1).map(_color).whereType<Color>().toList();
    if (colors.length < 2) return base;
    final angle = (double.tryParse(stops.first) ?? 180) * math.pi / 180;
    final end = Alignment(math.sin(angle), -math.cos(angle));
    return Container(
      decoration: (base.decoration as BoxDecoration).copyWith(
        gradient: LinearGradient(begin: -end, end: end, colors: colors),
      ),
      clipBehavior: base.clipBehavior,
      child: base.child,
    );
  }

  @override
  void parse(BuildTree tree) {
    super.parse(tree);
    final attrs = tree.element.attributes;
    final shadow = attrs['data-shadow']?.split('|');
    final frames = attrs['data-frames'];
    if (shadow == null && frames == null) return;
    tree.register(
      BuildOp.v2(
        onRenderBlock: (_, child) {
          Widget result = child;
          if (shadow != null && shadow.length == 4) {
            double size(int i) =>
                (double.tryParse(shadow[i]) ?? 0).clamp(-32.0, 32.0);
            result = DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: _color(shadow.last) ?? Colors.transparent,
                    offset: Offset(size(0), size(1)),
                    blurRadius: size(2).abs(),
                  ),
                ],
              ),
              child: result,
            );
          }
          if (frames != null) {
            final duration = int.tryParse(attrs['data-duration'] ?? '') ?? 1000;
            final repeat = attrs['data-repeat'];
            result = _CardAnimation(
              key: ObjectKey(tree.element),
              frames: frames,
              duration: duration,
              repeat: repeat,
              child: result,
            );
          }
          return result;
        },
      ),
    );
  }

  static Color? _color(String token) {
    if (token.startsWith('#')) {
      var hex = token.substring(1);
      if (hex.length == 3 || hex.length == 4) {
        hex = hex.split('').map((v) => '$v$v').join();
      }
      if (hex.length == 8) hex = hex.substring(6) + hex.substring(0, 6);
      if (hex.length == 6) hex = 'ff$hex';
      final n = int.tryParse(hex, radix: 16);
      return hex.length == 8 && n != null ? Color(n) : null;
    }
    final components =
        RegExp(
          r'[\d.]+',
        ).allMatches(token).map((m) => double.tryParse(m[0]!) ?? 0).toList();
    if (components.length < 3 || components.any((n) => !n.isFinite)) {
      return null;
    }
    int channel(int i) => components[i].clamp(0, 255).round();
    return Color.fromRGBO(
      channel(0),
      channel(1),
      channel(2),
      components.length == 4 ? components[3].clamp(0.0, 1.0) : 1.0,
    );
  }
}

class _CardAnimation extends StatefulWidget {
  final String frames;
  final String? repeat;
  final int duration;
  final Widget child;
  const _CardAnimation({
    super.key,
    required this.frames,
    required this.duration,
    required this.repeat,
    required this.child,
  });
  @override
  State<_CardAnimation> createState() => _CardAnimationState();
}

class _CardAnimationState extends State<_CardAnimation>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.duration),
  );
  late final steps =
      widget.frames
          .split('|')
          .map((frame) => frame.split(',').map(double.parse).toList())
          .toList()
        ..sort((a, b) => a[0].compareTo(b[0]));
  bool? reduced;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.disableAnimationsOf(context);
    if (reduced == disable) return;
    reduced = disable;
    if (disable) {
      controller.value = 1;
    } else if (widget.repeat != null) {
      controller.repeat(reverse: widget.repeat == 'reverse');
    } else {
      controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduced == true) return widget.child;
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (_, child) {
        final t = controller.value * 100;
        final after = steps.indexWhere((s) => s[0] >= t);
        final i = after < 0 ? steps.length - 1 : after;
        final a = steps[math.max(0, i - 1)], b = steps[i];
        final fraction =
            b[0] == a[0] ? 1.0 : ((t - a[0]) / (b[0] - a[0])).clamp(0.0, 1.0);
        double lerp(int k) => a[k] + (b[k] - a[k]) * fraction;
        return Opacity(
          opacity: lerp(1),
          child: Transform.translate(
            offset: Offset(lerp(2), lerp(3)),
            child: Transform.rotate(
              angle: lerp(5) * math.pi / 180,
              child: Transform.scale(scale: lerp(4), child: child),
            ),
          ),
        );
      },
    );
  }
}
