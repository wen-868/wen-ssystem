/// ZXForm Engine — AST 白名单表达式求值器
///
/// 联动/守卫/计算规则全部用声明式表达式，不执行任意脚本：
///  - 词法分析 → 递归下降解析 → AST → 白名单求值
///  - 只支持：数字/字符串/布尔、字段引用($key)、比较、逻辑、算术
///  - 白名单函数：sum/count/len/min/max/coalesce/round/has/validateAll/stockOk
///  - 未知标识符返回 null，不抛异常——AI 传入的非法字段填不进来
///
/// Dart 2.17 兼容。

/// Token 类型。
enum _TokType {
  number,
  string,
  ident,
  fieldRef, // $key
  op,
  lparen,
  rparen,
  comma,
  eof,
}

class _Token {
  final _TokType type;
  final String text;
  final dynamic value;

  const _Token(this.type, this.text, this.value);

  @override
  String toString() => '$type($text)';
}

/// 词法分析器。
class _Lexer {
  final String src;
  int _pos = 0;

  _Lexer(this.src);

  bool get _eof => _pos >= src.length;
  String get _cur => _eof ? '' : src[_pos];

  void _skipWs() {
    while (!_eof && (_cur == ' ' || _cur == '\t' || _cur == '\n' || _cur == '\r')) {
      _pos++;
    }
  }

  List<_Token> tokenize() {
    final out = <_Token>[];
    while (true) {
      _skipWs();
      if (_eof) {
        out.add(const _Token(_TokType.eof, '', null));
        break;
      }

      final c = _cur;

      // 括号/逗号
      if (c == '(') {
        out.add(const _Token(_TokType.lparen, '(', null));
        _pos++;
        continue;
      }
      if (c == ')') {
        out.add(const _Token(_TokType.rparen, ')', null));
        _pos++;
        continue;
      }
      if (c == ',') {
        out.add(const _Token(_TokType.comma, ',', null));
        _pos++;
        continue;
      }

      // 字段引用 $key
      if (c == '\$') {
        _pos++;
        final start = _pos;
        while (!_eof && (_isIdentChar(_cur) || _cur == '.')) _pos++;
        final name = src.substring(start, _pos);
        out.add(_Token(_TokType.fieldRef, name, name));
        continue;
      }

      // 字符串
      if (c == "'" || c == '"') {
        final quote = c;
        _pos++;
        final start = _pos;
        while (!_eof && _cur != quote) _pos++;
        final text = src.substring(start, _pos);
        if (!_eof) _pos++; // 跳过闭合引号
        out.add(_Token(_TokType.string, text, text));
        continue;
      }

      // 数字
      if (_isDigit(c) || (c == '-' && _pos + 1 < src.length && _isDigit(src[_pos + 1]))) {
        final start = _pos;
        if (_cur == '-') _pos++;
        while (!_eof && (_isDigit(_cur) || _cur == '.')) _pos++;
        final text = src.substring(start, _pos);
        final num val = num.tryParse(text) ?? 0;
        out.add(_Token(_TokType.number, text, val));
        continue;
      }

      // 标识符（函数名/true/false/null）
      if (_isIdentStart(c)) {
        final start = _pos;
        while (!_eof && _isIdentChar(_cur)) _pos++;
        final text = src.substring(start, _pos);
        out.add(_Token(_TokType.ident, text, text));
        continue;
      }

      // 运算符（多字符优先）
      final two = _eof ? '' : src.substring(_pos, (_pos + 2).clamp(0, src.length));
      if (two == '>=' || two == '<=' || two == '==' || two == '!=' || two == '&&' || two == '||') {
        out.add(_Token(_TokType.op, two, two));
        _pos += 2;
        continue;
      }
      if ('+-*/%><!'.contains(c)) {
        out.add(_Token(_TokType.op, c, c));
        _pos++;
        continue;
      }

      // 未知字符：跳过，不中断（保守策略）
      _pos++;
    }
    return out;
  }

  bool _isDigit(String c) => c.isNotEmpty && c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
  bool _isIdentStart(String c) => c.isNotEmpty && (c == '_' || (c.codeUnitAt(0) >= 65 && c.codeUnitAt(0) <= 90) || (c.codeUnitAt(0) >= 97 && c.codeUnitAt(0) <= 122));
  bool _isIdentChar(String c) => _isIdentStart(c) || _isDigit(c);
}

/// AST 节点抽象。
abstract class _Node {
  dynamic eval(Map<String, dynamic> ctx, Set<String> allowedFuncs);
}

class _Literal extends _Node {
  final dynamic value;
  _Literal(this.value);
  @override
  dynamic eval(Map<String, dynamic> ctx, Set<String> allowedFuncs) => value;
}

class _FieldRef extends _Node {
  final String key;
  _FieldRef(this.key);
  @override
  dynamic eval(Map<String, dynamic> ctx, Set<String> ignored) => ctx[key];
}

class _Unary extends _Node {
  final String op;
  final _Node operand;
  _Unary(this.op, this.operand);
  @override
  dynamic eval(Map<String, dynamic> ctx, Set<String> allowedFuncs) {
    final v = operand.eval(ctx, allowedFuncs);
    if (op == '!') return _truthy(v) == false;
    if (op == '-') return -(_toNum(v));
    return v;
  }
}

class _Binary extends _Node {
  final String op;
  final _Node left;
  final _Node right;
  _Binary(this.op, this.left, this.right);
  @override
  dynamic eval(Map<String, dynamic> ctx, Set<String> allowedFuncs) {
    final l = left.eval(ctx, allowedFuncs);
    final r = right.eval(ctx, allowedFuncs);

    switch (op) {
      case '+':
        // 字符串拼接 or 数值相加
        if (l is String || r is String) return '${l ?? ''}${r ?? ''}';
        return _toNum(l) + _toNum(r);
      case '-':
        return _toNum(l) - _toNum(r);
      case '*':
        return _toNum(l) * _toNum(r);
      case '/':
        final d = _toNum(r);
        return d == 0 ? 0 : _toNum(l) / d;
      case '%':
        final d = _toNum(r);
        return d == 0 ? 0 : _toNum(l) % d;
      case '>':
        return _toNum(l) > _toNum(r);
      case '<':
        return _toNum(l) < _toNum(r);
      case '>=':
        return _toNum(l) >= _toNum(r);
      case '<=':
        return _toNum(l) <= _toNum(r);
      case '==':
        return l == r;
      case '!=':
        return l != r;
      case '&&':
        return _truthy(l) && _truthy(r);
      case '||':
        return _truthy(l) || _truthy(r);
      default:
        return false;
    }
  }
}

class _Call extends _Node {
  final String name;
  final List<_Node> args;
  _Call(this.name, this.args);
  @override
  dynamic eval(Map<String, dynamic> ctx, Set<String> allowedFuncs) {
    // 白名单校验：不在清单内的函数一律返回 null
    if (!allowedFuncs.contains(name)) return null;
    final vals = args.map((a) => a.eval(ctx, allowedFuncs)).toList();
    return _callFunction(name, vals, ctx);
  }
}

/// 递归下降解析器。
class _Parser {
  final List<_Token> tokens;
  int _pos = 0;

  _Parser(this.tokens);

  _Token get _cur => tokens[_pos];
  bool _match(String text) {
    if (_cur.text == text && _cur.type != _TokType.eof) {
      _pos++;
      return true;
    }
    return false;
  }

  _Node parse() => _parseOr();

  _Node _parseOr() {
    var node = _parseAnd();
    while (_cur.text == '||') {
      _pos++;
      node = _Binary('||', node, _parseAnd());
    }
    return node;
  }

  _Node _parseAnd() {
    var node = _parseEquality();
    while (_cur.text == '&&') {
      _pos++;
      node = _Binary('&&', node, _parseEquality());
    }
    return node;
  }

  _Node _parseEquality() {
    var node = _parseComparison();
    while (_cur.text == '==' || _cur.text == '!=') {
      final op = _cur.text;
      _pos++;
      node = _Binary(op, node, _parseComparison());
    }
    return node;
  }

  _Node _parseComparison() {
    var node = _parseAdditive();
    while (_cur.text == '>' || _cur.text == '<' || _cur.text == '>=' || _cur.text == '<=') {
      final op = _cur.text;
      _pos++;
      node = _Binary(op, node, _parseAdditive());
    }
    return node;
  }

  _Node _parseAdditive() {
    var node = _parseMultiplicative();
    while (_cur.text == '+' || _cur.text == '-') {
      final op = _cur.text;
      _pos++;
      node = _Binary(op, node, _parseMultiplicative());
    }
    return node;
  }

  _Node _parseMultiplicative() {
    var node = _parseUnary();
    while (_cur.text == '*' || _cur.text == '/' || _cur.text == '%') {
      final op = _cur.text;
      _pos++;
      node = _Binary(op, node, _parseUnary());
    }
    return node;
  }

  _Node _parseUnary() {
    if (_cur.text == '!' || _cur.text == '-') {
      final op = _cur.text;
      _pos++;
      return _Unary(op, _parseUnary());
    }
    return _parsePrimary();
  }

  _Node _parsePrimary() {
    final tok = _cur;
    if (tok.type == _TokType.number || tok.type == _TokType.string) {
      _pos++;
      return _Literal(tok.value);
    }
    if (tok.type == _TokType.fieldRef) {
      _pos++;
      return _FieldRef(tok.text);
    }
    if (_match('(')) {
      final node = _parseOr();
      _match(')');
      return node;
    }
    if (tok.type == _TokType.ident) {
      _pos++;
      // 函数调用
      if (_cur.type == _TokType.lparen) {
        _pos++;
        final args = <_Node>[];
        if (_cur.type != _TokType.rparen) {
          args.add(_parseOr());
          while (_cur.type == _TokType.comma) {
            _pos++;
            args.add(_parseOr());
          }
        }
        _match(')');
        return _Call(tok.text, args);
      }
      // 字面量 true/false/null
      if (tok.text == 'true') return _Literal(true);
      if (tok.text == 'false') return _Literal(false);
      if (tok.text == 'null') return _Literal(null);
      // 无参白名单函数（validateAll / stockOk）——守卫条件直接用函数名
      if (ExprEvaluator.allowedFunctions.contains(tok.text)) {
        return _Call(tok.text, const []);
      }
      // 未知标识符 → null（保守）
      return _Literal(null);
    }
    // 兜底：消费掉，返回 null
    _pos++;
    return _Literal(null);
  }
}

/// 表达式求值器门面。
class ExprEvaluator {
  /// 白名单函数清单——新增函数需在此显式登记。
  static const Set<String> allowedFunctions = {
    'sum',
    'count',
    'len',
    'min',
    'max',
    'coalesce',
    'round',
    'has',
    'validateAll',
    'stockOk',
    'abs',
    'floor',
    'ceil',
  };

  /// 求值入口。解析失败返回 null，绝不抛异常打断渲染。
  static dynamic eval(String expr, Map<String, dynamic> ctx) {
    if (expr.trim().isEmpty) return null;
    try {
      final tokens = _Lexer(expr).tokenize();
      final ast = _Parser(tokens).parse();
      return ast.eval(ctx, allowedFunctions);
    } catch (_) {
      return null;
    }
  }

  /// 布尔求值——用于守卫/显隐条件。
  static bool evalBool(String expr, Map<String, dynamic> ctx) {
    return _truthy(eval(expr, ctx));
  }

  /// 数值求值——用于金额/小计计算。
  static num evalNum(String expr, Map<String, dynamic> ctx) {
    return _toNum(eval(expr, ctx));
  }
}

// ---------- 内部工具 ----------

bool _truthy(dynamic v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v.isNotEmpty && v != 'false';
  if (v is List) return v.isNotEmpty;
  if (v is Map) return v.isNotEmpty;
  return true;
}

num _toNum(dynamic v) {
  if (v is num) return v;
  if (v is String) return num.tryParse(v) ?? 0;
  if (v is bool) return v ? 1 : 0;
  return 0;
}

dynamic _callFunction(String name, List<dynamic> args, Map<String, dynamic> ctx) {
  switch (name) {
    case 'sum':
      // sum(items, 'subtotal') 或 sum(a, b, c)
      if (args.isNotEmpty && args[0] is List) {
        final list = args[0] as List;
        final key = args.length > 1 ? args[1]?.toString() : null;
        var total = 0.0;
        for (var i = 0; i < list.length; i++) {
          final item = list[i];
          if (item is Map) {
            total += key != null ? _toNum(item[key]) : _toNum(item);
          } else {
            total += _toNum(item);
          }
        }
        return total;
      }
      return args.fold<num>(0, (acc, v) => acc + _toNum(v));

    case 'count':
      if (args.isNotEmpty && args[0] is List) return (args[0] as List).length;
      return args.where((v) => _truthy(v)).length;

    case 'len':
      if (args.isEmpty) return 0;
      final v = args[0];
      if (v is String) return v.length;
      if (v is List) return v.length;
      if (v is Map) return v.length;
      return 0;

    case 'min':
      if (args.isEmpty) return 0;
      return args.map(_toNum).reduce((a, b) => a < b ? a : b);

    case 'max':
      if (args.isEmpty) return 0;
      return args.map(_toNum).reduce((a, b) => a > b ? a : b);

    case 'coalesce':
      for (var i = 0; i < args.length; i++) {
        if (args[i] != null && args[i] != '') return args[i];
      }
      return null;

    case 'round':
      if (args.isEmpty) return 0;
      final digits = args.length > 1 ? _toNum(args[1]).toInt() : 0;
      final factor = _pow10(digits);
      return (_toNum(args[0]) * factor).round() / factor;

    case 'abs':
      return args.isEmpty ? 0 : _toNum(args[0]).abs();

    case 'floor':
      return args.isEmpty ? 0 : _toNum(args[0]).floor();

    case 'ceil':
      return args.isEmpty ? 0 : _toNum(args[0]).ceil();

    case 'has':
      if (args.isEmpty) return false;
      final haystack = ctx[args[0]?.toString() ?? ''];
      if (haystack is List && args.length > 1) return haystack.contains(args[1]);
      return haystack != null;

    case 'validateAll':
      // 由引擎在求值时注入 ctx['_allValid']
      return ctx['_allValid'] == true;

    case 'stockOk':
      // 由引擎在求值时注入 ctx['_stockOk']
      return ctx['_stockOk'] != false;

    default:
      return null;
  }
}

num _pow10(int n) {
  var r = 1.0;
  for (var i = 0; i < n; i++) {
    r *= 10;
  }
  return r;
}
