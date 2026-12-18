import 'dart:convert';
import 'dart:io';

import '../git/repo_meta.dart';
import '../notes/note_scanner.dart';
import '../utils/uri_text.dart';
import 'book.dart';
import 'user_books.dart';

/// docsify 仓库的 `$docsify` 内联配置（index.html `<script>` 里的
/// JS 对象字面量）。只提取与目录生成相关的字段。
class DocsifyConfig {
  const DocsifyConfig({required this.sidebarFile, this.homepage});

  /// loadSidebar 指向的侧边栏文件名；docsify 默认 `_sidebar.md`。
  final String sidebarFile;

  /// homepage 指定的首页路由（相对仓库根，扩展名省略）；未配置为 null。
  final String? homepage;

  /// 从 index.html 文本解析；没有 `$docsify` 配置返回 null。
  static DocsifyConfig? parse(String indexHtml) {
    final marker = indexHtml.indexOf(r'$docsify');
    if (marker < 0) return null;
    final loadSidebar = RegExp(
      r'''loadSidebar\s*:\s*(?:true|\'([^\']+)\'|"([^"]+)")''',
    ).firstMatch(indexHtml);
    if (loadSidebar == null) return null;
    final custom = loadSidebar.group(1) ?? loadSidebar.group(2);
    final homepage = RegExp(
      r'''homepage\s*:\s*[\'"]([^\'"]+)[\'"]''',
    ).firstMatch(indexHtml)?.group(1);
    return DocsifyConfig(
      // 自定义文件名允许以 / 开头（docsify 路由习惯），按仓库内相对路径处理
      sidebarFile: custom == null || custom.isEmpty
          ? BookOutlineReader.sidebarFileName
          : custom.replaceFirst(RegExp(r'^/'), ''),
      homepage: homepage,
    );
  }
}

/// 书单发现与解析：显式清单优先，其次 SUMMARY.md / _sidebar.md，
/// 最后按目录里的 Markdown 文件自动推断。
class BookOutlineReader {
  static const manifestFileName = '.pullread-book.json';
  static const summaryFileName = 'SUMMARY.md';
  static const sidebarFileName = '_sidebar.md';

  /// 读取指定书根的大纲；没有任何章节时返回 null。
  ///
  /// [files] 来自 [NoteIndexCache]，避免在 UI 线程递归扫描磁盘。
  /// 用户创建的书单（[UserBookStore]）优先级最高：章节顺序由用户确定，
  /// 自动推断无法保证稳定顺序。
  static BookOutline? read(
    String repoRoot,
    String rootPath,
    List<NoteFile> files,
  ) {
    final root = normalizeRoot(rootPath);
    final existing = <String>{
      for (final file in files) file.relativePath.replaceAll('\\', '/'),
    };
    // 转义路径按真实文件解析：原始路径存在就用原始（文件名字面含
    // %20 的仓库不受影响），解码后存在才用解码（历史 SUMMARY 链接）
    String? resolvePath(String path) {
      if (existing.contains(path)) return path;
      if (path.contains('%')) {
        final decoded = decodeUriPathLenient(path);
        if (existing.contains(decoded)) return decoded;
      }
      return null;
    }

    for (final userBook in UserBookStore.read(repoRoot)) {
      if (normalizeRoot(userBook.rootPath) != root) continue;
      // 按真实文件过滤：pull 删文件 / 缓存过期 / 转义不一致都不再进入阅读
      final chapters = <BookChapter>[];
      final seen = <String>{};
      for (final chapter in userBook.chapters) {
        final path = resolvePath(chapter.path);
        if (path == null || !seen.add(path)) continue;
        chapters.add(
          BookChapter(title: chapter.title, path: path, depth: chapter.depth),
        );
      }
      // 即使章节全缺失也保留用户书单本身：否则会静默回退到自动推断，
      // 打开后显示成另一本书。UI 用空目录提示用户去编辑/重新扫描。
      return BookOutline(
        rootPath: root,
        title: userBook.title,
        chapters: chapters,
        source: BookOutlineSource.user,
      );
    }
    final manifest = _readFile(repoRoot, root, manifestFileName);
    if (manifest != null) {
      final outline = parseManifest(
        manifest,
        rootPath: root,
        titleFallback: _fallbackTitle(repoRoot, root),
      );
      if (outline != null) return outline;
    }

    final summary = _readFile(repoRoot, root, summaryFileName);
    if (summary != null) {
      final chapters = parseOutlineMarkdown(
        summary,
        rootPath: root,
        existing: existing,
      );
      if (chapters.isNotEmpty) {
        return BookOutline(
          rootPath: root,
          title: _headingTitle(summary) ?? _fallbackTitle(repoRoot, root),
          chapters: chapters,
          source: BookOutlineSource.summary,
        );
      }
    }

    // docsify：默认 `_sidebar.md`，`$docsify.loadSidebar` 可指向自定义
    // 文件名。自定义文件仅在默认侧边栏不存在或解析为空时生效。
    final docsify = readDocsify(repoRoot, root);
    final sidebarNames = [
      sidebarFileName,
      if (docsify != null && docsify.sidebarFile != sidebarFileName)
        docsify.sidebarFile,
    ];
    for (final name in sidebarNames) {
      final sidebar = _readFile(repoRoot, root, name);
      if (sidebar == null) continue;
      final chapters = parseOutlineMarkdown(
        sidebar,
        rootPath: root,
        existing: existing,
      );
      if (chapters.isNotEmpty) {
        return BookOutline(
          rootPath: root,
          title: _headingTitle(sidebar) ?? _fallbackTitle(repoRoot, root),
          chapters: chapters,
          source: BookOutlineSource.sidebar,
        );
      }
    }

    final inferred = infer(repoRoot, root, files);
    return inferred.isEmpty ? null : inferred;
  }

  /// 解析 `.pullread-book.json`。支持两种结构：
  /// `{"title": "...", "chapters": [...]}` 或直接给出章节数组。
  static BookOutline? parseManifest(
    String text, {
    required String rootPath,
    required String titleFallback,
  }) {
    Object? raw;
    try {
      raw = jsonDecode(text.replaceFirst('\ufeff', ''));
    } on FormatException {
      return null;
    }
    final root = normalizeRoot(rootPath);
    String title = titleFallback;
    Object? chapterList;
    if (raw is List) {
      chapterList = raw;
    } else if (raw is Map) {
      final t = raw['title'];
      if (t is String && t.trim().isNotEmpty) title = t.trim();
      chapterList = raw['chapters'] ?? raw['items'];
    }
    if (chapterList is! List) return null;
    final chapters = <BookChapter>[];
    _flattenManifest(
      chapterList,
      rootPath: root,
      depth: 0,
      out: chapters,
      seen: <String>{},
    );
    if (chapters.isEmpty) return null;
    return BookOutline(
      rootPath: root,
      title: title,
      chapters: chapters,
      source: BookOutlineSource.manifest,
    );
  }

  /// 解析 mdBook `SUMMARY.md` / docsify `_sidebar.md` 的列表链接。
  ///
  /// [existing] 是书根下真实存在的文档路径集合：docsify 惯用 `#/path`
  /// 路由链接（扩展名省略），需要对照真实文件解析成 `.md` 文档。
  static List<BookChapter> parseOutlineMarkdown(
    String text, {
    required String rootPath,
    Set<String> existing = const {},
  }) {
    final raw = <({int indent, String title, String href})>[];
    final pattern = RegExp(
      r'^(\s*)(?:[-*+]|\d+[.)])\s+\[(.+?)\]\(\s*([^)\s]+)(?:\s+"[^"]*")?\s*\)',
    );
    for (final line in const LineSplitter().convert(text)) {
      final match = pattern.firstMatch(line.replaceFirst('\ufeff', ''));
      if (match == null) continue;
      raw.add((
        indent: _indentWidth(match.group(1) ?? ''),
        title: _cleanTitle(match.group(2) ?? ''),
        href: match.group(3) ?? '',
      ));
    }
    if (raw.isEmpty) return const [];

    final levels = raw.map((e) => e.indent).toSet().toList()..sort();
    final chapters = <BookChapter>[];
    final seen = <String>{};
    for (final entry in raw) {
      final path = normalizeChapterPath(
        entry.href,
        basePath: rootPath,
        existing: existing,
      );
      if (path == null || !seen.add(path)) continue;
      final depth = levels.indexOf(entry.indent);
      chapters.add(
        BookChapter(
          title: entry.title.isEmpty
              ? _fileNameTitle(path.split('/').last)
              : entry.title,
          path: path,
          depth: depth < 0 ? 0 : depth,
        ),
      );
    }
    return chapters;
  }

  /// 从文件列表推断书单：按相对路径自然排序，目录层级映射为缩进。
  static BookOutline infer(
    String repoRoot,
    String rootPath,
    List<NoteFile> files,
  ) {
    final root = normalizeRoot(rootPath);
    final prefix = root.isEmpty ? '' : '$root/';
    final docs = <NoteFile>[];
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      if (!path.startsWith(prefix)) continue;
      if (!isBookDocument(path)) continue;
      final name = path.split('/').last;
      if (name == manifestFileName ||
          name == summaryFileName ||
          name == sidebarFileName) {
        continue;
      }
      docs.add(file);
    }
    docs.sort((a, b) => compareNatural(a.relativePath, b.relativePath));
    final chapters = <BookChapter>[];
    for (final file in docs) {
      final path = file.relativePath.replaceAll('\\', '/');
      final inside = root.isEmpty ? path : path.substring(prefix.length);
      final depth = inside.split('/').length - 1;
      chapters.add(
        BookChapter(
          title: _fileNameTitle(inside.split('/').last),
          path: path,
          depth: depth,
        ),
      );
    }
    // GitHub 语义：书根 README/index 作为仓库介绍排在第一（仅书根一级）
    final homeIndex = chapters.indexWhere((chapter) {
      final inside = chapter.path.substring(prefix.length);
      if (inside.contains('/')) return false;
      final name = inside.split('/').last.toLowerCase();
      return name == 'readme.md' || name == 'index.md';
    });
    if (homeIndex > 0) chapters.insert(0, chapters.removeAt(homeIndex));
    return BookOutline(
      rootPath: root,
      title: _fallbackTitle(repoRoot, root),
      chapters: chapters,
      source: BookOutlineSource.inferred,
    );
  }

  /// 发现所有可切换的书根（含仓库根与用户创建的书单）。
  static List<BookRoot> discover(String repoRoot, List<NoteFile> files) {
    final candidates = <String>{''};
    // 用户创建的书单永远可见，即使书根下没有任何清单/目录文件
    for (final userBook in UserBookStore.read(repoRoot)) {
      candidates.add(normalizeRoot(userBook.rootPath));
    }
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      final name = path.split('/').last;
      if (name != manifestFileName &&
          name != summaryFileName &&
          name != sidebarFileName) {
        continue;
      }
      final slash = path.lastIndexOf('/');
      candidates.add(slash <= 0 ? '' : path.substring(0, slash));
    }
    // docsify 仓库：侧边栏可能用自定义文件名（loadSidebar），或全部走
    // `#/` 路由链接，没有 SUMMARY/_sidebar 命名线索。仓库根的 index.html
    // 是 docsify 的标志——把根与一级目录都纳入候选，read() 自会过滤掉
    // 没有可用大纲的目录。
    if (readDocsify(repoRoot, '') != null) {
      for (final file in files) {
        final path = file.relativePath.replaceAll('\\', '/');
        if (!isBookDocument(path)) continue;
        final slash = path.indexOf('/');
        if (slash <= 0) continue;
        candidates.add(path.substring(0, slash));
      }
    }
    final roots = <BookRoot>[];
    for (final root in candidates) {
      final outline = read(repoRoot, root, files);
      if (outline == null || outline.isEmpty) continue;
      roots.add(
        BookRoot(
          path: outline.rootPath,
          title: outline.title,
          source: outline.source,
          chapterCount: outline.chapters.length,
        ),
      );
    }
    roots.sort((a, b) {
      final bySource = a.source.index.compareTo(b.source.index);
      if (bySource != 0) return bySource;
      final byDepth = a.path
          .split('/')
          .length
          .compareTo(b.path.split('/').length);
      if (byDepth != 0) return byDepth;
      return compareNatural(a.path, b.path);
    });
    return roots;
  }

  /// 读取 `.meta` 里缓存的书根列表；无缓存返回空列表。
  /// 仅作打开电子书页时的即时初值，真实发现结果随后重算覆盖。
  static List<BookRoot> readCachedRoots(String repoRoot) {
    final cached = RepoMeta.readBookRootsCache(repoRoot);
    if (cached == null) return const [];
    final roots = <BookRoot>[];
    for (final entry in cached) {
      final path = entry['path'];
      final sourceIndex = entry['source'];
      if (path is! String || sourceIndex is! int) continue;
      if (sourceIndex < 0 || sourceIndex >= BookOutlineSource.values.length) {
        continue;
      }
      roots.add(
        BookRoot(
          path: path,
          title: entry['title'] is String ? entry['title'] as String : path,
          source: BookOutlineSource.values[sourceIndex],
          chapterCount: entry['chapterCount'] is int
              ? entry['chapterCount'] as int
              : 0,
        ),
      );
    }
    return roots;
  }

  /// 把发现结果写回 `.meta` 书单缓存；写失败不影响功能。
  static void cacheRoots(String repoRoot, List<BookRoot> roots) {
    try {
      RepoMeta.saveBookRootsCache(repoRoot, [
        for (final root in roots)
          {
            'path': root.path,
            'title': root.title,
            'source': root.source.index,
            'chapterCount': root.chapterCount,
          },
      ]);
    } on Object {
      // 缓存仅用于展示加速
    }
  }

  static bool isBookDocument(String path) {
    final lower = path.toLowerCase();
    for (final ext in NoteScanner.mdExtensions) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  /// 读取书根目录下 `index.html` 的 docsify 配置；不是 docsify 仓库
  /// （无 index.html 或无 `$docsify` 配置）返回 null。
  static DocsifyConfig? readDocsify(String repoRoot, String rootPath) {
    final index = _readFile(repoRoot, rootPath, 'index.html');
    if (index == null) return null;
    return DocsifyConfig.parse(index);
  }

  /// 把大纲里的链接规范成仓库根相对路径；外部链接/越界/非文档返回 null。
  ///
  /// [existing] 供 docsify `#/path` 路由链接对照真实文件（原始路径或
  /// 宽松解码后）解析；为空时按 `path.md` 兜底。
  static String? normalizeChapterPath(
    String href, {
    required String basePath,
    Set<String> existing = const {},
  }) {
    var raw = href.trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('#/')) {
      // docsify 路由链接：#/path = 扩展名省略的文档路由；README/index
      // 是目录入口。按 path.md → path/README.md → path/index.md 解析。
      // 纯锚点（`#标题`，不以 / 开头）仍按原行为过滤。
      var route = raw
          .substring(2)
          .split('#')
          .first
          .split('?')
          .first
          .replaceAll('\\', '/')
          .trim();
      while (route.startsWith('/')) {
        route = route.substring(1);
      }
      final candidates = route.isEmpty
          ? ['README.md', 'index.md']
          : route.toLowerCase().endsWith('.md')
          ? [route]
          : ['$route.md', '$route/README.md', '$route/index.md'];
      for (final candidate in candidates) {
        final resolved = _normalizeDocHref(
          candidate,
          basePath: basePath,
          existing: existing,
        );
        if (resolved != null) return resolved;
      }
      return null;
    }
    if (raw.startsWith('#')) return null;
    if (raw.startsWith('<') && raw.endsWith('>')) {
      raw = raw.substring(1, raw.length - 1).trim();
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.hasScheme) return null;
    raw = raw.split('#').first.split('?').first;
    if (raw.isEmpty) return null;
    // 宽容解码：Uri.decodeFull 遇到「未编码中文 + %20」混合会抛异常
    // （hello-agents 的 _sidebar.md 正是这种），保留原文会让章节打不开
    raw = decodeUriPathLenient(raw);
    raw = raw.replaceAll('\\', '/');
    final segments = <String>[];
    if (raw.startsWith('/')) {
      // 以仓库根为基准
    } else {
      final base = normalizeRoot(basePath);
      if (base.isNotEmpty) segments.addAll(base.split('/'));
    }
    for (final part in raw.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (segments.isEmpty) return null;
        segments.removeLast();
        continue;
      }
      segments.add(part);
    }
    if (segments.isEmpty) return null;
    final path = segments.join('/');
    return isBookDocument(path) ? path : null;
  }

  /// docsify 路由候选解析：规范化后对照真实文件（原始路径或宽松解码）；
  /// 无 existing 可对照时按规范化结果兜底（与 `.md` 链接行为一致）。
  static String? _normalizeDocHref(
    String candidate, {
    required String basePath,
    required Set<String> existing,
  }) {
    final path = normalizeChapterPath(candidate, basePath: basePath);
    if (path == null) return null;
    if (existing.isEmpty || existing.contains(path)) return path;
    final decoded = decodeUriPathLenient(path);
    return existing.contains(decoded) ? decoded : null;
  }

  static String normalizeRoot(String path) {
    final parts = <String>[];
    for (final part in path.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        // 书根必须是仓库内路径；越界段直接丢弃，避免 .meta 里的手改/旧数据
        // 把 IO 引到仓库外。
        if (parts.isNotEmpty) parts.removeLast();
        continue;
      }
      parts.add(part);
    }
    return parts.join('/');
  }

  static void _flattenManifest(
    List<dynamic> items, {
    required String rootPath,
    required int depth,
    required List<BookChapter> out,
    required Set<String> seen,
  }) {
    for (final item in items) {
      if (item is String) {
        final path = normalizeChapterPath(item, basePath: rootPath);
        if (path == null || !seen.add(path)) continue;
        out.add(
          BookChapter(
            title: _fileNameTitle(path.split('/').last),
            path: path,
            depth: depth,
          ),
        );
        continue;
      }
      if (item is! Map) continue;
      final rawPath = item['path'] ?? item['file'] ?? item['href'];
      final rawTitle = item['title'] ?? item['name'];
      final children = item['children'] ?? item['items'];
      if (rawPath is String) {
        final path = normalizeChapterPath(rawPath, basePath: rootPath);
        if (path != null && seen.add(path)) {
          final title = rawTitle is String ? _cleanTitle(rawTitle) : '';
          out.add(
            BookChapter(
              title: title.isEmpty
                  ? _fileNameTitle(path.split('/').last)
                  : title,
              path: path,
              depth: depth,
            ),
          );
        }
      }
      if (children is List) {
        _flattenManifest(
          children,
          rootPath: rootPath,
          depth: depth + 1,
          out: out,
          seen: seen,
        );
      }
    }
  }

  static String? _readFile(String repoRoot, String rootPath, String name) {
    try {
      final file = File(_absolute(repoRoot, rootPath, name));
      if (!file.existsSync()) return null;
      return file.readAsStringSync(encoding: utf8);
    } on Object {
      return null;
    }
  }

  static String _absolute(String repoRoot, String rootPath, String name) {
    final sep = Platform.pathSeparator;
    final dir = rootPath.isEmpty
        ? repoRoot
        : '$repoRoot$sep${rootPath.replaceAll('/', sep)}';
    return '$dir$sep$name';
  }

  static String _fallbackTitle(String repoRoot, String rootPath) {
    if (rootPath.isEmpty) {
      final name = repoRoot.split(RegExp(r'[\\/]')).last;
      return name.isEmpty ? '书单' : name;
    }
    final name = rootPath.split('/').last;
    return name.isEmpty ? '书单' : name;
  }

  static String? _headingTitle(String text) {
    for (final line in const LineSplitter().convert(text)) {
      final trimmed = line.trim();
      if (trimmed.startsWith('# ')) {
        final title = trimmed.substring(2).trim();
        if (title.isNotEmpty) return title;
      }
    }
    return null;
  }

  static int _indentWidth(String leading) {
    var width = 0;
    for (final rune in leading.runes) {
      width += rune == 0x09 ? 4 : 1;
    }
    return width;
  }

  static String _cleanTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\*\*|__|`'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _fileNameTitle(String fileName) {
    final dot = fileName.lastIndexOf('.');
    var name = dot > 0 ? fileName.substring(0, dot) : fileName;
    name = name.replaceFirst(RegExp(r'^\d+[._\-\s]+'), '');
    name = name.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    if (name.isEmpty) {
      name = dot > 0 ? fileName.substring(0, dot) : fileName;
    }
    return name;
  }
}
