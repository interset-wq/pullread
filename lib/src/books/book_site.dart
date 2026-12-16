import 'book.dart';

/// Pages 模式里的一个页面：章节或书首页。
///
/// [route] 是书根相对、去掉 Markdown 扩展名后的路由（`#/route`），
/// 首页固定为空字符串；[path] 始终是仓库根相对的真实文件路径。
class BookPage {
  const BookPage({
    required this.path,
    required this.title,
    required this.route,
    this.depth = 0,
    this.number,
    this.isHome = false,
  });

  final String path;
  final String title;
  final String route;
  final int depth;

  /// 目录编号（1、1.1…）；未开启编号或首页时为 null。
  final String? number;
  final bool isHome;

  Map<String, Object?> toJson() => {
    'path': path,
    'title': title,
    'route': route,
    'depth': depth,
    if (number != null) 'number': number,
    'isHome': isHome,
  };

  @override
  String toString() => 'BookPage($path, route: "$route", home: $isHome)';
}

/// 一本书在 Pages 模式下的站点结构。
///
/// 章节顺序完全沿用 [BookOutline]（用户书单 > 显式清单 > SUMMARY.md >
/// _sidebar.md > 目录推断）；书根下存在 `README.md` / `readme.md` /
/// `index.md` 时额外作为首页，即使它没有被写进 `_sidebar.md`。
class BookSite {
  BookSite._({
    required this.rootPath,
    required this.title,
    required this.pages,
    required this.homePath,
    required this.numbering,
    required this.initialPath,
  });

  factory BookSite.fromOutline({
    required BookOutline outline,
    String? homePath,
    bool numbering = false,
    String? initialPath,
  }) {
    final root = outline.rootPath;
    // 首页文件作为站点门面不占目录编号，后续章节仍从 1 开始。
    final numberByPath = <String, String>{};
    if (numbering) {
      final numbered = [
        for (final chapter in outline.chapters)
          if (chapter.path != homePath) chapter,
      ];
      final numbers = computeChapterNumbers([
        for (final chapter in numbered) chapter.depth,
      ]);
      for (var i = 0; i < numbered.length && i < numbers.length; i++) {
        numberByPath[numbered[i].path] = numbers[i];
      }
    }
    final pages = <BookPage>[];
    final usedRoutes = <String>{};

    String baseRoute(String path) {
      if (homePath != null && path == homePath) return '';
      var relative = path.replaceAll('\\', '/');
      if (root.isNotEmpty && relative.startsWith('$root/')) {
        relative = relative.substring(root.length + 1);
      }
      relative = relative.replaceFirst(RegExp(r'^/+'), '');
      return _stripMarkdownExtension(relative);
    }

    String uniqueRoute(String path) {
      final base = baseRoute(path);
      if (base.isEmpty) return '';
      if (!usedRoutes.contains(base)) return base;
      var suffix = 2;
      var candidate = '$base-$suffix';
      while (usedRoutes.contains(candidate)) {
        suffix += 1;
        candidate = '$base-$suffix';
      }
      return candidate;
    }

    final homeInChapters =
        homePath != null &&
        outline.chapters.any((chapter) => chapter.path == homePath);
    if (homePath != null && !homeInChapters) {
      pages.add(BookPage(path: homePath, title: '首页', route: '', isHome: true));
      usedRoutes.add('');
    }

    for (var i = 0; i < outline.chapters.length; i++) {
      final chapter = outline.chapters[i];
      final route = uniqueRoute(chapter.path);
      usedRoutes.add(route);
      pages.add(
        BookPage(
          path: chapter.path,
          title: chapter.title,
          route: route,
          depth: chapter.depth,
          number: chapter.path == homePath ? null : numberByPath[chapter.path],
          isHome: chapter.path == homePath,
        ),
      );
    }

    final initial = _resolveInitialPath(pages, initialPath);
    return BookSite._(
      rootPath: root,
      title: outline.title,
      pages: List<BookPage>.unmodifiable(pages),
      homePath: homePath,
      numbering: numbering,
      initialPath: initial,
    );
  }

  final String rootPath;
  final String title;
  final List<BookPage> pages;

  /// 书根下的首页文件；没有首页时为 null。
  final String? homePath;
  final bool numbering;

  /// 打开站点时定位的页面路径。
  final String initialPath;

  bool get isEmpty => pages.isEmpty;

  /// 在书根下寻找 Docsify 约定的首页文件（`README.md` → `readme.md` →
  /// `index.md`），只接受 [existingPaths] 中真实存在的 Markdown 文件。
  static String? findHomePath(String rootPath, Iterable<String> existingPaths) {
    var root = rootPath.replaceAll('\\', '/');
    while (root.startsWith('/')) {
      root = root.substring(1);
    }
    while (root.endsWith('/')) {
      root = root.substring(0, root.length - 1);
    }
    final existing = {
      for (final path in existingPaths) path.replaceAll('\\', '/'),
    };
    for (final name in const ['README.md', 'readme.md', 'index.md']) {
      final path = root.isEmpty ? name : '$root/$name';
      if (existing.contains(path)) return path;
    }
    return null;
  }

  BookPage get initialPage {
    final page = pageForPath(initialPath);
    if (page != null) return page;
    if (pages.isEmpty) {
      throw StateError('书单没有可读页面');
    }
    return pages.first;
  }

  BookPage? pageForPath(String path) {
    final normalized = _normalizePath(path);
    for (final page in pages) {
      if (page.path == normalized) return page;
    }
    return null;
  }

  BookPage? pageForRoute(String route) {
    final normalized = _normalizeRoute(route);
    if (normalized.isEmpty) {
      for (final page in pages) {
        if (page.route.isEmpty) return page;
      }
      return pages.isEmpty ? null : pages.first;
    }
    BookPage? match(String candidate) {
      for (final page in pages) {
        if (page.route == candidate) return page;
      }
      return null;
    }

    final exact = match(normalized);
    if (exact != null) return exact;
    final stripped = _stripMarkdownExtension(normalized);
    if (stripped != normalized) {
      final page = match(stripped);
      if (page != null) return page;
    }
    final lower = stripped.toLowerCase();
    if (lower == 'readme' || lower == 'index') {
      for (final page in pages) {
        if (page.route.isEmpty) return page;
      }
    }
    for (final page in pages) {
      if (page.route.toLowerCase() == lower) return page;
    }
    return null;
  }

  static String _resolveInitialPath(List<BookPage> pages, String? requested) {
    if (requested != null) {
      final normalized = _normalizePath(requested);
      for (final page in pages) {
        if (page.path == normalized) return page.path;
      }
    }
    for (final page in pages) {
      if (page.isHome) return page.path;
    }
    return pages.isEmpty ? '' : pages.first.path;
  }

  static String _stripMarkdownExtension(String path) {
    final lower = path.toLowerCase();
    for (final extension in const ['.markdown', '.mdx', '.md']) {
      if (lower.endsWith(extension)) {
        return path.substring(0, path.length - extension.length);
      }
    }
    return path;
  }

  static String _normalizePath(String path) {
    final segments = <String>[];
    for (final part in path.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (segments.isNotEmpty) segments.removeLast();
        continue;
      }
      segments.add(part);
    }
    return segments.join('/');
  }

  static String _normalizeRoute(String route) {
    var normalized = route.replaceAll('\\', '/');
    while (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return _normalizePath(normalized);
  }
}
