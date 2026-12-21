import 'dart:convert';
import 'dart:io';

import '../git/repo_meta.dart';
import '../notes/note_scanner.dart';
import '../utils/uri_text.dart';
import 'book.dart';
import 'docsify_config.dart';
import 'user_books.dart';

export 'docsify_config.dart' show DocsifyConfig;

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

    final docsify = readDocsify(repoRoot, root);
    final contentBase = docsify == null
        ? root
        : docsifyContentRoot(repoRoot, root, docsify);
    final special = _specialDocPaths(contentBase, root, docsify);

    // docsify 仓库允许 index.html 放在嵌套目录（如 docs/index.html），
    // SUMMARY 也可能在内容根。先查书根，再查 docsify 内容根。
    final summaryDirs = <String>[root, if (contentBase != root) contentBase];
    for (final dir in summaryDirs) {
      final summary = _readFile(repoRoot, dir, summaryFileName);
      if (summary == null) continue;
      final chapters = parseOutlineMarkdown(
        summary,
        rootPath: dir,
        existing: existing,
        excludePaths: special,
      );
      if (chapters.isNotEmpty) {
        return BookOutline(
          rootPath: root,
          title:
              _headingTitle(summary) ??
              docsify?.name ??
              _fallbackTitle(repoRoot, root),
          chapters: chapters,
          source: BookOutlineSource.summary,
          format: docsify == null ? null : BookFormat.gitbook,
        );
      }
    }

    // docsify：默认 `_sidebar.md`，`$docsify.loadSidebar` 可指向自定义
    // 文件名。自定义文件仅在默认侧边栏不存在或解析为空时生效。
    final sidebarNames = <String>[
      if (docsify != null) docsify.sidebarFile,
      sidebarFileName,
      if (docsify != null && docsify.sidebarFile != sidebarFileName)
        docsify.sidebarFile,
    ];
    final seenNames = <String>{};
    for (final name in sidebarNames) {
      if (!seenNames.add(name)) continue;
      final dirs = <String>[if (docsify != null) contentBase, root];
      for (final dir in dirs.toSet()) {
        final resolvedSidebar = _resolveSidebarFile(repoRoot, dir, name);
        if (resolvedSidebar == null) continue;
        final sidebar = _readTextFile(resolvedSidebar.file);
        if (sidebar == null) continue;
        final chapters = parseOutlineMarkdown(
          sidebar,
          rootPath: resolvedSidebar.dir,
          existing: existing,
          docsify: docsify,
          docsifyBasePath: docsify == null ? null : contentBase,
          excludePaths: special,
        );
        if (chapters.isEmpty) continue;
        final homepage = docsify == null
            ? null
            : resolveDocsifyHomepage(repoRoot, contentBase, docsify, existing);
        final withHome = _ensureHomepageFirst(chapters, homepage);
        return BookOutline(
          rootPath: root,
          title:
              docsify?.name ??
              _headingTitle(sidebar) ??
              _fallbackTitle(repoRoot, root),
          chapters: withHome,
          source: BookOutlineSource.sidebar,
          format: docsify == null ? null : BookFormat.docsify,
          docsify: docsify,
          homepagePath: homepage,
        );
      }
    }

    final inferred = infer(
      repoRoot,
      docsify == null ? root : contentBase,
      files,
    );
    if (inferred.isEmpty) return null;
    final homepage = docsify == null
        ? null
        : resolveDocsifyHomepage(repoRoot, contentBase, docsify, existing);
    final withHome = _ensureHomepageFirst(inferred.chapters, homepage);
    return BookOutline(
      rootPath: root,
      title: docsify?.name ?? inferred.title,
      chapters: withHome,
      source: inferred.source,
      format: docsify == null ? null : BookFormat.docsify,
      docsify: docsify,
      homepagePath: homepage,
    );
  }

  static List<BookChapter> _ensureHomepageFirst(
    List<BookChapter> chapters,
    String? homepage,
  ) {
    if (homepage == null) return chapters;
    final index = chapters.indexWhere((chapter) => chapter.path == homepage);
    if (index < 0) {
      return [BookChapter(title: '首页', path: homepage, depth: 0), ...chapters];
    }
    if (index == 0) return chapters;
    // 保留章节在侧边栏里的顺序与标题，只把首页标记交给 BookSite 处理；
    // 不强行移动，避免用户在侧边栏里特意安排的位置丢失。
    return chapters;
  }

  static ({File file, String dir})? _resolveSidebarFile(
    String repoRoot,
    String dir,
    String name,
  ) {
    final clean = name.trim().replaceAll('\\', '/');
    if (clean.isEmpty) return null;
    final sep = Platform.pathSeparator;
    final relativeNames = <String>[];
    if (clean.startsWith('/')) {
      relativeNames.add(normalizeRoot(clean));
    } else {
      final relative = normalizeRoot(dir.isEmpty ? clean : '$dir/$clean');
      if (relative.isNotEmpty) relativeNames.add(relative);
      // 兼容旧侧边栏写在书根但正文位于 basePath 的情况。
      if (dir.isNotEmpty) {
        final fallback = normalizeRoot(clean);
        if (fallback.isNotEmpty && !relativeNames.contains(fallback)) {
          relativeNames.add(fallback);
        }
      }
    }
    for (final relative in relativeNames) {
      final file = File('$repoRoot$sep${relative.replaceAll('/', sep)}');
      if (!file.existsSync()) continue;
      final slash = relative.lastIndexOf('/');
      return (file: file, dir: slash < 0 ? '' : relative.substring(0, slash));
    }
    return null;
  }

  static String? _readTextFile(File file) {
    try {
      return file.readAsStringSync(encoding: utf8);
    } on Object {
      return null;
    }
  }

  static Set<String> _specialDocPaths(
    String contentBase,
    String root,
    DocsifyConfig? docsify,
  ) {
    final out = <String>{};
    for (final dir in {contentBase, root}) {
      final prefix = dir.isEmpty ? '' : '$dir/';
      for (final name in [
        sidebarFileName,
        '_navbar.md',
        '_coverpage.md',
        if (docsify != null) docsify.sidebarFile,
        if (docsify?.navbarFile != null) docsify!.navbarFile!,
        if (docsify?.coverpageFile != null) docsify!.coverpageFile!,
      ]) {
        final clean = name.trim().replaceFirst(RegExp(r'^/+'), '');
        if (clean.isEmpty) continue;
        out.add('$prefix$clean');
      }
    }
    return out;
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
    var author = '';
    var description = '';
    String? coverPath;
    Object? chapterList;
    if (raw is List) {
      chapterList = raw;
    } else if (raw is Map) {
      final t = raw['title'];
      if (t is String && t.trim().isNotEmpty) title = t.trim();
      final rawAuthor = raw['author'] ?? raw['authors'];
      if (rawAuthor is String && rawAuthor.trim().isNotEmpty) {
        author = rawAuthor.trim();
      } else if (rawAuthor is List) {
        author = rawAuthor
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .join(' / ');
      }
      final rawDescription = raw['description'] ?? raw['summary'];
      if (rawDescription is String && rawDescription.trim().isNotEmpty) {
        description = rawDescription.trim();
      }
      final rawCover = raw['cover'] ?? raw['coverPath'];
      if (rawCover is String && rawCover.trim().isNotEmpty) {
        coverPath = resolveRepoRelativePath(rawCover, basePath: root);
      }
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
      author: author,
      description: description,
      coverPath: coverPath,
      format: BookFormat.manifest,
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
    DocsifyConfig? docsify,
    String? docsifyBasePath,
    Set<String> excludePaths = const {},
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
        docsify: docsify,
        docsifyBasePath: docsifyBasePath,
      );
      if (path == null || !seen.add(path)) continue;
      if (excludePaths.contains(path)) continue;
      if (_isSpecialDocName(path)) continue;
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
          _isSpecialDocName(path)) {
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
    // docsify 站点可以放在仓库根，也可以放在嵌套目录（如 docs/index.html）。
    // 把每个带 `$docsify` 配置的 index.html 所在目录纳入候选；再兼容
    // 只有根 docsify、但章节按一级目录分组的仓库。
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      if (!path.toLowerCase().endsWith('index.html')) continue;
      final slash = path.lastIndexOf('/');
      final dir = slash <= 0 ? '' : path.substring(0, slash);
      if (readDocsify(repoRoot, dir) != null) candidates.add(dir);
    }
    if (readDocsify(repoRoot, '') != null) {
      for (final file in files) {
        final path = file.relativePath.replaceAll('\\', '/');
        if (!isBookDocument(path)) continue;
        final slash = path.indexOf('/');
        if (slash <= 0) continue;
        candidates.add(path.substring(0, slash));
      }
    }
    final found = <({BookRoot root, BookOutline outline})>[];
    for (final root in candidates) {
      final outline = read(repoRoot, root, files);
      if (outline == null || outline.isEmpty) continue;
      found.add((
        outline: outline,
        root: BookRoot(
          path: outline.rootPath,
          title: outline.title,
          source: outline.source,
          chapterCount: outline.chapters.length,
        ),
      ));
    }
    // 嵌套 book root（如 docs/ 下的 docsify 站点）已识别时，父目录的
    // 纯推断书单只是把同一批章节再列一遍；去掉重复的祖先候选。
    found.removeWhere((entry) {
      if (entry.root.source != BookOutlineSource.inferred) return false;
      for (final other in found) {
        if (identical(other, entry)) continue;
        if (other.root.source == BookOutlineSource.inferred) continue;
        final otherPath = other.root.path;
        if (otherPath.isEmpty) continue;
        if (entry.root.path.isNotEmpty &&
            (entry.root.path == otherPath ||
                entry.root.path.startsWith('$otherPath/'))) {
          continue;
        }
        if (entry.outline.chapters.every(
          (chapter) => chapter.path.startsWith('$otherPath/'),
        )) {
          return true;
        }
      }
      return false;
    });
    final roots = [for (final entry in found) entry.root];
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

  /// docsify 内容根（`basePath` 与书根合并后的仓库相对目录）。
  ///
  /// `basePath: '/docs/'`、书根 `''` → `docs`；书根 `books/a` 且 basePath
  /// 为空 → `books/a`。目录不存在时仍返回候选，交给读取阶段自然回退。
  static String docsifyContentRoot(
    String repoRoot,
    String rootPath,
    DocsifyConfig config,
  ) {
    final root = normalizeRoot(rootPath);
    var base = config.basePath.trim();
    if (base.isEmpty || base == '.' || base == '/') return root;
    base = base.split('#').first.split('?').first.replaceAll('\\', '/');
    while (base.startsWith('/')) {
      base = base.substring(1);
    }
    if (base.isEmpty) return root;
    final normalizedBase = normalizeRoot(base);
    if (normalizedBase.isEmpty) return root;
    if (root.isEmpty) return normalizedBase;
    if (normalizedBase == root || normalizedBase.startsWith('$root/')) {
      return normalizedBase;
    }
    final joined = normalizeRoot('$root/$normalizedBase');
    final sep = Platform.pathSeparator;
    if (Directory('$repoRoot$sep${joined.replaceAll('/', sep)}').existsSync()) {
      return joined;
    }
    // 有的仓库把 basePath 写成相对站点根（'/docs/'），而站点根就是书根。
    if (Directory('$repoRoot$sep${normalizedBase.replaceAll('/', sep)}')
            .existsSync() &&
        root.isEmpty) {
      return normalizedBase;
    }
    return joined;
  }

  /// 解析 docsify `homepage` 到仓库相对真实文件路径。
  static String? resolveDocsifyHomepage(
    String repoRoot,
    String contentBase,
    DocsifyConfig config,
    Set<String> existing,
  ) {
    final rawHome = config.homepage;
    if (rawHome == null || rawHome.trim().isEmpty) return null;
    var home = rawHome.trim();
    if (home.startsWith('#/')) home = home.substring(2);
    home = home.split('#').first.split('?').first;
    while (home.startsWith('/')) {
      home = home.substring(1);
    }
    final resolved = normalizeChapterPath(
      home.isEmpty ? '#/' : '#/$home',
      basePath: contentBase,
      existing: existing,
      docsify: config,
    );
    if (resolved != null) return resolved;
    // homepage 也可直接写带扩展名的相对路径，绕过路由别名。
    if (existing.isNotEmpty) {
      final direct = normalizeChapterPath(
        home,
        basePath: contentBase,
        existing: existing,
        docsify: config,
      );
      if (direct != null) return direct;
    }
    return null;
  }

  /// 解析仓库内相对资源路径（封面等），拒绝外部链接与越界。
  static String? resolveRepoRelativePath(String raw, {String basePath = ''}) {
    var value = raw.trim();
    if (value.isEmpty) return null;
    if (value.startsWith('<') && value.endsWith('>')) {
      value = value.substring(1, value.length - 1).trim();
    }
    value = decodeUriPathLenient(value.split('#').first.split('?').first)
        .replaceAll('\\', '/');
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) return null;
    final segments = <String>[];
    final base = normalizeRoot(basePath);
    if (!value.startsWith('/') && base.isNotEmpty) {
      segments.addAll(base.split('/'));
    }
    for (final part in value.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (segments.isEmpty) return null;
        segments.removeLast();
        continue;
      }
      segments.add(part);
    }
    return segments.isEmpty ? null : segments.join('/');
  }

  static bool _looksLikeDocFile(String path) {
    final lower = path.toLowerCase();
    for (final ext in NoteScanner.mdExtensions) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  static bool _isSpecialDocName(String path) {
    final name = path.split('/').last.toLowerCase();
    return name == '_sidebar.md' ||
        name == '_navbar.md' ||
        name == '_coverpage.md' ||
        name == 'sidebar.md' ||
        name == 'navbar.md' ||
        name == 'coverpage.md';
  }

  /// 把大纲里的链接规范成仓库根相对路径；外部链接/越界/非文档返回 null。
  ///
  /// [existing] 供 docsify `#/path` 路由链接对照真实文件（原始路径或
  /// 宽松解码后）解析；为空时按 `path.md` 兜底。
  static String? normalizeChapterPath(
    String href, {
    required String basePath,
    Set<String> existing = const {},
    DocsifyConfig? docsify,
    String? docsifyBasePath,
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
      route = decodeUriPathLenient(route);
      if (docsify != null) route = docsify.resolveAlias(route);
      final ext = docsify?.ext ?? 'md';
      final candidates = route.isEmpty
          ? ['README.$ext', 'index.$ext', 'README.md', 'index.md']
          : _looksLikeDocFile(route)
          ? [route]
          : [
              '$route.$ext',
              '$route/README.$ext',
              '$route/index.$ext',
              if (ext != 'md') '$route.md',
              if (ext != 'md') '$route/README.md',
              if (ext != 'md') '$route/index.md',
            ];
      final routeBase = docsifyBasePath ?? basePath;
      for (final candidate in candidates) {
        final resolved = _normalizeDocHref(
          candidate,
          basePath: routeBase,
          existing: existing,
          docsify: docsify,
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
      if (docsify != null) {
        // docsify 的前导 `/` 相对 basePath（内容根），不是仓库根。
        final base = normalizeRoot(docsifyBasePath ?? basePath);
        if (base.isNotEmpty) segments.addAll(base.split('/'));
      }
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
    DocsifyConfig? docsify,
  }) {
    final path = normalizeChapterPath(
      candidate,
      basePath: basePath,
      docsify: docsify,
    );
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
