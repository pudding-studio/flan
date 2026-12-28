import '../models/prompt/prompt_condition.dart';
import '../utils/cbs/cbs_context.dart';
import '../utils/cbs/cbs_parser.dart';

/// The variables read by one IF/WHEN header. Only conditions backed by the
/// selected main prompt can be resolved here. Never render branch contents.
class PromptOptionBinding {
  final String expression;
  final bool whenOperators;
  final Set<PromptCondition> conditions;
  final Map<String, PromptCondition> _keywords;

  PromptOptionBinding._(
    this.expression,
    this.whenOperators,
    this.conditions,
    this._keywords,
  );

  bool? evaluate(Map<int, String> states, Map<String, String> globals) {
    if (conditions.any((c) => !states.containsKey(c.id))) return null;
    final context = CbsContext(
      globalVars: globals,
      keywords: {
        for (final e in _keywords.entries)
          e.key:
              e.value.type == ConditionType.toggle
                  ? globals['toggle_${e.key}']!
                  : states[e.value.id]!,
      },
    );
    return CbsParser.testCondition(
      expression,
      context,
      whenOperators: whenOperators,
    );
  }
}

/// A condition may be referenced by its display name or RisuAI key. Only
/// bind unambiguous names, and cache the lookup across rows and languages.
class PromptOptionIndex {
  final _aliases = <String, PromptCondition?>{};
  final _cache = <(String, bool), PromptOptionBinding?>{};

  PromptOptionIndex(Iterable<PromptCondition> conditions) {
    for (final c in conditions) {
      for (final key in {c.variableName, c.name}) {
        if (key == null || key.isEmpty || c.id == null) continue;
        _aliases[key] = _aliases.containsKey(key) ? null : c;
      }
    }
  }

  PromptOptionBinding? bind(String expression, bool whenOperators) =>
      _cache.putIfAbsent((
        expression,
        whenOperators,
      ), () => _match(expression, whenOperators));

  static final _macro = RegExp(r'{{([^{}:]*)');
  static const _comparisons = {
    'equal',
    'notequal',
    'greater',
    'less',
    'greaterequal',
    'lessequal',
    'and',
    'or',
    'not',
  };

  PromptOptionBinding? _match(String expression, bool whenOperators) {
    if (_aliases.isEmpty ||
        expression.length > 2048 ||
        expression.contains('{#')) {
      return null;
    }
    final used = <PromptCondition>{};
    final keywords = <String, PromptCondition>{};
    var header = expression.replaceAll(
      RegExp(r'{{\s*jbtoggled\s*}}', caseSensitive: false),
      '{{getglobalvar::toggle_$cbsJailbreakToggleKey}}',
    );
    if (!whenOperators && _aliases[header]?.type == ConditionType.toggle) {
      header = '{{getglobalvar::toggle_$header}}';
    }

    // Only permit option reads, comparisons and arithmetic. An expression
    // involving runtime chat state must still be selectable manually.
    for (final match in _macro.allMatches(header)) {
      final name = match[1]!;
      final function = normalizeCbsName(name);
      if (name.startsWith('? ') ||
          function == 'getglobalvar' ||
          _comparisons.contains(function)) {
        continue;
      }
      final c = _aliases[name];
      if (c == null || !header.startsWith('}}', match.end)) return null;
      used.add(c);
      keywords[name] = c;
    }

    // Let the same evaluator used for chat identify every toggle read,
    // including @toggle_key calculations and WHEN's tis/tisnot operators.
    var missing = false;
    String unknown(String _) {
      missing = true;
      return 'null';
    }

    final context = CbsContext(
      keywords: {for (final key in keywords.keys) key: '0'},
      chatVarReader: unknown,
      globalVarReader: (key) {
        if (!key.startsWith('toggle_')) return unknown(key);
        final condition = _aliases[key.substring('toggle_'.length)];
        if (condition == null) return unknown(key);
        used.add(condition);
        return '0';
      },
    );
    final result = CbsParser.testCondition(
      header,
      context,
      whenOperators: whenOperators,
    );
    if (missing || used.isEmpty || result == null) return null;
    // A partial preset export can contain a select without its choices.
    // In that case keep the manual text previews available.
    for (final c in used) {
      if (c.type == ConditionType.singleSelect &&
          (c.options.isEmpty || c.options.any((o) => o.name.trim().isEmpty))) {
        return null;
      }
    }
    return PromptOptionBinding._(header, whenOperators, used, keywords);
  }
}
