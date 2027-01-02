import 'dart:convert';

/// An interpreter for the expression and statement subset used by card
/// controls. There is no host-language eval, browser, filesystem or FFI.
/// One invocation edits a private copy and commits only on success.
class RisuScript {
  final _assignments = <String,List<Map>>{};
  final _functions = <String, _Function>{};
  final Map<String, String> defaults;
  static final identifier = RegExp(r'^[A-Za-z_][A-Za-z_0-9]{0,79}$');

  RisuScript(this.defaults, Iterable<Map> sources) {
    for (final source in sources) {
      if(source['type']=='v2SetVar' && source['event'] is String){
        _assignments.putIfAbsent(source['event'],()=>[]).add(source);
        continue;
      }
      final code = source['code'];
      if (code is! String || code.length > 131072) continue;
      final lua = source['type'] == 'triggerlua';
      try {
        _readFunctions(_tokens(code, lua), lua);
      } on FormatException {
        // Unrelated broken extensions do not disable other controls.
      }
    }
  }

  bool contains(String name) => _functions.containsKey(name) || _assignments.containsKey(name);

  /// Only named calls or bounded, local click handlers are accepted.
  Map<String, String>? run(
    String action,
    Map<String, String> vars, {
    int messageCount = 0,
    String message = '',
    bool inline = false,
  }) {
    if (action.length > 512) return null;
    final vm = _Invocation(this, {...vars}, messageCount, message);
    try {
      if (inline) {
        final body = _tokens(action, false);
        _Frame(vm, _Function(false, [], body), const []).run();
      } else {
        if (!identifier.hasMatch(action) || !contains(action)) return null;
        if(_functions.containsKey(action)) vm.call(action, [0, message]);
        for(final e in _assignments[action]??const <Map>[]){
          final key=e['var'] as String;
          final value=e['value'] as String;
          if(e['operator']=='='){vm.vars[key]=value;continue;}
          final a=num.tryParse(vm.vars[key]??defaults[key]??'0');
          final b=num.tryParse(value);
          if(a==null||b==null)return null;
          final result=switch(e['operator']){
            '+='=>a+b,'-='=>a-b,'*='=>a*b,'/='=>a/b,_=>double.nan
          };
          if(!result.isFinite)return null;
          vm.vars[key]=result.toString();
        }
      }
      return vm.vars;
    } on Object {
      // Never persist partial changes from a malformed or unsupported script.
      return null;
    }
  }

  static final _lex = RegExp(
    r'''[A-Za-z_$][A-Za-z0-9_$]*|\d+(?:\.\d+)?|===|!==|==|~=|!=|>=|<=|=>|&&|\|\||\.\.|\+=|-=|\+\+|--|[^\s]''',
  );

  static List<String> _tokens(String code, bool lua) {
    final tokens = <String>[];
    var i = 0;
    void skip(String end, int start, {bool required = true}) {
      final j = code.indexOf(end, start);
      if (j < 0 && required) throw const FormatException();
      i = j < 0 ? code.length : j + end.length;
    }

    while (i < code.length) {
      if (tokens.length >= 20000) throw const FormatException();
      if (code.codeUnitAt(i) <= 32) {
        i++;
      } else if (lua && code.startsWith('--[[', i)) {
        skip(']]', i + 4);
      } else if (code.startsWith(lua ? '--' : '//', i)) {
        skip('\n', i + 2, required: false);
      } else if (!lua && code.startsWith('/*', i)) {
        skip('*/', i + 2);
      } else if (lua && code.startsWith('[[', i)) {
        final start = i + 2;
        skip(']]', start);
        tokens.add(jsonEncode(code.substring(start, i - 2)));
      } else if (const ["'", '"', '`'].contains(code[i])) {
        final start = i;
        final quote = code[i++];
        while (i < code.length && code[i] != quote) {
          i += code[i] == '\\' ? 2 : 1;
        }
        if (i >= code.length) throw const FormatException();
        tokens.add(code.substring(start, ++i));
      } else {
        final token = _lex.matchAsPrefix(code, i);
        if (token == null) throw const FormatException();
        tokens.add(token[0]!);
        i = token.end;
      }
    }
    return tokens;
  }

  void _readFunctions(List<String> t, bool lua) {
    String at(int i) => i >= 0 && i < t.length ? t[i] : '';
    for (var i = 0; i < t.length && _functions.length < 256; i++) {
      final named = t[i] == 'function';
      if (!named && (lua || t[i] != '=>')) continue;
      var name = at(i + 1);
      var start = i + 2;
      if (named && name == '(') {
        // onOutput = async(function(id) ... end)
        name = at(i - 1) == '=' ? at(i - 2) : at(i - 4);
        start = i + 1;
      } else if (!named) {
        start = i - 1;
        while (start > 0 && at(start) != '(' && i - start < 32) {
          start--;
        }
        if (at(start - 1) != '=') continue;
        name = at(start - 2);
      }
      if (!identifier.hasMatch(name) || at(start) != '(') continue;
      final args = <String>[];
      for (start++; start < t.length && t[start] != ')'; start++) {
        if (t[start] != ',') args.add(t[start]);
        if (args.length > 16) break;
      }
      if (at(start++) != ')') continue;
      if (!named && at(start++) != '=>') continue;
      if (!lua && at(start++) != '{') continue;
      int depth = 1, end = start;
      for (; end < t.length; end++) {
        final token = t[end];
        if (lua
            ? const {'function', 'if', 'do'}.contains(token)
            : token == '{') {
          depth++;
        }
        if (token == (lua ? 'end' : '}') && --depth == 0) break;
      }
      if (end == t.length) break;
      _functions[name] = _Function(lua, args, t.sublist(start, end));
      i = end;
    }
  }
}

class _Function {
  final bool lua;
  final List<String> args, body;
  _Function(this.lua, this.args, this.body);
}

class _Invocation {
  final RisuScript program;
  final Map<String, String> vars;
  final int count;
  final String message;
  int budget = 3000, depth = 0;
  _Invocation(this.program, this.vars, this.count, this.message);

  void write(String key, Object? value) {
    if (key.isEmpty ||
        key.length > 96 ||
        vars.length >= 128 && !vars.containsKey(key)) {
      throw const FormatException();
    }
    final text = value?.toString() ?? '';
    if (text.length > 2048 || text.contains('{{')) {
      throw const FormatException();
    }
    vars[key] = text;
    if (vars.values.fold<int>(0, (n, v) => n + v.length) > 16384) {
      throw const FormatException();
    }
  }

  Object? call(String name, List<Object?> args) {
    final fn = program._functions[name];
    if (fn != null) {
      if (++depth > 12) throw const FormatException();
      final value = _Frame(this, fn, args).run();
      depth--;
      return value;
    }
    switch (name) {
      case 'getChatVar':
      case 'getVar':
      case 'getvar':
        final key = args.last as String;
        return vars[key] ?? program.defaults[key] ?? 'null';
      case 'setChatVar':
      case 'setVar':
      case 'setvar':
        write(args[args.length - 2] as String, args.last);
        return null;
      case 'getChatLength':
        return count;
      case 'getChat':
        // Some refresh helpers write the same value back to force a redraw.
        return const _ChatReference();
      case 'setChat':
        if (args.last is! _ChatReference) throw const FormatException();
        return null;
      case 'getMessage':
        return message;
      case 'tostring':
      case 'String':
        return args.first.toString();
      case 'tonumber':
      case 'Number':
      case 'parseInt':
        return num.tryParse(args.first.toString());
      case 'reloadDisplay':
      case 'reloadChat':
      case 'log':
        return null;
      default:
        throw const FormatException();
    }
  }
}

class _ChatReference {
  const _ChatReference();
}

class _Frame {
  final _Invocation vm;
  final _Function fn;
  final locals = <String, Object?>{};
  int pos = 0;
  Object? result;
  bool returned = false;
  _Frame(this.vm, this.fn, List<Object?> args) {
    for (final (i, name) in fn.args.indexed) {
      locals[name] = i < args.length ? args[i] : null;
    }
  }
  String get peek => pos < fn.body.length ? fn.body[pos] : '';
  String next() {
    if (--vm.budget < 0 || peek.isEmpty) throw const FormatException();
    return fn.body[pos++];
  }

  bool take(String t) {
    if (peek != t) return false;
    next();
    return true;
  }

  void expect(String t) {
    if (!take(t)) throw const FormatException();
  }

  bool truth(Object? v) =>
      v != null && v != false && (fn.lua || v != 0 && v != '');
  Object? run() {
    block(true, 0);
    if (peek.isNotEmpty) throw const FormatException();
    return result;
  }

  void block(bool execute, int level) {
    if (level > 24) throw const FormatException();
    while (peek.isNotEmpty &&
        !const {'end', 'else', 'elseif', '}'}.contains(peek)) {
      statement(execute && !returned, level);
    }
  }

  void statement(bool execute, int level) {
    if (level > 24) throw const FormatException();
    if (take(';')) return;
    if (take('if')) {
      bool test() {
        if (!fn.lua) expect('(');
        final v = expr(execute);
        expect(fn.lua ? 'then' : ')');
        return execute && truth(v);
      }

      var yes = test();
      if (fn.lua) {
        block(yes, level + 1);
        while (take('elseif')) {
          final condition = expr(execute && !yes);
          expect('then');
          block(execute && !yes && truth(condition), level + 1);
          yes = yes || truth(condition);
        }
        if (take('else')) block(execute && !yes, level + 1);
        expect('end');
      } else {
        statement(yes, level + 1);
        if (take('else')) statement(execute && !yes, level + 1);
      }
    } else if (!fn.lua && take('{')) {
      block(execute, level + 1);
      expect('}');
    } else if (take('return')) {
      final value =
          const {'', ';', 'end', '}', 'else', 'elseif'}.contains(peek)
              ? null
              : expr(execute);
      if (execute) {
        result = value;
        returned = true;
      }
    } else {
      if (const {'local', 'let', 'var', 'const', 'await'}.contains(peek)) {
        next();
      }
      final name = next();
      if (!RisuScript.identifier.hasMatch(name)) throw const FormatException();
      if (name == 'document' && peek == '.') {
        dom(execute);
      } else if (peek == '(') {
        call(name, execute);
      } else {
        final op = next();
        if (!const {'=', '+=', '-=', '++', '--'}.contains(op)) {
          throw const FormatException();
        }
        final value = op == '++' || op == '--' ? 1 : expr(execute);
        if (execute) {
          locals[name] = op == '=' ? value : binary(op[0], locals[name], value);
        }
      }
    }
    take(';');
  }

  // A small, virtual DOM. Only state for card-owned element IDs is stored.
  void dom(bool execute) {
    expect('.');
    expect('getElementById');
    expect('(');
    final id = expr(execute);
    expect(')');
    expect('.');
    final prop = next();
    if (prop == 'classList') {
      expect('.');
      final op = next();
      expect('(');
      final name = expr(execute);
      expect(')');
      if (!const {'toggle', 'add', 'remove'}.contains(op)) {
        throw const FormatException();
      }
      final key = '@class:$id:$name';
      if (execute) {
        vm.write(
          key,
          op == 'add' || op == 'toggle' && vm.vars[key] != '1' ? 1 : 0,
        );
      }
    } else {
      if (prop == 'style') {
        expect('.');
        expect('display');
      } else if (prop != 'textContent') {
        throw const FormatException();
      }
      expect('=');
      final value = expr(execute);
      if (execute) vm.write('@$prop:$id', value);
    }
  }

  Object? call(String name, bool execute) {
    expect('(');
    final args = <Object?>[];
    if (peek != ')') {
      do {
        args.add(expr(execute));
        if (args.length > 16) throw const FormatException();
      } while (take(','));
    }
    expect(')');
    return execute ? vm.call(name, args) : null;
  }

  static const precedence = {
    '||': 1,
    'or': 1,
    '&&': 2,
    'and': 2,
    '==': 3,
    '===': 3,
    '!=': 3,
    '!==': 3,
    '~=': 3,
    '>': 4,
    '>=': 4,
    '<': 4,
    '<=': 4,
    '..': 5,
    '+': 5,
    '-': 5,
    '*': 6,
    '/': 6,
    '%': 6,
  };

  Object? expr(bool execute, [int min = 0]) {
    if (++vm.depth > 40) throw const FormatException();
    final t = next();
    Object? left;
    if (t == '(') {
      left = expr(execute);
      expect(')');
    } else if (t == '!' || t == 'not' || t == '-') {
      final v = expr(execute, 7);
      if (execute) left = t == '-' ? -(v as num) : !truth(v);
    } else if (peek == '(' && RisuScript.identifier.hasMatch(t)) {
      left = call(t, execute);
    } else if (execute) {
      if (t.startsWith('"') || t.startsWith("'") || t.startsWith('`')) {
        left = t
            .substring(1, t.length - 1)
            .replaceAllMapped(
              RegExp(r'\\(.)'),
              (m) => m[1] == 'n' ? '\n' : m[1]!,
            );
      } else if (t == 'true' || t == 'false') {
        left = t == 'true';
      } else if (t == 'null' || t == 'nil' || t == 'undefined') {
        left = null;
      } else if (locals.containsKey(t)) {
        left = locals[t];
      } else {
        left = num.parse(t);
      }
    }
    if (take('.')) {
      expect('data');
      if (execute && left is! _ChatReference) throw const FormatException();
    }
    while ((precedence[peek] ?? -1) >= min) {
      final op = next();
      final skip =
          (op == '||' || op == 'or') && truth(left) ||
          (op == '&&' || op == 'and') && !truth(left);
      final right = expr(execute && !skip, precedence[op]! + 1);
      if (execute && !skip) left = binary(op, left, right);
    }
    if (min == 0 && !fn.lua && take('?')) {
      final yes = truth(left);
      final a = expr(execute && yes);
      expect(':');
      final b = expr(execute && !yes);
      left = yes ? a : b;
    }
    vm.depth--;
    return left;
  }

  Object? binary(String op, Object? a, Object? b) {
    if (op == '..' || op == '+' && (a is String || b is String)) {
      final joined = '$a$b';
      if (joined.length > 4096) throw const FormatException();
      return joined;
    }
    return switch (op) {
      '==' || '===' => a == b,
      '!=' || '!==' || '~=' => a != b,
      '&&' || 'and' || '||' || 'or' => b,
      '>' => (a as num) > (b as num),
      '<' => (a as num) < (b as num),
      '>=' => (a as num) >= (b as num),
      '<=' => (a as num) <= (b as num),
      '+' => (a as num) + (b as num),
      '-' => (a as num) - (b as num),
      '*' => (a as num) * (b as num),
      '/' => (a as num) / (b as num),
      '%' => (a as num) % (b as num),
      _ => throw const FormatException(),
    };
  }
}
