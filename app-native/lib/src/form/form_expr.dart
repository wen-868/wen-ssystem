/// ZXForm 规则表达式求值（白名单、无副作用，Dart 2.17 兼容）
///
/// H5 模板规则 `when` 仅使用字面量 / 字段标识符 / 比较 / 逻辑运算与括号，
/// 例如：`itemCount === 0`、`adjustMode === 'ADJUST' && itemCount === 0`。
/// 解析失败返回 null（保守 false），绝不抛异常打断渲染。

class _Tok {
  final String type; // num | str | ident | op | eof
  final String text;
  final dynamic value;

  const _Tok(this.type, this.text, [this.value]);
}

class ZxRuleExpr {
  static bool evaluateBool(String expr, Map<String, dynamic> ctx) {
    final v = evaluate(expr, ctx);
    return _truthy(v);
  }

  static dynamic evaluate(String expr, Map<String, dynamic> ctx) {
    try {
      final tokens = _tokenize(expr);
      final parser = _Parser(tokens, ctx);
      final v = parser.parseExpression();
      return v;
    } catch (_) {
      return null;
    }
  }

  static bool _truthy(dynamic v) {
    if (v == null) return false;
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v.isNotEmpty;
    return true;
  }

  static List<_Tok> _tokenize(String src) {
    final out = <_Tok>[];
    var i = 0;
    while (i < src.length) {
      final c = src[i];
      if (c.trim().isEmpty) {
        i++;
        continue;
      }
      if (c == '"' || c == "'") {
        final quote = c;
        i++;
        final buf = StringBuffer();
        while (i < src.length && src[i] != quote) {
          if (src[i] == '\\' && i + 1 < src.length) {
            i++;
            final e = src[i];
            if (e == 'n') {
              buf.write('\n');
            } else if (e == 't') {
              buf.write('\t');
            } else {
              buf.write(e);
            }
          } else {
            buf.write(src[i]);
          }
          i++;
        }
        if (i < src.length) i++;
        out.add(_Tok('str', buf.toString(), buf.toString()));
        continue;
      }
      final isDigit = c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
      if (isDigit || (c == '.' && i + 1 < src.length && _isDigit(src[i + 1]))) {
        final start = i;
        var dots = 0;
        while (i < src.length) {
          final ch = src[i];
          if (_isDigit(ch)) {
            i++;
          } else if (ch == '.' && dots == 0) {
            dots++;
            i++;
          } else {
            break;
          }
        }
        final text = src.substring(start, i);
        out.add(_Tok('num', text, num.tryParse(text) ?? 0));
        continue;
      }
      final isIdentStart = _isIdentStart(c);
      if (isIdentStart) {
        final start = i;
        while (i < src.length && _isIdentPart(src[i])) {
          i++;
        }
        final text = src.substring(start, i);
        out.add(_Tok('ident', text));
        continue;
      }
      // 三字符运算符（优先于 == / !=）
      if (i + 2 < src.length) {
        final three = src.substring(i, i + 3);
        if (three == '===' || three == '!==') {
          out.add(_Tok('op', three));
          i += 3;
          continue;
        }
      }
      // 双字符运算符
      if (i + 1 < src.length) {
        final two = src.substring(i, i + 2);
        if (two == '==' || two == '!=' || two == '<=' || two == '>=' || two == '&&' || two == '||') {
          out.add(_Tok('op', two));
          i += 2;
          continue;
        }
      }
      if ('+-*/%<>!()'.contains(c)) {
        out.add(_Tok('op', c));
        i++;
        continue;
      }
      throw FormatException('非法字符: $c');
    }
    out.add(const _Tok('eof', ''));
    return out;
  }

  static bool _isDigit(String c) {
    final u = c.codeUnitAt(0);
    return u >= 48 && u <= 57;
  }

  static bool _isIdentStart(String c) {
    final u = c.codeUnitAt(0);
    return (u >= 65 && u <= 90) ||
        (u >= 97 && u <= 122) ||
        c == '_' ||
        c == r'$';
  }

  static bool _isIdentPart(String c) {
    return _isIdentStart(c) || _isDigit(c) || c == '.';
  }
}

class _Parser {
  final List<_Tok> tokens;
  final Map<String, dynamic> ctx;
  int pos = 0;

  _Parser(this.tokens, this.ctx);

  _Tok get _cur => tokens[pos];
  bool get _atEnd => _cur.type == 'eof';

  bool _matchOp(List<String> ops) {
    if (_cur.type == 'op' && ops.contains(_cur.text)) {
      pos++;
      return true;
    }
    return false;
  }

  dynamic parseExpression() => _parseOr();

  dynamic _parseOr() {
    var left = _parseAnd();
    while (_matchOp(const ['||'])) {
      final right = _parseAnd();
      left = ZxRuleExpr._truthy(left) || ZxRuleExpr._truthy(right);
    }
    return left;
  }

  dynamic _parseAnd() {
    var left = _parseEquality();
    while (_matchOp(const ['&&'])) {
      final right = _parseEquality();
      left = ZxRuleExpr._truthy(left) && ZxRuleExpr._truthy(right);
    }
    return left;
  }

  dynamic _parseEquality() {
    var left = _parseRelational();
    while (true) {
      if (_matchOp(const ['===', '!=='])) {
        final op = tokens[pos - 1].text;
        final right = _parseRelational();
        final eq = _strictEquals(left, right);
        left = op == '===' ? eq : !eq;
      } else if (_matchOp(const ['==', '!='])) {
        final op = tokens[pos - 1].text;
        final right = _parseRelational();
        final eq = _looseEquals(left, right);
        left = op == '==' ? eq : !eq;
      } else {
        break;
      }
    }
    return left;
  }

  dynamic _parseRelational() {
    var left = _parseAdditive();
    while (true) {
      if (_matchOp(const ['<', '<=', '>', '>='])) {
        final op = tokens[pos - 1].text;
        final right = _parseAdditive();
        final a = _toNum(left);
        final b = _toNum(right);
        if (a == null || b == null) return false;
        if (op == '<') {
          left = a < b;
        } else if (op == '<=') {
          left = a <= b;
        } else if (op == '>') {
          left = a > b;
        } else {
          left = a >= b;
        }
      } else {
        break;
      }
    }
    return left;
  }

  dynamic _parseAdditive() {
    var left = _parseMultiplicative();
    while (true) {
      if (_matchOp(const ['+', '-'])) {
        final op = tokens[pos - 1].text;
        final right = _parseMultiplicative();
        final a = _toNum(left);
        final b = _toNum(right);
        if (a == null || b == null) return null;
        left = op == '+' ? a + b : a - b;
      } else {
        break;
      }
    }
    return left;
  }

  dynamic _parseMultiplicative() {
    var left = _parseUnary();
    while (true) {
      if (_matchOp(const ['*', '/', '%'])) {
        final op = tokens[pos - 1].text;
        final right = _parseUnary();
        final a = _toNum(left);
        final b = _toNum(right);
        if (a == null || b == null) return null;
        if (op == '*') {
          left = a * b;
        } else if (op == '/') {
          left = b == 0 ? null : a / b;
        } else {
          left = b == 0 ? null : a % b;
        }
      } else {
        break;
      }
    }
    return left;
  }

  dynamic _parseUnary() {
    if (_matchOp(const ['!'])) {
      return !ZxRuleExpr._truthy(_parseUnary());
    }
    if (_matchOp(const ['-'])) {
      final v = _toNum(_parseUnary());
      return v == null ? null : -v;
    }
    if (_matchOp(const ['+'])) {
      return _toNum(_parseUnary());
    }
    return _parsePrimary();
  }

  dynamic _parsePrimary() {
    if (_atEnd) return null;
    final t = _cur;
    if (t.type == 'num' || t.type == 'str') {
      pos++;
      return t.value;
    }
    if (t.type == 'ident') {
      pos++;
      if (t.text == 'true') return true;
      if (t.text == 'false') return false;
      if (t.text == 'null') return null;
      final key = t.text.startsWith(r'$') ? t.text.substring(1) : t.text;
      return ctx[key];
    }
    if (t.type == 'op' && t.text == '(') {
      pos++;
      final v = parseExpression();
      if (_cur.type == 'op' && _cur.text == ')') pos++;
      return v;
    }
    throw FormatException('无法解析 token: ${t.text}');
  }

  static bool _strictEquals(dynamic a, dynamic b) {
    if (a == null || b == null) return a == null && b == null;
    if (a is num && b is num) return (a - b).abs() < 1e-9;
    if (a is bool || b is bool) return a == b;
    if (a is String && b is String) return a == b;
    return a == b;
  }

  static bool _looseEquals(dynamic a, dynamic b) {
    if (a == null || b == null) return a == null && b == null;
    if (a is num || b is num) {
      final na = _toNum(a);
      final nb = _toNum(b);
      if (na != null && nb != null) return (na - nb).abs() < 1e-9;
    }
    return a.toString() == b.toString();
  }

  static num? _toNum(dynamic v) {
    if (v == null) return null;
    if (v is num) return v;
    if (v is bool) return v ? 1 : 0;
    if (v is String) {
      if (v.trim().isEmpty) return 0;
      return num.tryParse(v.trim());
    }
    return null;
  }
}
