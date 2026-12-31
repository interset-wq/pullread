import '../utils/uri_text.dart';
import '../i18n/app_strings.dart';
import 'book.dart';
import 'docsify_config.dart';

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
    this.content,
  });

  final String path;
  final String title;
  final String route;
  final int depth;

  /// 目录编号（1、1.1…）；未开启编号或首页时为 null。
  final String? number;
  final bool isHome;

  /// Inline Markdown for AI-generated virtual chapters; null for repo files.
  final String? content;

  bool get isGenerated => content != null;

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
    required this.contentBasePath,
    required this.aliases,
    required this.strings,
    this.homepageRoute,
    this.author = '',
    this.description = '',
    this.coverPath,
  });

  factory BookSite.fromOutline({
    required BookOutline outline,
    String? homePath,
    bool numbering = false,
    String? initialPath,
    AppStrings strings = AppStrings.en,
  }) {
    final root = outline.rootPath;
    final docsify = outline.docsify;
    final contentBase = docsify == null
        ? root
        : _docsifyContentBase(root, docsify);
    final resolvedHomePath = outline.homepagePath ?? homePath;
    final routeRoot = contentBase;
    // 首页文件作为站点门面不占目录编号，后续章节仍从 1 开始。
    final numberByPath = <String, String>{};
    if (numbering) {
      final numbered = [
        for (final chapter in outline.chapters)
          if (chapter.path != resolvedHomePath) chapter,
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
      if (resolvedHomePath != null && path == resolvedHomePath) return '';
      var relative = path.replaceAll('\\', '/');
      if (routeRoot.isNotEmpty && relative.startsWith('$routeRoot/')) {
        relative = relative.substring(routeRoot.length + 1);
      } else if (root.isNotEmpty && relative.startsWith('$root/')) {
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
        resolvedHomePath != null &&
        outline.chapters.any((chapter) => chapter.path == resolvedHomePath);
    if (resolvedHomePath != null && !homeInChapters) {
      pages.add(
        BookPage(
          path: resolvedHomePath,
          title: strings('books.homeTitle'),
          route: '',
          isHome: true,
        ),
      );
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
          number: chapter.path == resolvedHomePath
              ? null
              : numberByPath[chapter.path],
          isHome: chapter.path == resolvedHomePath,
          content: chapter.content,
        ),
      );
    }

    final initial = _resolveInitialPath(pages, initialPath);
    String? homepageRoute;
    if (resolvedHomePath != null) {
      for (final page in pages) {
        if (page.path == resolvedHomePath) {
          homepageRoute = page.route;
          break;
        }
      }
    }
    return BookSite._(
      rootPath: root,
      title: outline.title,
      pages: List<BookPage>.unmodifiable(pages),
      homePath: resolvedHomePath,
      numbering: numbering,
      initialPath: initial,
      contentBasePath: contentBase,
      aliases: docsify?.alias ?? const {},
      strings: strings,
      homepageRoute: homepageRoute,
      author: outline.author,
      description: outline.description,
      coverPath: outline.coverPath,
    );
  }

  final String rootPath;
  final String title;
  final List<BookPage> pages;

  /// Optional book metadata used by the title page of exported books.
  final String author;
  final String description;
  final String? coverPath;

  /// 书根下的首页文件；没有首页时为 null。
  final String? homePath;
  final bool numbering;

  /// 打开站点时定位的页面路径。
  final String initialPath;

  /// 内容资源根（通常是书根；docsify `basePath` 时为其内容目录）。
  final String contentBasePath;

  /// docsify alias 路由映射（alias 的 key → value 均为 docsify 路由）。
  final Map<String, String> aliases;

  /// Localization bundle captured for fallback labels during construction.
  final AppStrings strings;

  /// homepage 对应的实际路由（可能不是 ''）。
  final String? homepageRoute;

  /// Number of pages in the book (including an optional home page).
  int get pageCount => pages.length;

  /// Path of the page that represents the book's home context for back
  /// navigation: the home page when present, otherwise the first chapter.
  String get homeTargetPath {
    for (final page in pages) {
      if (page.isHome) return page.path;
    }
    return pages.isEmpty ? '' : pages.first.path;
  }

  /// Overall reading progress in `0..1` for [index] and a scroll fraction
  /// within that chapter. Out-of-range indexes are clamped so a stale state
  /// can never produce NaN or a negative progress bar.
  double overallProgress(int index, {double chapterFraction = 0}) {
    final count = pages.length;
    if (count == 0) return 0;
    final safeIndex = index.clamp(0, count - 1);
    final safeFraction = chapterFraction.isFinite
        ? chapterFraction.clamp(0.0, 1.0)
        : 0.0;
    return ((safeIndex + safeFraction) / count).clamp(0.0, 1.0).toDouble();
  }

  /// Overall reading progress for [path] (clamped to the first page when the
  /// path is no longer in the book, e.g. after a pull deleted a chapter).
  double progressAtPath(String path, {double chapterFraction = 0}) {
    final normalized = path.replaceAll('\\', '/');
    final index = pages.indexWhere((page) => page.path == normalized);
    return overallProgress(
      index < 0 ? 0 : index,
      chapterFraction: chapterFraction,
    );
  }

  /// 对路由应用 docsify alias 后返回规范化路由。
  String aliasRoute(String route) {
    final normalized = _normalizeRoute(decodeUriPathLenient(route));
    if (aliases.isEmpty) return normalized;
    final probe = normalized.isEmpty ? '/' : '/$normalized';
    String? hit;
    if (aliases.containsKey(probe)) {
      hit = aliases[probe];
    } else if (aliases.containsKey(normalized)) {
      hit = aliases[normalized];
    } else {
      for (final entry in aliases.entries) {
        final key = entry.key;
        if (!key.contains('*')) continue;
        final regex = RegExp(
          '^${RegExp.escape(key).replaceAll(r'\*', '(.*)')}\$',
        );
        final match =
            regex.firstMatch('/$normalized') ?? regex.firstMatch(normalized);
        if (match == null) continue;
        var value = entry.value;
        for (var i = 1; i <= match.groupCount; i++) {
          value = value.replaceAll('\$$i', match.group(i) ?? '');
        }
        hit = value;
        break;
      }
    }
    if (hit == null) return normalized;
    return _normalizeRoute(decodeUriPathLenient(hit));
  }

  static String _docsifyContentBase(String root, DocsifyConfig docsify) {
    var base = docsify.basePath.trim();
    if (base.isEmpty || base == '.' || base == '/') return root;
    base = base.split('#').first.split('?').first.replaceAll('\\', '/');
    while (base.startsWith('/')) {
      base = base.substring(1);
    }
    base = _normalizePath(base);
    if (base.isEmpty) return root;
    if (root.isEmpty) return base;
    if (base == root || base.startsWith('$root/')) return base;
    return _normalizePath('$root/$base');
  }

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
      throw StateError(strings('books.noReadablePages'));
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
    final aliased = aliasRoute(route);
    final normalized = aliased;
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
    // 自定义 docsify homepage 会占住空路由 `#/`；它原本的路径路由
    // （例如 `guide/welcome`）仍应解析到同一个页面。
    for (final page in pages) {
      final derived = _routeFromPath(page.path);
      if (derived == null) continue;
      if (derived.toLowerCase() == lower) return page;
    }
    return null;
  }

  /// 页面路径相对内容根、去掉 Markdown 扩展名后的规范路由。
  String? _routeFromPath(String path) {
    var relative = path.replaceAll('\\', '/');
    if (contentBasePath.isNotEmpty &&
        relative.startsWith('$contentBasePath/')) {
      relative = relative.substring(contentBasePath.length + 1);
    } else if (rootPath.isNotEmpty && relative.startsWith('$rootPath/')) {
      relative = relative.substring(rootPath.length + 1);
    }
    relative = relative.replaceFirst(RegExp(r'^/+'), '');
    if (relative.isEmpty) return null;
    return _stripMarkdownExtension(relative);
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
