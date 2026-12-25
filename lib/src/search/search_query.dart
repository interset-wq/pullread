/// 查询语法解析：引号短语、AND / OR、字段过滤（title:/path:/tag:）与正则。
///
/// 语法保持宽松：空白分隔的相邻词默认 AND；`OR` 或 `|` 分隔多个分支；
/// `AND` / `&&` 可显式书写。字段值可以是普通词、引号短语或 `/正则/`。
/// 未知的 `foo:bar` 不会被当成字段，而是普通文本词。
enum SearchField { text, title, path, tag }

/// 查询里的一个词或字段条件。
class SearchTerm {
  SearchTerm._({
    required this.field,
    required this.value,
    required this.regex,
    required this.pattern,
  });

  factory SearchTerm.create({
    required SearchField field,
    required String value,
    bool regex = false,
  }) {
    final trimmed = value.trim();
    RegExp? pattern;
    if (regex) {
      pattern = RegExp(trimmed, caseSensitive: false, multiLine: true);
    }
    return SearchTerm._(
      field: field,
      value: regex ? trimmed : trimmed.toLowerCase(),
      regex: regex,
      pattern: pattern,
    );
  }

  final SearchField field;

  /// 普通词为小写值；正则为原始模式串。
  final String value;
  final bool regex;
  final RegExp? pattern;

  bool get isMetadata =>
      field == SearchField.title ||
      field == SearchField.path ||
      field == SearchField.tag;

  /// 是否按与正文无关的字段条件（标题/路径/标签）判断。
  bool get isContent => field == SearchField.text;

  /// 在普通文本里找全部非空命中区间（大小写不敏感）。
  List<({int start, int length})> occurrencesIn(String content) {
    if (content.isEmpty) return const [];
    if (regex) {
      final out = <({int start, int length})>[];
      for (final match in pattern!.allMatches(content)) {
        if (match.end > match.start) {
          out.add((start: match.start, length: match.end - match.start));
        }
      }
      return out;
    }
    final needle = value;
    if (needle.isEmpty) return const [];
    final haystack = content.toLowerCase();
    if (needle.length > haystack.length) return const [];
    final out = <({int start, int length})>[];
    var from = 0;
    while (from <= haystack.length - needle.length) {
      final at = haystack.indexOf(needle, from);
      if (at < 0) break;
      out.add((start: at, length: needle.length));
      from = at + needle.length;
    }
    return out;
  }

  /// 是否命中一个字段值；[exact] 用于标签这类要求完整相等的值。
  bool matchesValue(String value, {bool exact = false}) {
    if (regex) return pattern!.hasMatch(value);
    final haystack = value.trim().toLowerCase();
    if (exact) return haystack == this.value;
    return haystack.contains(this.value);
  }

  String get _key => '$field|$regex|$value';
}

/// 解析后的查询：外层是 OR，每个分支内部是 AND。
class SearchQuery {
  SearchQuery._(this.branches);

  final List<List<SearchTerm>> branches;

  bool get isEmpty => branches.isEmpty;

  Iterable<SearchTerm> get allTerms sync* {
    final seen = <Object>{};
    for (final branch in branches) {
      for (final term in branch) {
        if (seen.add(term._key)) yield term;
      }
    }
  }

  bool get hasContentTerms => allTerms.any((t) => t.isContent);
  bool get hasTagTerms => allTerms.any((t) => t.field == SearchField.tag);

  /// 打开结果时给阅读页文内查找用的第一个正文词；没有则返回 null。
  String? get findSuggestion {
    for (final term in allTerms) {
      if (term.isContent && term.value.isNotEmpty) return term.value;
    }
    return null;
  }

  static const _fieldPrefixes = <String, SearchField>{
    'title': SearchField.title,
    'path': SearchField.path,
    'tag': SearchField.tag,
  };

  /// 解析 [input]；空查询返回空查询。非法正则抛 [FormatException]。
  static SearchQuery parse(String input) {
    final branches = <List<SearchTerm>>[];
    var current = <SearchTerm>[];
    var i = 0;

    void startBranch() {
      if (current.isNotEmpty) {
        branches.add(current);
        current = <SearchTerm>[];
      }
    }

    while (i < input.length) {
      while (i < input.length && _isSpace(input.codeUnitAt(i))) {
        i++;
      }
      if (i >= input.length) break;

      var field = SearchField.text;
      final prefix = _matchFieldPrefix(input, i);
      if (prefix != null) {
        field = prefix.$1;
        i = prefix.$2;
      }

      if (i >= input.length) break;
      final ch = input[i];
      String? value;
      var regex = false;
      var quoted = false;

      if (ch == '"' || ch == "'") {
        quoted = true;
        final parsed = _readQuoted(input, i, ch);
        value = parsed.$1;
        i = parsed.$2;
      } else if (ch == '/') {
        final parsed = _readRegex(input, i);
        if (parsed != null) {
          regex = true;
          value = parsed.$1;
          i = parsed.$2;
        }
      }
      if (value == null) {
        final start = i;
        while (i < input.length && !_isSpace(input.codeUnitAt(i))) {
          i++;
        }
        value = input.substring(start, i);
      }

      if (field == SearchField.text && !quoted && !regex) {
        if (value == 'OR' || value == '|' || value == '||') {
          startBranch();
          continue;
        }
        if (value == 'AND' || value == '&&') {
          continue;
        }
      }
      if (field != SearchField.text && value.isEmpty) continue;
      if (value.isEmpty) continue;

      try {
        current.add(
          SearchTerm.create(field: field, value: value, regex: regex),
        );
      } on FormatException {
        throw FormatException('Invalid regular expression', value);
      }
    }
    startBranch();
    return SearchQuery._(branches);
  }

  static bool _isSpace(int codeUnit) {
    return codeUnit == 0x20 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0A ||
        codeUnit == 0x0D ||
        codeUnit == 0x3000;
  }

  /// 若 [at] 处是已知字段前缀，返回 (字段, 冒号后的下标)。
  static (SearchField, int)? _matchFieldPrefix(String input, int at) {
    var end = at;
    while (end < input.length) {
      final c = input.codeUnitAt(end);
      if (!((c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x5F)) {
        break;
      }
      end++;
    }
    if (end == at || end >= input.length || input[end] != ':') return null;
    final field = _fieldPrefixes[input.substring(at, end).toLowerCase()];
    return field == null ? null : (field, end + 1);
  }

  static (String, int) _readQuoted(String input, int at, String quote) {
    final buffer = StringBuffer();
    var i = at + 1;
    while (i < input.length) {
      final ch = input[i];
      if (ch == '\\' && i + 1 < input.length) {
        buffer.write(input[i + 1]);
        i += 2;
        continue;
      }
      if (ch == quote) {
        i++;
        break;
      }
      buffer.write(ch);
      i++;
    }
    return (buffer.toString(), i);
  }

  static (String, int)? _readRegex(String input, int at) {
    final buffer = StringBuffer();
    var i = at + 1;
    var inClass = false;
    while (i < input.length) {
      final ch = input[i];
      if (ch == '\\' && i + 1 < input.length) {
        buffer
          ..write(ch)
          ..write(input[i + 1]);
        i += 2;
        continue;
      }
      if (ch == '[') inClass = true;
      if (ch == ']' && inClass) inClass = false;
      if (ch == '/' && !inClass) {
        i++;
        // 可选的行内标志只接受 i（默认已忽略大小写）。
        if (i < input.length && input[i] == 'i') i++;
        if (buffer.isEmpty) return null;
        return (buffer.toString(), i);
      }
      buffer.write(ch);
      i++;
    }
    return null;
  }
}

/// 路径的最后一段（兼容 `/` 与 `\`）。
String searchPathTitle(String relativePath) {
  final normalized = relativePath.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}

/// 判断字段条件是否命中某个文件（标题/路径/标签）。
bool searchTermMatchesFile(
  SearchTerm term, {
  required String relativePath,
  List<String> tags = const [],
}) {
  switch (term.field) {
    case SearchField.title:
      return term.matchesValue(searchPathTitle(relativePath));
    case SearchField.path:
      return term.matchesValue(relativePath);
    case SearchField.tag:
      return tags.any((tag) => term.matchesValue(tag, exact: true));
    case SearchField.text:
      return term.matchesValue(relativePath);
  }
}

/// 只检查字段条件：至少有一个 OR 分支的标题/路径/标签条件全部满足。
/// 正文词在这里不检查（用于在读取正文前做便宜的预筛）。
bool searchQueryMetadataPossible(
  SearchQuery query,
  String relativePath, {
  List<String> tags = const [],
}) {
  for (final branch in query.branches) {
    var ok = true;
    for (final term in branch) {
      if (term.isContent) continue;
      if (!searchTermMatchesFile(
        term,
        relativePath: relativePath,
        tags: tags,
      )) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

/// 仅按路径/标题/标签字段判断一个分支是否可能命中；正文词不在这里检查。
bool searchQueryMatchesPath(
  SearchQuery query,
  String relativePath, {
  List<String> tags = const [],
}) {
  for (final branch in query.branches) {
    var ok = true;
    for (final term in branch) {
      final hit = term.isContent
          ? term.matchesValue(relativePath)
          : searchTermMatchesFile(term, relativePath: relativePath, tags: tags);
      if (!hit) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

/// 相对相关性打分：标题/标签命中优先，其次路径命中；命中越多越高。
int searchQueryPathScore(
  SearchQuery query,
  String relativePath, {
  List<String> tags = const [],
}) {
  final title = searchPathTitle(relativePath);
  var score = 0;
  for (final branch in query.branches) {
    var branchAll = true;
    for (final term in branch) {
      var termScore = 0;
      if (term.field == SearchField.title ||
          (term.isContent && term.matchesValue(title))) {
        if (term.matchesValue(title)) termScore = 8;
      }
      if (termScore == 0 && term.field == SearchField.path) {
        if (term.matchesValue(relativePath)) termScore = 5;
      }
      if (termScore == 0 && term.field == SearchField.tag) {
        if (tags.any((tag) => term.matchesValue(tag, exact: true))) {
          termScore = 6;
        }
      }
      if (termScore == 0 && term.isContent && term.matchesValue(relativePath)) {
        termScore = 2;
      }
      if (termScore == 0) branchAll = false;
      score += termScore;
    }
    if (branchAll) score += 10;
  }
  return score;
}
