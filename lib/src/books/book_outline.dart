import 'dart:convert';
import 'dart:io';

import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';
import '../utils/uri_text.dart';
import 'book.dart';
import 'book_formats.dart';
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
    List<NoteFile> files, {
    AppStrings strings = AppStrings.en,
  }) {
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
      // 按真实文件过滤：pull 删文件 / 缓存过期 / 转义不一致都不再进入阅读；
      // AI 生成的虚拟章节自带 `.meta` 内容，不需要真实文件。
      final chapters = <BookChapter>[];
      final seen = <String>{};
      for (final chapter in userBook.chapters) {
        final path = chapter.isGenerated
            ? _normalizeVirtualPath(chapter.path)
            : resolvePath(chapter.path);
        if (path == null || !seen.add(path)) continue;
        chapters.add(
          BookChapter(
            title: chapter.title,
            path: path,
            depth: chapter.depth,
            content: chapter.content,
          ),
        );
      }
      // 即使章节全缺失也保留用户书单本身：否则会静默回退到自动推断，
      // 打开后显示成另一本书。UI 用空目录提示用户去编辑/重新扫描。
      return BookOutline(
        rootPath: root,
        title: userBook.title,
        description: userBook.description,
        chapters: chapters,
        source: BookOutlineSource.user,
      );
    }
    final manifest = _readFile(repoRoot, root, manifestFileName);
    if (manifest != null) {
      final outline = parseManifest(
        manifest,
        rootPath: root,
        titleFallback: _fallbackTitle(repoRoot, root, strings),
      );
      if (outline != null) return outline;
    }

    final docsify = readDocsify(repoRoot, root);
    final config = BookFormats.read(
      repoRoot,
      root,
      hasDocsify: docsify != null,
    );
    final contentBase = docsify != null
        ? docsifyContentRoot(repoRoot, root, docsify)
        : config != null
        ? normalizeRoot(config.contentRoot)
        : root;
    final special = _specialDocPaths(contentBase, root, docsify);
    final metadata = _readBookMetadata(
      repoRoot,
      root,
      contentBase,
      files,
      docsify: docsify,
      existing: existing,
    );
    final configCover = config == null || config.coverRaw.trim().isEmpty
        ? null
        : _resolveDeclaredCover(
            config.coverRaw,
            basePath: contentBase,
            existing: existing,
          );
    final coverPath = configCover ?? metadata.coverPath;
    final author = config != null && config.author.trim().isNotEmpty
        ? config.author.trim()
        : metadata.author;
    final description = config != null && config.description.trim().isNotEmpty
        ? config.description.trim()
        : metadata.description;

    String resolveTitle({String? preferred}) {
      final configTitle = config?.title.trim() ?? '';
      if (configTitle.isNotEmpty) return configTitle;
      final docsifyName = docsify?.name?.trim() ?? '';
      if (docsifyName.isNotEmpty) return docsifyName;
      final preferredTitle = preferred?.trim() ?? '';
      if (preferredTitle.isNotEmpty) return preferredTitle;
      if (metadata.title.isNotEmpty) return metadata.title;
      return _fallbackTitle(repoRoot, root, strings);
    }

    // docsify repos may keep index.html in a nested directory (docs/index.html)
    // and SUMMARY.md may live in the content root. Check both.
    final summaryDirs = <String>{root, contentBase};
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
        final format = docsify != null
            ? BookFormat.docsify
            : config?.format ?? BookFormat.gitbook;
        final homepage = docsify == null
            ? null
            : resolveDocsifyHomepage(repoRoot, contentBase, docsify, existing);
        return BookOutline(
          rootPath: root,
          title: resolveTitle(preferred: _headingTitle(summary)),
          chapters: _ensureHomepageFirst(chapters, homepage, strings),
          source: BookOutlineSource.summary,
          author: author,
          description: description,
          coverPath: coverPath,
          format: format,
          docsify: docsify,
          homepagePath: homepage,
        );
      }
    }

    if (config != null && config.nav.isNotEmpty) {
      final chapters = _parseConfigNav(
        config,
        contentBase: contentBase,
        existing: existing,
        excludePaths: special,
      );
      if (chapters.isNotEmpty) {
        return BookOutline(
          rootPath: root,
          title: resolveTitle(),
          chapters: chapters,
          source: BookOutlineSource.config,
          author: author,
          description: description,
          coverPath: coverPath,
          format: config.format,
        );
      }
    }

    // Docsify defaults to `_sidebar.md`; `$docsify.loadSidebar` may point at a
    // custom file. Custom files only apply when the default is absent/empty.
    final sidebarNames = <String>[
      if (docsify != null) docsify.sidebarFile,
      sidebarFileName,
      if (docsify != null && docsify.sidebarFile != sidebarFileName)
        docsify.sidebarFile,
    ];
    final seenNames = <String>{};
    for (final name in sidebarNames) {
      if (!seenNames.add(name)) continue;
      final dirs = <String>[contentBase, root];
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
        final withHome = _ensureHomepageFirst(chapters, homepage, strings);
        return BookOutline(
          rootPath: root,
          title: resolveTitle(preferred: _headingTitle(sidebar)),
          chapters: withHome,
          source: BookOutlineSource.sidebar,
          author: author,
          description: description,
          coverPath: coverPath,
          format: docsify != null ? BookFormat.docsify : config?.format,
          docsify: docsify,
          homepagePath: homepage,
        );
      }
    }

    // Heuristic books: a README/index that links to ordered chapter files.
    final linked = _readLinkedChapters(
      repoRoot,
      contentBase,
      files,
      existing,
      docsify: docsify,
      docsifyBasePath: docsify == null ? null : contentBase,
      excludePaths: special,
      fallbackRoot: root,
    );
    final linkedThreshold = root.isEmpty ? 3 : 2;
    if (linked.length >= linkedThreshold &&
        _hasOrderedChapterLinks(linked, contentBase)) {
      final homepage = docsify == null
          ? null
          : resolveDocsifyHomepage(repoRoot, contentBase, docsify, existing);
      return BookOutline(
        rootPath: root,
        title: resolveTitle(),
        chapters: _ensureHomepageFirst(linked, homepage, strings),
        source: BookOutlineSource.inferred,
        author: author,
        description: description,
        coverPath: coverPath,
        format: docsify != null
            ? BookFormat.docsify
            : config?.format ?? BookFormat.markdown,
        docsify: docsify,
        homepagePath: homepage,
      );
    }

    final inferred = infer(repoRoot, contentBase, files, strings: strings);
    if (inferred.isEmpty) return null;
    final homepage = docsify == null
        ? null
        : resolveDocsifyHomepage(repoRoot, contentBase, docsify, existing);
    final withHome = _ensureHomepageFirst(inferred.chapters, homepage, strings);
    return BookOutline(
      rootPath: root,
      title: resolveTitle(),
      chapters: withHome,
      source: inferred.source,
      author: author,
      description: description,
      coverPath: coverPath,
      format: docsify != null
          ? BookFormat.docsify
          : config?.format ?? BookFormat.inferred,
      docsify: docsify,
      homepagePath: homepage,
    );
  }

  /// Normalizes a virtual generated-chapter path stored in `.meta`.
  ///
  /// Generated chapters live outside repository content, so only clean,
  /// relative POSIX paths are accepted; traversal segments are rejected.
  static String? _normalizeVirtualPath(String raw) {
    final segments = <String>[];
    for (final part in raw.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') return null;
      segments.add(part);
    }
    return segments.isEmpty ? null : segments.join('/');
  }

  static List<BookChapter> _parseConfigNav(
    BookConfigInfo config, {
    required String contentBase,
    required Set<String> existing,
    required Set<String> excludePaths,
  }) {
    final chapters = <BookChapter>[];
    final seen = <String>{};
    for (final entry in config.nav) {
      var href = entry.path.trim();
      while (href.startsWith('/')) {
        href = href.substring(1);
      }
      final path = normalizeChapterPath(
        href,
        basePath: contentBase,
        existing: existing,
      );
      if (path == null || !seen.add(path)) continue;
      if (excludePaths.contains(path) || _isSpecialDocName(path)) continue;
      final title = entry.title.trim().isEmpty
          ? _fileNameTitle(path.split('/').last)
          : _cleanTitle(entry.title);
      chapters.add(BookChapter(title: title, path: path, depth: entry.depth));
    }
    return chapters;
  }

  static _BookMetadata _readBookMetadata(
    String repoRoot,
    String root,
    String contentBase,
    List<NoteFile> files, {
    required DocsifyConfig? docsify,
    required Set<String> existing,
  }) {
    var title = '';
    var author = '';
    var description = '';
    String? coverPath;
    final dirs = <String>[contentBase, if (root != contentBase) root];
    var readReadme = false;
    for (final dir in dirs) {
      for (final name in const ['README.md', 'readme.md', 'index.md']) {
        final text = _readFile(repoRoot, dir, name);
        if (text == null) continue;
        final fm = FrontMatter.parse(text);
        if (title.isEmpty) title = fm.title ?? _headingTitle(fm.body) ?? '';
        if (author.isEmpty) author = fm.author ?? '';
        if (description.isEmpty) description = fm.description ?? '';
        final cover = fm.cover;
        if (coverPath == null && cover != null && cover.isNotEmpty) {
          coverPath = _resolveDeclaredCover(
            cover,
            basePath: dir,
            existing: existing,
          );
        }
        readReadme = true;
        break;
      }
      if (readReadme && coverPath != null) break;
    }

    if (coverPath == null && docsify != null) {
      final coverName =
          docsify.coverpageFile ?? (docsify.coverpage ? '_coverpage.md' : null);
      if (coverName != null) {
        for (final dir in dirs) {
          final resolved = _resolveSidebarFile(repoRoot, dir, coverName);
          if (resolved == null) continue;
          final text = _readTextFile(resolved.file);
          if (text == null) continue;
          coverPath = _coverFromMarkdown(text, resolved.dir, existing);
          if (coverPath != null) break;
        }
      }
    }
    coverPath ??= _findShippedCover(files, root, contentBase);
    return _BookMetadata(
      title: title,
      author: author,
      description: description,
      coverPath: coverPath,
    );
  }

  static String? _coverFromMarkdown(
    String text,
    String baseDir,
    Set<String> existing,
  ) {
    final markdown = RegExp(r'!\[[^\]]*\]\(\s*([^)\s]+)')
        .firstMatch(text)
        ?.group(1);
    final html = RegExp(
      r'''<img[^>]+src=["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(text)?.group(1);
    final raw = markdown ?? html;
    if (raw == null) return null;
    return _resolveDeclaredCover(raw, basePath: baseDir, existing: existing);
  }

  static String? _resolveDeclaredCover(
    String raw, {
    required String basePath,
    required Set<String> existing,
  }) {
    final path = resolveRepoRelativePath(raw, basePath: basePath);
    if (path == null) return null;
    if (existing.isEmpty || existing.contains(path)) return path;
    final decoded = decodeUriPathLenient(path);
    return existing.contains(decoded) ? decoded : null;
  }

  static String? _findShippedCover(
    List<NoteFile> files,
    String root,
    String contentBase,
  ) {
    final prefix = root.isEmpty ? '' : '$root/';
    final candidates = <String>[];
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      if (prefix.isNotEmpty && !path.startsWith(prefix)) continue;
      if (isIgnoredBookPath(path)) continue;
      final lower = path.toLowerCase();
      if (!(lower.endsWith('.png') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.webp') ||
          lower.endsWith('.svg'))) {
        continue;
      }
      final name = lower.split('/').last;
      final dot = name.lastIndexOf('.');
      final base = dot > 0 ? name.substring(0, dot) : name;
      if (base != 'cover' &&
          base != 'book-cover' &&
          base != 'book_cover' &&
          base != 'bookcover') {
        continue;
      }
      candidates.add(path);
    }
    if (candidates.isEmpty) return null;
    int depth(String path) => path.split('/').length;
    int distance(String path) {
      if (contentBase.isNotEmpty && path.startsWith('$contentBase/')) {
        return depth(path.substring(contentBase.length + 1));
      }
      return depth(path);
    }

    candidates.sort((a, b) {
      final byDistance = distance(a).compareTo(distance(b));
      if (byDistance != 0) return byDistance;
      return compareNatural(a, b);
    });
    return candidates.first;
  }

  static List<BookChapter> _readLinkedChapters(
    String repoRoot,
    String contentBase,
    List<NoteFile> files,
    Set<String> existing, {
    DocsifyConfig? docsify,
    String? docsifyBasePath,
    Set<String> excludePaths = const {},
    String fallbackRoot = '',
  }) {
    String? readmeDir;
    String? readmePath;
    String? source;
    final dirs = <String>[
      contentBase,
      if (fallbackRoot != contentBase) fallbackRoot,
    ];
    for (final dir in dirs) {
      for (final name in const ['README.md', 'readme.md', 'index.md']) {
        final text = _readFile(repoRoot, dir, name);
        if (text == null) continue;
        readmeDir = dir;
        readmePath = dir.isEmpty ? name : '$dir/$name';
        source = text;
        break;
      }
      if (source != null) break;
    }
    if (source == null) return const [];
    final chapters = <BookChapter>[];
    final seen = <String>{};
    final pattern = RegExp(
      r'''(!?)\[([^\]]*)\]\(\s*([^)\s]+)(?:\s+["'][^"']*["'])?\s*\)''',
    );
    for (final match in pattern.allMatches(source)) {
      if (match.group(1) == '!') continue;
      final href = match.group(3) ?? '';
      if (href.isEmpty) continue;
      final path = normalizeChapterPath(
        href,
        basePath: readmeDir ?? '',
        existing: existing,
        docsify: docsify,
        docsifyBasePath: docsifyBasePath,
      );
      if (path == null || path == readmePath || !seen.add(path)) continue;
      if (excludePaths.contains(path) || _isSpecialDocName(path)) continue;
      final label = _cleanTitle(match.group(2) ?? '');
      chapters.add(
        BookChapter(
          title: label.isEmpty ? _fileNameTitle(path.split('/').last) : label,
          path: path,
        ),
      );
    }
    return chapters;
  }

  static bool _isOrderedChapterName(String name) =>
      RegExp(r'^\d+[._\-\s]+').hasMatch(name) ||
      RegExp(r'^chapter[\s_-]*\d+', caseSensitive: false).hasMatch(name);

  /// README-linked outlines only count as books when most chapter links use
  /// ordered names (for example `01-intro.md` / `chapter-2.md`). This avoids
  /// treating ordinary project READMEs that link to CONTRIBUTING or docs pages
  /// as ebooks.
  static bool _hasOrderedChapterLinks(
    List<BookChapter> chapters,
    String baseDir,
  ) {
    var ordered = 0;
    for (final chapter in chapters) {
      final relative =
          baseDir.isNotEmpty && chapter.path.startsWith('$baseDir/')
          ? chapter.path.substring(baseDir.length + 1)
          : chapter.path;
      if (_isOrderedChapterName(relative.split('/').last)) ordered += 1;
    }
    return ordered >= 2;
  }

  static bool _isStructuredInferred(BookOutline outline) {
    if (outline.chapters.length < 3) return false;
    final prefix = outline.rootPath.isEmpty ? '' : '${outline.rootPath}/';
    var nested = false;
    var ordered = 0;
    for (final chapter in outline.chapters) {
      final relative = prefix.isNotEmpty && chapter.path.startsWith(prefix)
          ? chapter.path.substring(prefix.length)
          : chapter.path;
      if (relative.contains('/')) nested = true;
      final name = relative.split('/').last;
      if (_isOrderedChapterName(name)) ordered += 1;
    }
    return nested || ordered >= 2;
  }

  static List<BookChapter> _ensureHomepageFirst(
    List<BookChapter> chapters,
    String? homepage,
    AppStrings strings,
  ) {
    if (homepage == null) return chapters;
    final index = chapters.indexWhere((chapter) => chapter.path == homepage);
    if (index < 0) {
      return [
        BookChapter(
          title: strings('books.homeTitle'),
          path: homepage,
          depth: 0,
        ),
        ...chapters,
      ];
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
    List<NoteFile> files, {
    AppStrings strings = AppStrings.en,
  }) {
    final root = normalizeRoot(rootPath);
    final prefix = root.isEmpty ? '' : '$root/';
    final docs = <NoteFile>[];
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      if (!path.startsWith(prefix)) continue;
      if (!isBookDocument(path)) continue;
      if (isIgnoredBookPath(path)) continue;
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
      title: _fallbackTitle(repoRoot, root, strings),
      chapters: chapters,
      source: BookOutlineSource.inferred,
      format: BookFormat.inferred,
    );
  }

  /// Discovers every switchable book root, including detected candidates and
  /// user-created books.
  static List<BookRoot> discover(String repoRoot, List<NoteFile> files) {
    final existing = <String>{
      for (final file in files) file.relativePath.replaceAll('\\', '/'),
    };
    final candidates = <String>{};
    // User-created books always stay visible, even without any book files.
    for (final userBook in UserBookStore.read(repoRoot)) {
      candidates.add(normalizeRoot(userBook.rootPath));
    }
    candidates.addAll(BookFormats.markerRoots(existing));

    // Docsify sites may live at the repo root or in nested directories.
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      if (!path.toLowerCase().endsWith('index.html')) continue;
      if (isIgnoredBookPath(path)) continue;
      final slash = path.lastIndexOf('/');
      final dir = slash <= 0 ? '' : path.substring(0, slash);
      if (readDocsify(repoRoot, dir) != null) candidates.add(dir);
    }

    // Heuristic roots: explicit chapter/book directories with structured docs.
    // Generic `docs/` and `doc/` folders are intentionally excluded: almost
    // every repository keeps developer documentation there.
    final counts = <String, int>{};
    final orderedCounts = <String, int>{};
    final nestedDirs = <String>{};
    final readmeDirs = <String>{};
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      if (!isBookDocument(path) || isIgnoredBookPath(path)) continue;
      final lower = path.toLowerCase();
      final name = lower.split('/').last;
      if (name == manifestFileName.toLowerCase() ||
          name == summaryFileName.toLowerCase() ||
          _isSpecialDocName(path)) {
        continue;
      }
      final parts = path.split('/');
      final parent = parts.length <= 1
          ? ''
          : parts.sublist(0, parts.length - 1).join('/');
      if (name == 'readme.md' || name == 'index.md') readmeDirs.add(parent);
      final ordered = _isOrderedChapterName(parts.last);
      for (var i = 1; i < parts.length; i++) {
        final dir = parts.sublist(0, i).join('/');
        counts[dir] = (counts[dir] ?? 0) + 1;
        if (ordered) {
          orderedCounts[dir] = (orderedCounts[dir] ?? 0) + 1;
        }
        if (i < parts.length - 1) nestedDirs.add(dir);
      }
    }
    const docDirNames = {'book', 'books', 'chapters', 'chapter'};
    for (final entry in counts.entries) {
      final dir = entry.key;
      if (entry.value < 3) continue;
      final base = dir.split('/').last.toLowerCase();
      if (!docDirNames.contains(base)) continue;
      if ((orderedCounts[dir] ?? 0) < 2 && !nestedDirs.contains(dir)) continue;
      candidates.add(dir);
    }
    // README/index files seed a candidate only when they link to ordered
    // chapter files. Ordinary project READMEs linking CONTRIBUTING, SECURITY or
    // other root docs must not turn the repository into a book.
    for (final dir in readmeDirs) {
      if (dir.split('/').length > 3) continue;
      final linked = _readLinkedChapters(
        repoRoot,
        dir,
        files,
        existing,
        fallbackRoot: dir,
      );
      final threshold = dir.isEmpty ? 3 : 2;
      if (linked.length < threshold) continue;
      if (!_hasOrderedChapterLinks(linked, dir)) continue;
      candidates.add(dir);
    }
    // Hidden VuePress/VitePress config directories are skipped by NoteScanner;
    // probe the ancestor directories of Markdown files for them.
    for (final dir in <String>{'', ...counts.keys}) {
      if (BookFormats.hasVuePressConfig(repoRoot, dir)) candidates.add(dir);
      // `.pullread-book.json` starts with a dot and is hidden by NoteScanner;
      // probe it explicitly so manifests remain discoverable.
      if (_readFile(repoRoot, dir, manifestFileName) != null) {
        candidates.add(dir);
      }
    }

    final found = <({BookRoot root, BookOutline outline})>[];
    for (final root in candidates) {
      if (isIgnoredBookPath(root)) continue;
      final outline = read(repoRoot, root, files);
      if (outline == null || outline.isEmpty) continue;
      if (!_isBookLikeCandidate(outline)) continue;
      found.add((
        outline: outline,
        root: BookRoot(
          path: outline.rootPath,
          title: outline.title,
          source: outline.source,
          chapterCount: outline.chapters.length,
          format: outline.format,
          author: outline.author,
          description: outline.description,
          coverPath: outline.coverPath,
        ),
      ));
    }

    // Drop inferred entries whose chapters are already covered by a stronger
    // book root (a detected format, explicit chapter list, or README-linked
    // book). This removes both ancestor duplicates and nested folder copies.
    bool isStrong(({BookRoot root, BookOutline outline}) entry) =>
        entry.root.source != BookOutlineSource.inferred ||
        (entry.root.format != null && entry.root.format != BookFormat.inferred);
    bool covers(
      ({BookRoot root, BookOutline outline}) other,
      BookChapter chapter,
    ) {
      final otherPath = other.root.path;
      if (otherPath.isNotEmpty) {
        return chapter.path == otherPath ||
            chapter.path.startsWith('$otherPath/');
      }
      return other.outline.chapters.any((c) => c.path == chapter.path);
    }

    final strong = found.where(isStrong).toList();
    bool explicitOwner(({BookRoot root, BookOutline outline}) entry) {
      if (entry.root.source == BookOutlineSource.user) return true;
      final format = entry.root.format;
      return format == BookFormat.docsify ||
          format == BookFormat.gitbook ||
          format == BookFormat.mdbook ||
          format == BookFormat.mkdocs ||
          format == BookFormat.docusaurus ||
          format == BookFormat.vuepress ||
          format == BookFormat.vitepress ||
          format == BookFormat.manifest;
    }

    found.removeWhere((entry) {
      if (entry.root.source != BookOutlineSource.inferred) return false;
      final rootPath = entry.root.path;
      final ancestors = strong.where((other) {
        if (other.root.path == rootPath) return false;
        if (!explicitOwner(other)) return false;
        final otherPath = other.root.path;
        return otherPath.isEmpty || rootPath.startsWith('$otherPath/');
      });
      if (ancestors.isNotEmpty) return true;
      final candidates = strong.where((other) => other.root.path != rootPath);
      if (candidates.isEmpty) return false;
      return entry.outline.chapters.every(
        (chapter) => candidates.any((other) => covers(other, chapter)),
      );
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

  static bool _isBookLikeCandidate(BookOutline outline) {
    if (outline.source != BookOutlineSource.inferred) return true;
    if (outline.format == BookFormat.markdown) {
      return outline.chapters.length >= (outline.rootPath.isEmpty ? 3 : 2);
    }
    if (outline.format != null && outline.format != BookFormat.inferred) {
      return true;
    }
    return _isStructuredInferred(outline);
  }

  /// Reads the cached roots from `.meta`; returns an empty list when missing.
  /// Used only as an immediate initial value; live discovery overwrites it.
  static List<BookRoot> readCachedRoots(String repoRoot) {
    final cached = RepoMeta.readBookRootsCache(repoRoot);
    if (cached == null) return const [];
    return [for (final entry in cached) ?BookRoot.fromJson(entry)];
  }

  /// Writes discovered roots back to the `.meta` root cache.
  static void cacheRoots(String repoRoot, List<BookRoot> roots) {
    try {
      RepoMeta.saveBookRootsCache(repoRoot, [
        for (final root in roots) root.toJson(),
      ]);
    } on Object {
      // Cache is only a display accelerator.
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

  static String _fallbackTitle(
    String repoRoot,
    String rootPath,
    AppStrings strings,
  ) {
    if (rootPath.isEmpty) {
      final name = repoRoot.split(RegExp(r'[\\/]')).last;
      return name.isEmpty ? strings('books.untitled') : name;
    }
    final name = rootPath.split('/').last;
    return name.isEmpty ? strings('books.untitled') : name;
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

class _BookMetadata {
  const _BookMetadata({
    required this.title,
    required this.author,
    required this.description,
    required this.coverPath,
  });

  final String title;
  final String author;
  final String description;
  final String? coverPath;
}
