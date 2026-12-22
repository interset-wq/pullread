import 'dart:convert';
import 'dart:io';

/// 正文字体族预设：映射到 WebView CSS 中可用的系统字体栈。
class ReaderFontFamily {
  const ReaderFontFamily._();

  static const system = 'system';
  static const serif = 'serif';
  static const sans = 'sans';
  static const keys = [system, serif, sans];

  static String normalize(Object? raw) =>
      raw is String && keys.contains(raw) ? raw : system;

  static String labelKey(String key) => switch (key) {
    serif => 'reader.fontSerif',
    sans => 'reader.fontSans',
    _ => 'reader.fontSystem',
  };
}

/// 正文对齐方式。
class ReaderTextAlign {
  const ReaderTextAlign._();

  static const left = 'left';
  static const justify = 'justify';
  static const keys = [left, justify];

  static String normalize(Object? raw) =>
      raw is String && keys.contains(raw) ? raw : left;

  static String labelKey(String key) =>
      key == justify ? 'reader.alignJustify' : 'reader.alignLeft';
}

/// 有效排版参数（全局默认与局部覆盖合并后的结果）。
class ReaderTypography {
  const ReaderTypography({
    required this.fontFamily,
    required this.align,
    required this.paragraphSpacing,
    required this.paragraphIndent,
  });

  final String fontFamily;
  final String align;

  /// 段间距（em），范围 0.4–1.8，默认 0.9。
  final double paragraphSpacing;

  /// 首行缩进（em），范围 0–2.5，默认 0。
  final double paragraphIndent;

  static const defaults = ReaderTypography(
    fontFamily: ReaderFontFamily.system,
    align: ReaderTextAlign.left,
    paragraphSpacing: 0.9,
    paragraphIndent: 0,
  );

  ReaderTypography copyWith({
    String? fontFamily,
    String? align,
    double? paragraphSpacing,
    double? paragraphIndent,
  }) => ReaderTypography(
    fontFamily: ReaderFontFamily.normalize(fontFamily ?? this.fontFamily),
    align: ReaderTextAlign.normalize(align ?? this.align),
    paragraphSpacing: (paragraphSpacing ?? this.paragraphSpacing).clamp(
      0.4,
      1.8,
    ),
    paragraphIndent: (paragraphIndent ?? this.paragraphIndent).clamp(0.0, 2.5),
  );

  Map<String, Object?> toJson() => {
    'fontFamily': fontFamily,
    'align': align,
    'paragraphSpacing': paragraphSpacing,
    'paragraphIndent': paragraphIndent,
  };
}

/// 局部覆盖（仓库 / 单本书）：只保存用户显式改动过的字段，
/// 未保存字段继续跟随全局默认值。
class ReaderTypographyOverride {
  const ReaderTypographyOverride({
    this.fontFamily,
    this.align,
    this.paragraphSpacing,
    this.paragraphIndent,
  });

  final String? fontFamily;
  final String? align;
  final double? paragraphSpacing;
  final double? paragraphIndent;

  bool get isEmpty =>
      fontFamily == null &&
      align == null &&
      paragraphSpacing == null &&
      paragraphIndent == null;

  ReaderTypography apply(ReaderTypography base) => ReaderTypography(
    fontFamily: ReaderFontFamily.normalize(fontFamily ?? base.fontFamily),
    align: ReaderTextAlign.normalize(align ?? base.align),
    paragraphSpacing: (paragraphSpacing ?? base.paragraphSpacing).clamp(
      0.4,
      1.8,
    ),
    paragraphIndent: (paragraphIndent ?? base.paragraphIndent).clamp(0.0, 2.5),
  );

  Map<String, Object?> toJson() => {
    if (fontFamily != null) 'fontFamily': fontFamily,
    if (align != null) 'align': align,
    if (paragraphSpacing != null) 'paragraphSpacing': paragraphSpacing,
    if (paragraphIndent != null) 'paragraphIndent': paragraphIndent,
  };

  static ReaderTypographyOverride? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final font = raw['fontFamily'];
    final alignment = raw['align'];
    final spacing = raw['paragraphSpacing'];
    final indent = raw['paragraphIndent'];
    final result = ReaderTypographyOverride(
      fontFamily: font is String && ReaderFontFamily.keys.contains(font)
          ? font
          : null,
      align: alignment is String && ReaderTextAlign.keys.contains(alignment)
          ? alignment
          : null,
      paragraphSpacing: spacing is num
          ? spacing.toDouble().clamp(0.4, 1.8)
          : null,
      paragraphIndent: indent is num ? indent.toDouble().clamp(0.0, 2.5) : null,
    );
    return result.isEmpty ? null : result;
  }
}

/// 仓库级与单本书的排版覆盖存储：
/// `<仓库父目录>/.meta/typography/<仓库名>.json`。
///
/// 文件结构：
/// `{"repo": {...}, "books": {"<书根路径>": {...}}}`。
/// 读写失败静默降级为全局默认，不影响阅读。
class ReaderTypographyStore {
  static const _schemaVersion = 1;
  static const _booksKey = 'books';
  static const _repoKey = 'repo';

  static File _file(String repoRoot) {
    final normalized = repoRoot.replaceAll('\\', '/');
    final segments = normalized.split('/').where((s) => s.isNotEmpty).toList();
    final name = segments.isEmpty ? 'repo' : segments.last;
    final parent = Directory(repoRoot).parent.path;
    return File(
      '$parent${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}typography'
      '${Platform.pathSeparator}$name.json',
    );
  }

  static Map<String, dynamic> _readRaw(String repoRoot) {
    final file = _file(repoRoot);
    if (!file.existsSync()) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on Object {
      return <String, dynamic>{};
    }
  }

  static void _writeRaw(String repoRoot, Map<String, dynamic> raw) {
    try {
      final file = _file(repoRoot);
      file.parent.createSync(recursive: true);
      raw['v'] = _schemaVersion;
      file.writeAsStringSync(jsonEncode(raw));
    } on Object {
      // 排版覆盖只是偏好，写失败不阻塞阅读。
    }
  }

  static ReaderTypographyOverride readRepo(String repoRoot) =>
      ReaderTypographyOverride.fromJson(_readRaw(repoRoot)[_repoKey]) ??
      const ReaderTypographyOverride();

  static void writeRepo(String repoRoot, ReaderTypographyOverride value) {
    final raw = _readRaw(repoRoot);
    if (value.isEmpty) {
      raw.remove(_repoKey);
    } else {
      raw[_repoKey] = value.toJson();
    }
    _writeRaw(repoRoot, raw);
  }

  static ReaderTypographyOverride readBook(String repoRoot, String bookKey) {
    final books = _readRaw(repoRoot)[_booksKey];
    if (books is! Map) return const ReaderTypographyOverride();
    return ReaderTypographyOverride.fromJson(books[bookKey]) ??
        const ReaderTypographyOverride();
  }

  static void writeBook(
    String repoRoot,
    String bookKey,
    ReaderTypographyOverride value,
  ) {
    final raw = _readRaw(repoRoot);
    final books = raw[_booksKey] is Map
        ? Map<String, dynamic>.from(raw[_booksKey] as Map)
        : <String, dynamic>{};
    if (value.isEmpty) {
      books.remove(bookKey);
    } else {
      books[bookKey] = value.toJson();
    }
    if (books.isEmpty) {
      raw.remove(_booksKey);
    } else {
      raw[_booksKey] = books;
    }
    _writeRaw(repoRoot, raw);
  }

  /// 解析局部覆盖相对全局默认的生效值（先仓库、再单本书）。
  static ReaderTypography resolve({
    required ReaderTypography global,
    required String repoRoot,
    String? bookKey,
  }) {
    var result = readRepo(repoRoot).apply(global);
    if (bookKey != null) {
      result = readBook(repoRoot, bookKey).apply(result);
    }
    return result;
  }
}
