import 'card_fields.dart';

/// Bounded subset for patterns from files. Unsupported syntax is kept in
/// sourceData but never executed as code. Callers also limit input length.
RegExp? cardPattern(String raw, {String flags = '', bool sensitive = true}) {
  if (raw.startsWith('/') && raw.lastIndexOf('/') > 0) {
    final end = raw.lastIndexOf('/');
    flags = raw.substring(end + 1);
    raw = raw.substring(1, end);
  }
  if (raw.isEmpty ||
      raw.length > 256 ||
      RegExp('[^gimsu]').hasMatch(flags) ||
      RegExp(r'\\[1-9]|\\k<|\)[?+*{]|\(\?(?!:)|\(\*').hasMatch(raw)) {
    return null;
  }
  final shape = raw
      .replaceAll(RegExp(r'\\.'), 'x')
      .replaceAll(RegExp(r'\[[^\]]+\]'), 'x');
  if (RegExp(r'[+*]|\{\d').allMatches(shape).length > 3 ||
      RegExp(r'([^\s])[+*]\??\1[+*]').hasMatch(shape)) {
    return null;
  }
  for (final m in RegExp(r'\{(\d+)(?:,(\d*))?\}').allMatches(shape)) {
    if ((intValue(m[1]) ?? 999) > 128 || (intValue(m[2]) ?? 0) > 128) {
      return null;
    }
  }
  try {
    return RegExp(
      raw,
      caseSensitive: sensitive && !flags.contains('i'),
      unicode: flags.contains('u'),
      multiLine: flags.contains('m'),
      dotAll: flags.contains('s'),
    );
  } on FormatException {
    return null;
  }
}
