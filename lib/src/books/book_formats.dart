import 'dart:convert';
import 'dart:io';

import 'book.dart';

/// Directory names that never belong to a book's content tree.
const _ignoredBookSegments = <String>{
  '.git',
  '.meta',
  '.dart_tool',
  '.gradle',
  '.idea',
  '.next',
  '.nuxt',
  '.cache',
  '.docusaurus',
  '.vitepress',
  '.vuepress',
  'node_modules',
  'vendor',
  'third_party',
  'third-party',
  'build',
  'dist',
  'out',
  'target',
  'pods',
  'coverage',
  'site-packages',
  '__pycache__',
};

/// Whether [path] lives in an ignored dependency, build, or cache directory.
bool isIgnoredBookPath(String path) {
  for (final part in path.replaceAll('\\', '/').split('/')) {
    if (part.isEmpty) continue;
    if (_ignoredBookSegments.contains(part.toLowerCase())) return true;
  }
  return false;
}

/// One navigation entry parsed from a static-site config (MkDocs `nav`).
class BookNavEntry {
  const BookNavEntry({required this.title, required this.path, this.depth = 0});

  final String title;
  final String path;
  final int depth;
}

/// Format-specific configuration hints for one candidate book root.
class BookConfigInfo {
  const BookConfigInfo({
    required this.format,
    required this.contentRoot,
    this.title = '',
    this.author = '',
    this.description = '',
    this.coverRaw = '',
    this.nav = const [],
  });

  final BookFormat format;

  /// Repository-relative directory containing the book's Markdown pages.
  final String contentRoot;
  final String title;
  final String author;
  final String description;

  /// Cover path as written in config, resolved later against [contentRoot].
  final String coverRaw;
  final List<BookNavEntry> nav;
}

/// Detects non-docsify book/documentation formats and reads their metadata.
class BookFormats {
  /// Reads the highest-priority config marker at [rootPath].
  ///
  /// Docsify is handled separately by `BookOutlineReader.readDocsify`; when
  /// [hasDocsify] is true this method returns null so docsify keeps priority.
  static BookConfigInfo? read(
    String repoRoot,
    String rootPath, {
    bool hasDocsify = false,
  }) {
    if (hasDocsify) return null;
    final root = _normalize(rootPath);
    return _readMdBook(repoRoot, root) ??
        _readMkDocs(repoRoot, root) ??
        _readDocusaurus(repoRoot, root) ??
        _readVuePress(repoRoot, root);
  }

  /// Returns candidate book roots implied by format config and manifest files.
  static Set<String> markerRoots(Iterable<String> relativePaths) {
    final roots = <String>{};
    final paths = <String>[];
    final bookTomlDirs = <String>{};
    for (final raw in relativePaths) {
      final path = raw.replaceAll('\\', '/');
      if (path.isEmpty) continue;
      paths.add(path);
      final lower = path.toLowerCase();
      final name = lower.split('/').last;
      final slash = path.lastIndexOf('/');
      final dir = slash <= 0 ? '' : path.substring(0, slash);
      if (name == 'book.toml' && !isIgnoredBookPath(path)) {
        bookTomlDirs.add(dir);
      }
    }
    for (final path in paths) {
      final lower = path.toLowerCase();
      final name = lower.split('/').last;
      final slash = path.lastIndexOf('/');
      final dir = slash <= 0 ? '' : path.substring(0, slash);

      // Site configs live inside hidden directories, which are otherwise
      // ignored as content; allow their parent directory as a candidate root.
      final hiddenMarker = _hiddenConfigRoot(lower);
      if (hiddenMarker != null) {
        roots.add(hiddenMarker);
        continue;
      }
      if (isIgnoredBookPath(path)) continue;
      if (name == 'summary.md') {
        // mdBook keeps SUMMARY.md inside its src directory; the book root is
        // the directory holding book.toml, not src/.
        final insideMdBookSrc = bookTomlDirs.any(
          (bookDir) =>
              bookDir != dir &&
              (bookDir.isEmpty ? dir.isNotEmpty : dir.startsWith('$bookDir/')),
        );
        if (insideMdBookSrc) continue;
        roots.add(dir);
        continue;
      }
      if (name == '.pullread-book.json' ||
          name == '_sidebar.md' ||
          name == 'book.toml' ||
          name == 'mkdocs.yml' ||
          name == 'mkdocs.yaml' ||
          name.startsWith('docusaurus.config.') ||
          name.startsWith('sidebars.')) {
        roots.add(dir);
      }
    }
    return roots;
  }

  /// Whether [rootPath] contains a VitePress/VuePress config directory.
  static bool hasVuePressConfig(String repoRoot, String rootPath) {
    final root = _normalize(rootPath);
    for (final dirName in const ['.vitepress', '.vuepress']) {
      for (final ext in const ['js', 'ts', 'mjs', 'cjs']) {
        if (_fileExists(repoRoot, _join(root, '$dirName/config.$ext'))) {
          return true;
        }
      }
    }
    return false;
  }

  static String? _hiddenConfigRoot(String lowerPath) {
    for (final dirName in const ['.vitepress', '.vuepress']) {
      final marker = '/$dirName/';
      final idx = lowerPath.indexOf(marker);
      String prefix;
      String rest;
      if (idx >= 0) {
        prefix = lowerPath.substring(0, idx);
        rest = lowerPath.substring(idx + marker.length);
      } else if (lowerPath.startsWith('$dirName/')) {
        prefix = '';
        rest = lowerPath.substring(dirName.length + 1);
      } else {
        continue;
      }
      if (rest.startsWith('config.')) return prefix;
    }
    return null;
  }

  static BookConfigInfo? _readMdBook(String repoRoot, String root) {
    final toml = _readText(repoRoot, _join(root, 'book.toml'));
    if (toml == null) return null;
    final fields = _parseTomlBook(toml);
    final src = fields['src'] ?? 'src';
    final contentRoot = _findSummaryRoot(repoRoot, root, src);
    if (contentRoot == null) return null;
    return BookConfigInfo(
      format: BookFormat.mdbook,
      contentRoot: contentRoot,
      title: fields['title'] ?? '',
      author: fields['authors'] ?? '',
      description: fields['description'] ?? '',
      coverRaw: fields['cover-image'] ?? fields['cover'] ?? '',
    );
  }

  static String? _findSummaryRoot(String repoRoot, String root, String src) {
    final normalizedSrc = _normalize(src);
    final candidates = <String>[
      if (normalizedSrc.isNotEmpty) _join(root, normalizedSrc),
      root,
    ];
    for (final candidate in candidates) {
      if (_fileExists(repoRoot, _join(candidate, 'SUMMARY.md'))) {
        return candidate;
      }
    }
    return null;
  }

  static Map<String, String> _parseTomlBook(String text) {
    final fields = <String, String>{};
    var section = '';
    for (final rawLine in text.replaceAll('\r\n', '\n').split('\n')) {
      final line = _stripTomlComment(rawLine).trim();
      if (line.isEmpty) continue;
      if (line.startsWith('[') && line.endsWith(']')) {
        section = line.substring(1, line.length - 1).trim().toLowerCase();
        continue;
      }
      if (section.isNotEmpty && section != 'book') continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final key = line.substring(0, eq).trim().toLowerCase();
      final value = _tomlValue(line.substring(eq + 1).trim());
      if (value.isNotEmpty) fields[key] = value;
    }
    return fields;
  }

  static String _stripTomlComment(String line) {
    String? quote;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (quote != null) {
        if (c == quote && (i == 0 || line[i - 1] != r'\')) quote = null;
        continue;
      }
      if (c == '"' || c == "'") {
        quote = c;
      } else if (c == '#') {
        return line.substring(0, i);
      }
    }
    return line;
  }

  static String _tomlValue(String raw) {
    final value = raw.trim();
    if (value.startsWith('[') && value.endsWith(']')) {
      final items = <String>[];
      final inner = value.substring(1, value.length - 1);
      for (final part in inner.split(',')) {
        final item = _unquote(part.trim());
        if (item.isNotEmpty) items.add(item);
      }
      return items.join(' / ');
    }
    return _unquote(value);
  }

  static BookConfigInfo? _readMkDocs(String repoRoot, String root) {
    final text =
        _readText(repoRoot, _join(root, 'mkdocs.yml')) ??
        _readText(repoRoot, _join(root, 'mkdocs.yaml'));
    if (text == null) return null;
    final parsed = _parseMkDocsYaml(text);
    final docsDir = _normalize(parsed.docsDir);
    final contentRoot = docsDir.isEmpty ? root : _join(root, docsDir);
    return BookConfigInfo(
      format: BookFormat.mkdocs,
      contentRoot: contentRoot,
      title: parsed.siteName,
      author: parsed.siteAuthor,
      description: parsed.siteDescription,
      nav: parsed.nav,
    );
  }

  static _MkDocsParsed _parseMkDocsYaml(String text) {
    final parsed = _MkDocsParsed();
    final navRaw = <({int indent, String text})>[];
    var inNav = false;

    for (final rawLine in text.replaceAll('\r\n', '\n').split('\n')) {
      final noBom = rawLine.startsWith('\ufeff')
          ? rawLine.substring(1)
          : rawLine;
      final trimmed = noBom.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final indent = _indentOf(noBom);
      if (indent == 0) {
        final colon = noBom.indexOf(':');
        if (colon <= 0) {
          inNav = false;
          continue;
        }
        final key = noBom.substring(0, colon).trim().toLowerCase();
        final rawValue = noBom.substring(colon + 1).trim();
        if (key == 'nav') {
          inNav = rawValue.isEmpty;
          continue;
        }
        inNav = false;
        switch (key) {
          case 'site_name':
            parsed.siteName = _yamlScalar(rawValue);
          case 'site_author':
            parsed.siteAuthor = _yamlScalar(rawValue);
          case 'site_description':
            parsed.siteDescription = _yamlScalar(rawValue);
          case 'docs_dir':
            parsed.docsDir = _yamlScalar(rawValue);
        }
        continue;
      }
      if (!inNav || !trimmed.startsWith('-')) continue;
      navRaw.add((indent: indent, text: trimmed));
    }

    if (navRaw.isEmpty) return parsed;
    final levels = navRaw.map((e) => e.indent).toSet().toList()..sort();
    for (final entry in navRaw) {
      var content = entry.text.replaceFirst(RegExp(r'^-\s*'), '').trim();
      if (content.isEmpty) continue;
      String title;
      String path;
      final colon = content.indexOf(':');
      if (colon >= 0) {
        title = _unquote(content.substring(0, colon).trim());
        var right = content.substring(colon + 1).trim();
        final hash = _yamlCommentIndex(right);
        if (hash >= 0) right = right.substring(0, hash).trim();
        path = _unquote(right);
      } else {
        final hash = _yamlCommentIndex(content);
        if (hash >= 0) content = content.substring(0, hash).trim();
        title = '';
        path = _unquote(content);
      }
      if (path.isEmpty) continue;
      final lower = path.toLowerCase();
      if (lower.startsWith('http://') ||
          lower.startsWith('https://') ||
          lower.startsWith('mailto:')) {
        continue;
      }
      final depth = levels.indexOf(entry.indent);
      parsed.nav.add(
        BookNavEntry(title: title, path: path, depth: depth < 0 ? 0 : depth),
      );
    }
    return parsed;
  }

  static BookConfigInfo? _readDocusaurus(String repoRoot, String root) {
    String? config;
    for (final ext in const ['js', 'ts', 'mjs', 'cjs']) {
      config = _readText(repoRoot, _join(root, 'docusaurus.config.$ext'));
      if (config != null) break;
    }
    if (config == null) return null;
    final hasSidebars = _hasDocusaurusSidebars(repoRoot, root);
    final docsPath = _join(root, 'docs');
    if (!hasSidebars && !_dirExists(repoRoot, docsPath)) return null;
    final contentRoot = _dirExists(repoRoot, docsPath) ? docsPath : root;
    return BookConfigInfo(
      format: BookFormat.docusaurus,
      contentRoot: contentRoot,
      title: _extractJsString(config, 'title') ?? '',
      description: _extractJsString(config, 'tagline') ?? '',
    );
  }

  static bool _hasDocusaurusSidebars(String repoRoot, String root) {
    for (final ext in const ['js', 'ts', 'mjs', 'cjs', 'json']) {
      if (_fileExists(repoRoot, _join(root, 'sidebars.$ext'))) return true;
    }
    return _dirExists(repoRoot, _join(root, 'sidebars'));
  }

  static BookConfigInfo? _readVuePress(String repoRoot, String root) {
    for (final (dirName, format) in const [
      ('.vitepress', BookFormat.vitepress),
      ('.vuepress', BookFormat.vuepress),
    ]) {
      for (final ext in const ['js', 'ts', 'mjs', 'cjs']) {
        final config = _readText(repoRoot, _join(root, '$dirName/config.$ext'));
        if (config == null) continue;
        return BookConfigInfo(
          format: format,
          contentRoot: root,
          title: _extractJsString(config, 'title') ?? '',
          description: _extractJsString(config, 'description') ?? '',
        );
      }
    }
    return null;
  }

  static String? _extractJsString(String source, String key) {
    final pattern = RegExp(
      '(?:^|[\\s,{])${RegExp.escape(key)}\\s*[:=]\\s*'
      '([\'"`])([^\'"`]+)[\'"`]',
      multiLine: true,
    );
    final match = pattern.firstMatch(source);
    final value = match?.group(2)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  static String _yamlScalar(String raw) {
    var value = raw;
    final comment = _yamlCommentIndex(value);
    if (comment >= 0) value = value.substring(0, comment);
    return _unquote(value.trim());
  }

  static int _yamlCommentIndex(String value) {
    String? quote;
    for (var i = 0; i < value.length; i++) {
      final c = value[i];
      if (quote != null) {
        if (c == quote) quote = null;
        continue;
      }
      if (c == '"' || c == "'") {
        quote = c;
      } else if (c == '#' && (i == 0 || value[i - 1].trim().isEmpty)) {
        return i;
      }
    }
    return -1;
  }

  static String _unquote(String value) {
    var text = value.trim();
    if (text.length >= 2) {
      final first = text[0];
      final last = text[text.length - 1];
      if ((first == '"' && last == '"') ||
          (first == "'" && last == "'") ||
          (first == '`' && last == '`')) {
        text = text.substring(1, text.length - 1);
      }
    }
    return text.trim();
  }

  static int _indentOf(String line) {
    var width = 0;
    for (final rune in line.runes) {
      if (rune == 0x20) {
        width += 1;
      } else if (rune == 0x09) {
        width += 4;
      } else {
        break;
      }
    }
    return width;
  }

  static String _join(String root, String child) {
    final a = _normalize(root);
    final b = _normalize(child);
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    return '$a/$b';
  }

  static String _normalize(String path) {
    final parts = <String>[];
    for (final part in path.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
        continue;
      }
      parts.add(part);
    }
    return parts.join('/');
  }

  static File _file(String repoRoot, String relative) {
    final sep = Platform.pathSeparator;
    return File('$repoRoot$sep${relative.replaceAll('/', sep)}');
  }

  static String? _readText(String repoRoot, String relative) {
    try {
      final file = _file(repoRoot, relative);
      if (!file.existsSync()) return null;
      return file.readAsStringSync(encoding: utf8);
    } on Object {
      return null;
    }
  }

  static bool _fileExists(String repoRoot, String relative) {
    try {
      return _file(repoRoot, relative).existsSync();
    } on Object {
      return false;
    }
  }

  static bool _dirExists(String repoRoot, String relative) {
    try {
      final sep = Platform.pathSeparator;
      final path = relative.isEmpty
          ? repoRoot
          : '$repoRoot$sep${relative.replaceAll('/', sep)}';
      return Directory(path).existsSync();
    } on Object {
      return false;
    }
  }
}

class _MkDocsParsed {
  String siteName = '';
  String siteAuthor = '';
  String siteDescription = '';
  String docsDir = '';
  final List<BookNavEntry> nav = [];
}
