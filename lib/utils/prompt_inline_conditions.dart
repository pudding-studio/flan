/// Import-time choices for CBS blocks. This scanner never runs the template.
/// Unchosen and malformed blocks remain literal.
enum BranchChoice { keep, yes, no }

class _Block {
  final String tag;
  final String? expression;
  final bool whenOperators;
  final int start, body;
  int? middle, alternative;
  int endBody = 0, end = 0;
  _Block(this.tag, this.expression, this.start, this.body, this.whenOperators);
}

class PromptInlineConditions {
  final String text;
  final _blocks = <_Block>[];
  static final _braces = RegExp(r'{{|}}');
  static final _start = RegExp(r'^#(\w+)(?:\s+|::)?(.*)$', dotAll: true);

  PromptInlineConditions(this.text) {
    if (!text.contains('{{#')) return;
    var depth = 0, open = 0;
    final stack = <_Block>[];
    for (final m in _braces.allMatches(text)) {
      if (m[0] == '{{') {
        if (depth++ == 0) open = m.start;
        continue;
      }
      if (depth == 0 || --depth != 0) continue;
      final token = text.substring(open + 2, m.start).trim();
      if (const {':else', 'else', '#else'}.contains(token)) {
        if (stack.isEmpty) continue;
        final block = stack.last;
        if (block.middle != null) return;
        block.middle = open;
        block.alternative = m.end;
      } else if (token.startsWith('/') && !token.startsWith('//')) {
        if (stack.isEmpty) continue;
        final block = stack.removeLast();
        if (token != '/' &&
            token != '/${block.tag}' &&
            !(token == '/if' && block.tag == 'if_pure')) {
          return;
        }
        block.endBody = open;
        block.end = m.end;
      } else if (_start.firstMatch(token) case final match?) {
        final tag = match[1]!;
        final condition = match[2]!.trim();
        final isIf =
            const {'if', 'if_pure', 'when'}.contains(tag) &&
            condition.isNotEmpty;
        final block = _Block(
          tag,
          isIf ? condition : null,
          open,
          m.end,
          token.startsWith('#when::'),
        );
        stack.add(block);
        if (isIf) _blocks.add(block);
      }
    }
  }

  Iterable<String> get expressions =>
      _blocks.where((b) => b.end > 0).map((b) => b.expression!);

  late final _operators = {
    for (final b in _blocks)
      if (b.end > 0 && b.whenOperators) b.expression!,
  };
  bool usesWhenOperators(String key) => _operators.contains(key);

  /// Short literal examples for conditions with no source option list.
  (String, String) samples(String key) {
    final b =
        _blocks.where((b) => b.expression == key && b.end > 0).firstOrNull;
    if (b == null) return ('', '');
    String excerpt(int start, int end) {
      final part = text.substring(start, end - start > 160 ? start + 160 : end);
      return part.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    return (
      excerpt(b.body, b.middle ?? b.endBody),
      b.alternative == null ? '' : excerpt(b.alternative!, b.endBody),
    );
  }

  String resolve(Map<String, BranchChoice> choices) {
    if (_blocks.isEmpty || choices.isEmpty) return text;
    // Intervals are nested or disjoint, so each deletion can be applied against
    // the original offsets without rewriting or reparsing substituted values.
    final cuts = <(int, int)>[];
    for (final b in _blocks) {
      if (b.end == 0) continue;
      switch (choices[b.expression]) {
        case BranchChoice.yes:
          cuts.add((b.start, b.body));
          cuts.add((b.middle ?? b.endBody, b.end));
        case BranchChoice.no:
          cuts.add((b.start, b.alternative ?? b.end));
          cuts.add((b.endBody, b.end));
        default:
          continue;
      }
    }
    if (cuts.isEmpty) return text;
    cuts.sort((a, b) => a.$1.compareTo(b.$1));
    final out = StringBuffer();
    var pos = 0;
    for (final (from, to) in cuts) {
      if (from > pos) out.write(text.substring(pos, from));
      if (to > pos) pos = to;
    }
    return (out..write(text.substring(pos))).toString();
  }
}
