/// docsify 仓库的 `$docsify` 内联配置。
///
/// 早期实现用正则只抓 `loadSidebar`/`homepage`，遇到单双引号混用、注释、
/// 自定义 `alias`/`basePath` 或写在函数里的配置就失效。这里用一个不执行
/// 代码的安全 JS 字面量解析器（仅支持对象/数组/字符串/数字/布尔/null/
/// 注释/尾逗号）读取完整配置，不 `eval`、不依赖 WebView。
class DocsifyConfig {
  const DocsifyConfig({
    required this.sidebarFile,
    this.loadSidebar = false,
    this.navbarFile,
    this.loadNavbar = false,
    this.coverpage = false,
    this.coverpageFile,
    this.homepage,
    this.basePath = '',
    this.ext = 'md',
    this.relativePath = false,
    this.subMaxLevel = 0,
    this.maxLevel = 0,
    this.alias = const {},
    this.aliasAll,
    this.notFoundPage,
    this.auto2top = true,
    this.name,
  });

  /// loadSidebar 指向的侧边栏文件名；未开启或为 true 时默认 `_sidebar.md`。
  final String sidebarFile;

  /// 是否显式开启 `loadSidebar`。
  final bool loadSidebar;

  /// loadNavbar 指向的导航栏文件名（true 时为 `_navbar.md`）。
  final String? navbarFile;
  final bool loadNavbar;

  /// 是否开启 coverpage（true 时 `_coverpage.md`）。
  final bool coverpage;
  final String? coverpageFile;

  /// homepage 指定的首页路由（相对内容根，扩展名省略/可带）；未配置为 null。
  final String? homepage;

  /// basePath：文档内容根（相对站点根，或仓库内 `/docs/` 写法）。
  final String basePath;

  /// 文档扩展名，默认 `md`。
  final String ext;

  /// relativePath：链接相对于当前文档目录（docsify 默认 true 行为）。
  final bool relativePath;

  final int subMaxLevel;
  final int maxLevel;

  /// 路由别名：`route -> target`。支持通配 `*`（按最长/先匹配优先）。
  final Map<String, String> alias;

  /// `alias` 写成字符串时的全局别名（少见，保留原始值）。
  final String? aliasAll;

  final String? notFoundPage;
  final bool auto2top;

  /// 站点名（`name` 配置），可作书名。
  final String? name;

  /// 从 index.html 文本解析；没有 `$docsify` 配置返回 null。
  static DocsifyConfig? parse(String indexHtml) {
    final marker = indexHtml.indexOf(r'$docsify');
    if (marker < 0) return null;
    final raw = _extractConfig(indexHtml);
    if (raw == null) {
      // 有 $docsify 标记但对象解析失败：仍识别为 docsify 站点，用默认值。
      return const DocsifyConfig(sidebarFile: '_sidebar.md');
    }
    return fromMap(raw);
  }

  static DocsifyConfig fromMap(Map<String, Object?> raw) {
    final loadSidebar = _truthyLoad(raw['loadSidebar']);
    final rawSidebar = loadSidebar is String ? loadSidebar : null;
    final loadNavbar = _truthyLoad(raw['loadNavbar']);
    final rawNavbar = loadNavbar is String ? loadNavbar : null;
    final cover = _truthyLoad(raw['coverpage']);
    final rawCover = cover is String ? cover : null;
    final extRaw = raw['ext'];
    var ext = extRaw is String && extRaw.trim().isNotEmpty
        ? extRaw.trim().replaceFirst(RegExp(r'^\.+'), '')
        : 'md';
    if (ext.isEmpty) ext = 'md';
    final baseRaw = raw['basePath'];
    var basePath = baseRaw is String ? baseRaw.trim() : '';
    if (basePath == '.') basePath = '';
    final aliasRaw = raw['alias'];
    final alias = <String, String>{};
    String? aliasAll;
    if (aliasRaw is Map) {
      for (final entry in aliasRaw.entries) {
        final key = '${entry.key}'.trim();
        final value = entry.value;
        if (key.isEmpty || value is! String || value.trim().isEmpty) continue;
        alias[key] = value.trim();
      }
    } else if (aliasRaw is String && aliasRaw.trim().isNotEmpty) {
      aliasAll = aliasRaw.trim();
    }
    return DocsifyConfig(
      sidebarFile: rawSidebar == null || rawSidebar.trim().isEmpty
          ? '_sidebar.md'
          : rawSidebar.trim(),
      loadSidebar: loadSidebar != null && loadSidebar != false,
      navbarFile: rawNavbar == null || rawNavbar.trim().isEmpty
          ? (loadNavbar == true ? '_navbar.md' : null)
          : rawNavbar.trim(),
      loadNavbar: loadNavbar != null && loadNavbar != false,
      coverpage: cover != null && cover != false,
      coverpageFile: rawCover == null || rawCover.trim().isEmpty
          ? (cover == true ? '_coverpage.md' : null)
          : rawCover.trim(),
      homepage:
          raw['homepage'] is String &&
              (raw['homepage'] as String).trim().isNotEmpty
          ? (raw['homepage'] as String).trim()
          : null,
      basePath: basePath,
      ext: ext,
      relativePath: raw['relativePath'] == true,
      subMaxLevel: _intOf(raw['subMaxLevel']),
      maxLevel: _intOf(raw['maxLevel']),
      alias: Map.unmodifiable(alias),
      aliasAll: aliasAll,
      notFoundPage:
          raw['notFoundPage'] is String &&
              (raw['notFoundPage'] as String).trim().isNotEmpty
          ? (raw['notFoundPage'] as String).trim()
          : null,
      auto2top: raw['auto2top'] != false,
      name: raw['name'] is String && (raw['name'] as String).trim().isNotEmpty
          ? (raw['name'] as String).trim()
          : null,
    );
  }

  static Object? _truthyLoad(Object? raw) {
    if (raw == true) return true;
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    return null;
  }

  static int _intOf(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? 0;
    return 0;
  }

  /// 解析配置对象：在 index.html 中寻找 `$docsify = {...}`（允许
  /// `window.$docsify`、`var $docsify`、多段 script，取最后一个可解析的对象）。
  static Map<String, Object?>? _extractConfig(String html) {
    var searchFrom = 0;
    Map<String, Object?>? found;
    while (true) {
      final marker = html.indexOf(r'$docsify', searchFrom);
      if (marker < 0) break;
      searchFrom = marker + 8;
      var i = _skipSpaceAndComments(html, searchFrom);
      if (i < html.length && (html[i] == '=' || html[i] == ':')) {
        i++;
        i = _skipSpaceAndComments(html, i);
      }
      final parsed = _parseConfigExpression(html, i);
      if (parsed != null) found = parsed;
    }
    return found;
  }

  /// 解析赋值右侧的配置表达式：对象字面量、`function () { return {...} }`
  /// 或箭头函数 `() => ({...})` / `() => { return {...} }`。
  static Map<String, Object?>? _parseConfigExpression(String html, int start) {
    var i = _skipSpaceAndComments(html, start);
    if (i >= html.length) return null;
    if (html[i] == '{') {
      return _JsLiteralParser(html, i).parseObject();
    }
    final functionMatch = RegExp(r'function\b').matchAsPrefix(html, i);
    if (functionMatch != null) {
      i = _skipSpaceAndComments(html, functionMatch.end);
      // 可选函数名
      final nameMatch = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*')
          .matchAsPrefix(html, i);
      if (nameMatch != null) {
        i = _skipSpaceAndComments(html, nameMatch.end);
      }
      if (i < html.length && html[i] == '(') {
        final close = _matchGroup(html, i, '(', ')');
        if (close < 0) return null;
        i = _skipSpaceAndComments(html, close + 1);
      }
      if (i >= html.length || html[i] != '{') return null;
      final end = _matchGroup(html, i, '{', '}');
      if (end < 0) return null;
      return _parseReturnedObject(html, i + 1, end);
    }
    // 箭头函数：`(...) => ...` 或 `x => ...`；position 指向参数列表/参数。
    var j = i;
    if (html[j] == '(') {
      final close = _matchGroup(html, j, '(', ')');
      if (close < 0) return null;
      j = _skipSpaceAndComments(html, close + 1);
    } else {
      final ident = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*').matchAsPrefix(html, j);
      if (ident == null) return null;
      j = _skipSpaceAndComments(html, ident.end);
    }
    if (j + 1 >= html.length || html[j] != '=' || html[j + 1] != '>') {
      return null;
    }
    j = _skipSpaceAndComments(html, j + 2);
    if (j >= html.length) return null;
    if (html[j] == '(') {
      j = _skipSpaceAndComments(html, j + 1);
      if (j >= html.length || html[j] != '{') return null;
      return _JsLiteralParser(html, j).parseObject();
    }
    if (html[j] == '{') {
      final end = _matchGroup(html, j, '{', '}');
      if (end < 0) return null;
      return _parseReturnedObject(html, j + 1, end);
    }
    return null;
  }

  static Map<String, Object?>? _parseReturnedObject(
    String html,
    int start,
    int end,
  ) {
    final returnMatch = RegExp(r'\breturn\b')
        .firstMatch(html.substring(start, end));
    if (returnMatch == null) return null;
    var i = _skipSpaceAndComments(html, start + returnMatch.end);
    if (i < html.length && html[i] == '(') {
      i = _skipSpaceAndComments(html, i + 1);
    }
    if (i >= html.length || html[i] != '{') return null;
    return _JsLiteralParser(html, i).parseObject();
  }

  static int _skipSpaceAndComments(String s, int i) {
    while (i < s.length) {
      final c = s[i];
      if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
        i++;
        continue;
      }
      if (c == '/' && i + 1 < s.length && s[i + 1] == '/') {
        final nl = s.indexOf('\n', i + 2);
        i = nl < 0 ? s.length : nl + 1;
        continue;
      }
      if (c == '/' && i + 1 < s.length && s[i + 1] == '*') {
        final end = s.indexOf('*/', i + 2);
        i = end < 0 ? s.length : end + 2;
        continue;
      }
      break;
    }
    return i;
  }

  static int _matchGroup(String s, int start, String open, String close) {
    var depth = 0;
    String? quote;
    var i = start;
    while (i < s.length) {
      final c = s[i];
      if (quote != null) {
        if (c == '\\') {
          i += 2;
          continue;
        }
        if (c == quote) quote = null;
        i++;
        continue;
      }
      if (c == '"' || c == "'" || c == '`') {
        quote = c;
        i++;
        continue;
      }
      if (c == '/' && i + 1 < s.length && s[i + 1] == '/') {
        final nl = s.indexOf('\n', i + 2);
        i = nl < 0 ? s.length : nl + 1;
        continue;
      }
      if (c == '/' && i + 1 < s.length && s[i + 1] == '*') {
        final end = s.indexOf('*/', i + 2);
        i = end < 0 ? s.length : end + 2;
        continue;
      }
      if (c == open) depth++;
      if (c == close) {
        depth--;
        if (depth == 0) return i;
      }
      i++;
    }
    return -1;
  }

  /// 把 docsify 路由应用 alias 映射。
  ///
  /// [route] 不带前导 `/`。精确匹配优先；其次按顺序尝试含 `*` 的通配模式；
  /// `$1` 会替换为通配捕获到的部分。未命中返回原路由。
  String resolveAlias(String route) {
    if (alias.isEmpty && aliasAll == null) return route;
    final normalized = _trimRoute(route);
    if (aliasAll != null && route.isNotEmpty) return _trimRoute(aliasAll!);
    final exact = <String>[];
    if (normalized.isEmpty) exact.add('/');
    exact
      ..add(normalized)
      ..add('/$normalized');
    for (final key in exact) {
      if (alias.containsKey(key)) return _trimRoute(alias[key]!);
    }
    for (final entry in alias.entries) {
      final pattern = entry.key;
      if (!pattern.contains('*')) continue;
      final regex = RegExp(
        '^${RegExp.escape(pattern).replaceAll(r'\*', '(.*)')}\$',
      );
      final match =
          regex.firstMatch('/$normalized') ?? regex.firstMatch(normalized);
      if (match == null) continue;
      var value = entry.value;
      for (var i = 1; i <= match.groupCount; i++) {
        value = value.replaceAll('\$$i', match.group(i) ?? '');
      }
      return _trimRoute(value);
    }
    return normalized;
  }

  static String _trimRoute(String route) {
    var out = route.replaceAll('\\', '/').trim();
    while (out.startsWith('/')) {
      out = out.substring(1);
    }
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }
}

/// 安全 JS 字面量子集解析器：只解析配置需要的值，不执行任何表达式。
class _JsLiteralParser {
  _JsLiteralParser(this.src, this.pos);

  final String src;
  int pos;

  void _ws() {
    pos = DocsifyConfig._skipSpaceAndComments(src, pos);
  }

  Map<String, Object?>? parseObject() {
    _ws();
    final map = _object();
    return map;
  }

  Map<String, Object?>? _object() {
    if (pos >= src.length || src[pos] != '{') return null;
    pos++;
    final out = <String, Object?>{};
    while (pos < src.length) {
      _ws();
      if (pos >= src.length) return out;
      if (src[pos] == '}') {
        pos++;
        return out;
      }
      if (src[pos] == ',') {
        pos++;
        continue;
      }
      final key = _propertyKey();
      if (key == null) {
        // 跳过无法识别的成员，避免整份配置失败
        if (!_recoverPastCommaOrBrace()) return out;
        continue;
      }
      _ws();
      if (pos < src.length && (src[pos] == ':' || src[pos] == '=')) {
        pos++;
      } else {
        // ES6 简写属性 `{ alias }`：值由无法安全求值的变量决定，跳过。
        if (!_recoverPastCommaOrBrace()) return out;
        continue;
      }
      _ws();
      final value = _value();
      if (value != _unsupported) out[key] = value;
      _ws();
      if (pos < src.length && src[pos] == ',') {
        pos++;
        continue;
      }
      if (pos < src.length && src[pos] == '}') {
        pos++;
        return out;
      }
      if (!_recoverPastCommaOrBrace()) return out;
    }
    return out;
  }

  static const _unsupported = Object();

  bool _recoverPastCommaOrBrace() {
    while (pos < src.length) {
      final c = src[pos];
      if (c == ',') {
        pos++;
        return true;
      }
      if (c == '}') {
        pos++;
        return false;
      }
      if (c == '"' || c == "'" || c == '`') {
        _string();
        continue;
      }
      if (c == '{') {
        final end = DocsifyConfig._matchGroup(src, pos, '{', '}');
        pos = end < 0 ? src.length : end + 1;
        continue;
      }
      if (c == '(') {
        final end = DocsifyConfig._matchGroup(src, pos, '(', ')');
        pos = end < 0 ? src.length : end + 1;
        continue;
      }
      if (c == '[') {
        final end = DocsifyConfig._matchGroup(src, pos, '[', ']');
        pos = end < 0 ? src.length : end + 1;
        continue;
      }
      pos++;
    }
    return false;
  }

  String? _propertyKey() {
    _ws();
    if (pos >= src.length) return null;
    final c = src[pos];
    if (c == '"' || c == "'" || c == '`') {
      return _string();
    }
    if (c == '[') {
      final end = DocsifyConfig._matchGroup(src, pos, '[', ']');
      pos = end < 0 ? src.length : end + 1;
      return null;
    }
    final start = pos;
    while (pos < src.length) {
      final ch = src[pos];
      if (RegExp(r'[A-Za-z0-9_$\-]').hasMatch(ch)) {
        pos++;
      } else {
        break;
      }
    }
    if (pos == start) return null;
    return src.substring(start, pos);
  }

  Object? _value() {
    _ws();
    if (pos >= src.length) return _unsupported;
    final c = src[pos];
    if (c == '{') {
      final obj = _object();
      return obj ?? _unsupported;
    }
    if (c == '[') return _array();
    if (c == '"' || c == "'" || c == '`') return _string();
    if (c == '-' || c == '+' || RegExp(r'[0-9]').hasMatch(c)) return _number();
    if (c == '!' || c == '(') {
      // 函数/箭头/表达式：跳过，不尝试求值。
      _skipExpression();
      return _unsupported;
    }
    if (RegExp(r'[A-Za-z_$]').hasMatch(c)) {
      final start = pos;
      while (pos < src.length && RegExp(r'[A-Za-z0-9_$]').hasMatch(src[pos])) {
        pos++;
      }
      final word = src.substring(start, pos);
      switch (word) {
        case 'true':
          return true;
        case 'false':
          return false;
        case 'null':
          return null;
        case 'undefined':
          return null;
        case 'function':
          _skipExpression();
          return _unsupported;
        case 'new':
          _skipExpression();
          return _unsupported;
        default:
          // 引用了变量，无法静态求值；跳过其后的运算符也能继续解析其他键。
          _skipExpression();
          return _unsupported;
      }
    }
    _skipExpression();
    return _unsupported;
  }

  List<Object?> _array() {
    pos++;
    final out = <Object?>[];
    while (pos < src.length) {
      _ws();
      if (pos >= src.length) return out;
      if (src[pos] == ']') {
        pos++;
        return out;
      }
      if (src[pos] == ',') {
        pos++;
        continue;
      }
      final value = _value();
      if (value != _unsupported) out.add(value);
      _ws();
      if (pos < src.length && src[pos] == ',') {
        pos++;
        continue;
      }
      if (pos < src.length && src[pos] == ']') {
        pos++;
        return out;
      }
      if (pos < src.length && src[pos] == '}') {
        // 数组未闭合但对象结束：交由上层处理
        return out;
      }
      if (!_recoverPastCommaOrBrace()) return out;
    }
    return out;
  }

  String? _string() {
    final quote = src[pos];
    pos++;
    final buffer = StringBuffer();
    while (pos < src.length) {
      final c = src[pos];
      if (c == quote) {
        pos++;
        return buffer.toString();
      }
      if (quote == '`' &&
          c == r'$' &&
          pos + 1 < src.length &&
          src[pos + 1] == '{') {
        // 模板插值无法安全求值：跳过表达式，保留字面量片段。
        pos += 2;
        var depth = 1;
        while (pos < src.length && depth > 0) {
          final ch = src[pos];
          if (ch == '{') depth++;
          if (ch == '}') depth--;
          if (depth > 0) buffer.write(ch);
          pos++;
        }
        continue;
      }
      if (c == '\\') {
        pos++;
        if (pos >= src.length) break;
        final esc = src[pos];
        switch (esc) {
          case 'n':
            buffer.write('\n');
          case 'r':
            buffer.write('\r');
          case 't':
            buffer.write('\t');
          case 'b':
            buffer.write('\b');
          case 'f':
            buffer.write('\f');
          case 'v':
            buffer.write('\v');
          case '0':
            buffer.write('\u0000');
          case 'x':
            final hex = _takeHex(2);
            buffer.writeCharCode(hex ?? 0);
          case 'u':
            if (pos + 1 < src.length && src[pos + 1] == '{') {
              final end = src.indexOf('}', pos + 2);
              if (end > 0) {
                final code = int.tryParse(
                  src.substring(pos + 2, end),
                  radix: 16,
                );
                pos = end;
                if (code != null) buffer.writeCharCode(code);
                break;
              }
            }
            final hex = _takeHex(4);
            if (hex != null) buffer.writeCharCode(hex);
          case '\n':
            break;
          default:
            buffer.write(esc);
        }
        pos++;
        continue;
      }
      buffer.write(c);
      pos++;
    }
    return buffer.toString();
  }

  int? _takeHex(int length) {
    if (pos + 1 + length > src.length) return null;
    final raw = src.substring(pos + 1, pos + 1 + length);
    final value = int.tryParse(raw, radix: 16);
    if (value == null) return null;
    pos += length;
    return value;
  }

  Object _number() {
    final start = pos;
    if (src[pos] == '-' || src[pos] == '+') pos++;
    while (pos < src.length &&
        RegExp(r'[0-9.eExXa-fA-F_]').hasMatch(src[pos])) {
      // 只接受正常数字字符；遇到标识符边界停止
      if (RegExp(r'[g-zG-Z]').hasMatch(src[pos]) &&
          src[pos] != 'e' &&
          src[pos] != 'E' &&
          src[pos] != 'x' &&
          src[pos] != 'X') {
        break;
      }
      pos++;
    }
    final raw = src.substring(start, pos).replaceAll('_', '');
    if (raw.isEmpty) return _unsupported;
    return num.tryParse(raw) ?? _unsupported;
  }

  void _skipExpression() {
    var depth = 0;
    while (pos < src.length) {
      final c = src[pos];
      if (c == '"' || c == "'" || c == '`') {
        _string();
        continue;
      }
      if (c == '{' || c == '[' || c == '(') {
        depth++;
        pos++;
        continue;
      }
      if (c == '}' || c == ']' || c == ')') {
        if (depth == 0) return;
        depth--;
        pos++;
        continue;
      }
      if (depth == 0 && (c == ',' || c == ':')) return;
      pos++;
      if (depth == 0) {
        // 遇到操作符后可能还有表达式（如 `a + b`）；保留在表达式内直到逗号/括号
      }
    }
  }
}
