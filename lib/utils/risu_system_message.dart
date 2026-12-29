/// Risu sends instructions after the conversation starts as User turns with
/// a leading "system:" label. Only inspect the start of an instruction, never
/// search the conversation or a merged request for labels.
class RisuSystemMessage {
  static final _label = RegExp(
    r'\s*system[ \t]*[:：][ \t]*',
    caseSensitive: false,
  );

  static String wrap(String text) => normalize('system: $text');

  /// A conditional can leave a bare label or reveal another one. Existing
  /// presets may already contain both. Preserve the spacing of a single label.
  static String normalize(String text, {bool hasSystemRole = false}) {
    final first = _label.matchAsPrefix(text);
    if (first == null) return text;
    var end = first.end;
    while (true) {
      final next = _label.matchAsPrefix(text, end);
      if (next == null) break;
      end = next.end;
    }
    final body = text.substring(end);
    if (body.trim().isEmpty) return '';
    if (hasSystemRole) return body;
    if (end == first.end) return text;
    return '${text.substring(0, first.end)}$body';
  }
}
