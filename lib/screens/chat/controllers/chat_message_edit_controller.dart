import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../models/chat/chat_message.dart';

/// The caret scrolls inside the editor. The reversed conversation must not
/// apply a second implicit scroll against its non-zero viewport anchor.
class ChatEditScrollPhysics extends ScrollPhysics {
  const ChatEditScrollPhysics({super.parent});

  @override
  ChatEditScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      ChatEditScrollPhysics(parent: buildParent(ancestor));

  @override
  bool get allowImplicitScrolling => false;
}

/// Owns the active inline edit, including when its row leaves the list cache.
class ChatMessageEditController {
  final VoidCallback _onChanged;
  final fieldKey = GlobalKey();
  final input = TextEditingController();
  final focusNode = FocusNode();
  int? _id;
  double _height = 0;
  double _innerHeight = 0;
  double? _originalOffset;
  double? _adjustedOffset;
  bool _scheduled = false;
  bool saving = false;

  ChatMessageEditController({required VoidCallback onChanged})
    : _onChanged = onChanged {
    focusNode.addListener(_onFocus);
    input.addListener(reveal);
  }

  bool get active => _id != null;
  bool isEditing(ChatMessage message) => active && message.id == _id;

  void start(ChatMessage message) {
    if (message.id == null || saving) return;
    _id = message.id;
    _originalOffset = _adjustedOffset = null;
    input.value = TextEditingValue(
      text: message.content,
      selection: const TextSelection.collapsed(offset: 0),
    );
    _onChanged();
    reveal();
  }

  void cancel() {
    if (!active || saving) return;
    focusNode.unfocus();
    final context = fieldKey.currentContext;
    if (context != null && _originalOffset != null) {
      final position = Scrollable.of(context).position;
      if (position.pixels == _adjustedOffset) {
        position.jumpTo(_originalOffset!);
      }
    }
    _id = null;
    _onChanged();
  }

  // Leave space for the inline action row, divider and a small margin.
  double get maxFieldHeight => (_height - 56).clamp(32.0, double.infinity);

  void setViewportHeight(double height) {
    if (_height == height) return;
    _height = height;
    reveal();
  }

  void _onFocus() {
    if (focusNode.hasFocus) reveal();
  }

  // Rotation can shorten the field even when the keyboard inset decreases.
  bool onFieldResize(ScrollMetricsNotification notification) {
    final previous = _innerHeight;
    _innerHeight = notification.metrics.viewportDimension;
    if (_innerHeight < previous &&
        focusNode.hasFocus &&
        input.selection.isValid) {
      notification.context
          .findAncestorStateOfType<EditableTextState>()
          ?.bringIntoView(input.selection.extent);
    }
    return false;
  }

  Rect? get _editBounds {
    final box = fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    final viewport = RenderAbstractViewport.of(box);
    final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
    return origin & Size(box.size.width, box.size.height + 32);
  }

  bool overlapsBottom(double extent) {
    if (!active) return false;
    final bounds = _editBounds;
    return bounds != null &&
        bounds.bottom > _height - extent &&
        bounds.top < _height;
  }

  void reveal() {
    if (!active || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final context = fieldKey.currentContext;
      if (!active || context == null) return;
      final bounds = _editBounds;
      if (bounds == null) return;
      final position = Scrollable.of(context).position;
      // In this reversed list a positive offset moves a row down the screen.
      if (bounds.top >= 4 && bounds.bottom <= _height - 4) return;
      final delta =
          bounds.top < 4 ? 4 - bounds.top : _height - bounds.bottom - 4;
      final target = (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() <= 0.5) return;
      if (position.pixels != _adjustedOffset) _originalOffset = position.pixels;
      _adjustedOffset = target;
      position.jumpTo(target);
    });
  }

  void dispose() {
    _id = null;
    focusNode.dispose();
    input.dispose();
  }
}
