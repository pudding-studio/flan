/// Extract only numeric transforms and validated color tokens from card CSS.
/// The renderer never evaluates CSS expressions or opens CSS resource URLs.
class RisuEffects {
  static final color = RegExp(r'#[0-9a-fA-F]{3,8}\b|rgba?\([0-9. %,]+\)');
  static final _frames = RegExp(
    r'@keyframes\s+([\w-]+)\s*\{((?:\s*(?:from|to|\d{1,3}%)\s*\{[^{}]*\})+)\s*\}',
  );
  static final _frame = RegExp(r'(from|to|\d{1,3}%)\s*\{([^{}]*)\}');
  static final _value = RegExp(r'-?(?:\d{1,4}(?:\.\d+)?|\.\d+)');

  static Map<String, String> keyframes(String css) {
    final result = <String, String>{};
    for (final match in _frames.allMatches(css).take(32)) {
      final steps = <String>[];
      for (final step in _frame.allMatches(match[2]!).take(12)) {
        final percent = switch (step[1]) {
          'from' => 0,
          'to' => 100,
          _ => int.parse(step[1]!.replaceAll('%', '')),
        };
        if (percent > 100) continue;
        final body = step[2]!;
        double read(String key, double fallback, double low, double high) {
          final i = body.indexOf(key);
          if (i < 0) return fallback;
          final m = _value.firstMatch(body.substring(i + key.length).trim());
          if (m == null || m.start != 0) return fallback;
          return (double.tryParse(m[0]!) ?? fallback).clamp(low, high);
        }

        steps.add(
          [
            percent,
            read('opacity:', 1, 0, 1),
            read('translateX(', 0, -80, 80),
            read('translateY(', 0, -80, 80),
            read('scale(', 1, 0.1, 3),
            read('rotate(', 0, -720, 720),
          ].join(','),
        );
      }
      if (steps.length >= 2) result[match[1]!] = steps.join('|');
    }
    return result;
  }

  static void parse(
    String name,
    String value,
    Map<String, String> data,
    Map<String, String> frames,
  ) {
    if (value.length > 256) return;
    if (name == 'grid-template-columns') {
      final repeat = RegExp(r'repeat\(\s*(\d+)').firstMatch(value);
      final count =
          int.tryParse(repeat?[1] ?? '') ?? value.split(RegExp(r'\s+')).length;
      data['data-cols'] = count.clamp(1, 6).toString();
    } else if ((name == 'background' || name == 'background-image') &&
        value.startsWith('linear-gradient(')) {
      final colors = color.allMatches(value).take(6).map((m) => m[0]!).toList();
      if (colors.length < 2) return;
      final angle = RegExp(r'(-?\d{1,3})deg').firstMatch(value)?[1];
      data['data-gradient'] = [angle ?? '180', ...colors].join('|');
    } else if (name == 'box-shadow') {
      final c = color.firstMatch(value)?[0];
      if (c == null) return;
      final sizes =
          _value
              .allMatches(value.replaceFirst(c, ''))
              .take(3)
              .map((m) => m[0]!)
              .toList();
      if (sizes.length == 3) data['data-shadow'] = [...sizes, c].join('|');
    } else if (name == 'animation') {
      final parts = value.split(RegExp(r'\s+'));
      final step = parts.where(frames.containsKey).firstOrNull;
      final speed = RegExp(r'([\d.]+)(ms|s)\b').firstMatch(value);
      if (step == null || speed == null) return;
      final t =
          (double.tryParse(speed[1]!) ?? 1) * (speed[2] == 'ms' ? 1 : 1000);
      if (!t.isFinite || t <= 0) return;
      data['data-frames'] = frames[step]!;
      data['data-duration'] = t.round().clamp(100, 30000).toString();
      if (parts.contains('infinite')) {
        data['data-repeat'] = parts.contains('alternate') ? 'reverse' : 'loop';
      }
    }
  }
}
