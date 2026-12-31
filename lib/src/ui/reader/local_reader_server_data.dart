part of 'local_reader_server.dart';

extension _LocalReaderServerData on LocalReaderServer {
  Map<String, Object?> _noteResponse() {
    final document = _document;
    if (document == null) {
      throw const OfflineHttpException(404, 'Not Found');
    }
    final repoBase = _server.mountBaseUrl('repo');
    final encodedDir = _encodePath(_noteDir);
    final noteBase = encodedDir.isEmpty ? repoBase : '$repoBase$encodedDir/';
    return {
      'markdown': _rewriteNotebookImages(document.markdown, _noteRelativePath),
      'title': document.title,
      'meta': document.meta,
      'notePath': _noteRelativePath,
      'noteBaseUrl': noteBase,
      'repoBaseUrl': repoBase,
      'generatedCover': generatedBookCoverStyle(document.title).toJson(),
    };
  }

  /// Rewrites notebook image scheme references to same-origin relative URLs.
  String _rewriteNotebookImages(String markdown, String relativePath) {
    if (!markdown.contains(IpynbImageStore.scheme)) return markdown;
    final normalized = relativePath.replaceAll('\\', '/');
    final dir = p.url.dirname(normalized);
    final depth = dir == '.' || dir.isEmpty
        ? 0
        : dir.split('/').where((segment) => segment.isNotEmpty).length;
    final up = List.filled(depth + 1, '../').join();
    return markdown.replaceAll(IpynbImageStore.scheme, '${up}ipynb/');
  }

  Map<String, Object?> _siteResponse() {
    final site = _site;
    if (site == null) {
      throw const OfflineHttpException(404, 'Not Found');
    }
    final repoBase = _server.mountBaseUrl('repo');
    final encodedRoot = _encodePath(site.contentBasePath);
    final bookBase = encodedRoot.isEmpty ? repoBase : '$repoBase$encodedRoot/';
    final coverUrl = site.coverPath == null || site.coverPath!.trim().isEmpty
        ? null
        : '$repoBase${_encodePath(site.coverPath!.replaceAll('\\', '/'))}';
    return {
      'mode': 'book',
      'title': site.title,
      'author': site.author,
      'description': site.description,
      'coverUrl': ?coverUrl,
      'generatedCover': generatedBookCoverStyle(site.title).toJson(),
      'rootPath': site.rootPath,
      'contentBasePath': site.contentBasePath,
      'homePath': site.homePath,
      'homepageRoute': site.homepageRoute,
      'numbering': site.numbering,
      'initialPath': site.initialPath,
      'homeTargetPath': site.homeTargetPath,
      'aliases': site.aliases,
      'repoBaseUrl': repoBase,
      'bookBaseUrl': bookBase,
      'pages': [for (final page in site.pages) page.toJson()],
      if (_ui.isNotEmpty) 'ui': _ui,
    };
  }

  Future<Map<String, Object?>> _bookPageResponse(OfflineRequest request) async {
    final site = _site;
    if (site == null) {
      throw const OfflineHttpException(404, 'Not Found');
    }
    final requested =
        request.uri.queryParameters['path'] ??
        request.uri.queryParameters['route'];
    if (requested == null || requested.trim().isEmpty) {
      throw const OfflineHttpException(400, 'Missing page path');
    }
    final page = site.pageForPath(requested) ?? site.pageForRoute(requested);
    if (page == null) {
      throw const OfflineHttpException(404, 'Page not found');
    }
    final text = await _readBookText(page);
    final index = site.pages.indexOf(page);
    final previous = index > 0 ? site.pages[index - 1] : null;
    final next = index >= 0 && index < site.pages.length - 1
        ? site.pages[index + 1]
        : null;
    final repoBase = _server.mountBaseUrl('repo');
    final encodedDir = _encodePath(
      p.url.dirname(page.path) == '.' ? '' : p.url.dirname(page.path),
    );
    final noteBase = encodedDir.isEmpty ? repoBase : '$repoBase$encodedDir/';
    final encodedRoot = _encodePath(site.contentBasePath);
    final bookBase = encodedRoot.isEmpty ? repoBase : '$repoBase$encodedRoot/';
    if (text == null) {
      return {
        'mode': 'book',
        'missing': true,
        'markdown': '',
        'title': page.title,
        'meta': const <String, Object?>{},
        'chapterTitle': page.title,
        'path': page.path,
        'route': page.route,
        'index': index,
        'prev': previous?.toJson(),
        'next': next?.toJson(),
        'noteBaseUrl': noteBase,
        'repoBaseUrl': repoBase,
        'bookBaseUrl': bookBase,
        'homePath': site.homePath,
      };
    }
    return {
      'mode': 'book',
      'markdown': _rewriteNotebookImages(text.markdown, page.path),
      'title': text.title ?? page.title,
      'meta': text.meta,
      'chapterTitle': page.title,
      'path': page.path,
      'route': page.route,
      'index': index,
      'prev': previous?.toJson(),
      'next': next?.toJson(),
      'noteBaseUrl': noteBase,
      'repoBaseUrl': repoBase,
      'bookBaseUrl': bookBase,
      'homePath': site.homePath,
    };
  }

  Future<Map<String, Object?>> _bookSearchResponse(
    OfflineRequest request,
  ) async {
    final site = _site;
    if (site == null) {
      throw const OfflineHttpException(404, 'Not Found');
    }
    final query = (request.uri.queryParameters['q'] ?? '').trim();
    if (query.isEmpty) {
      return {'query': '', 'results': const <Object>[], 'truncated': false};
    }
    final needle = query.toLowerCase();
    final results = <Map<String, Object?>>[];
    for (final page in site.pages) {
      final text = await _readBookText(page, includeImages: false);
      if (text == null) continue;
      final markdown = text.markdown;
      final lower = markdown.toLowerCase();
      var count = 0;
      var at = lower.indexOf(needle);
      while (at >= 0 && count < 50) {
        count += 1;
        at = lower.indexOf(needle, at + needle.length);
      }
      final titleHit = page.title.toLowerCase().contains(needle);
      if (count == 0 && !titleHit) continue;
      final firstHit = count == 0 ? -1 : lower.indexOf(needle);
      results.add({
        'path': page.path,
        'route': page.route,
        'title': page.title,
        'count': count,
        if (firstHit >= 0)
          'hitFraction': markdown.isEmpty
              ? 0.0
              : (firstHit / markdown.length).clamp(0.0, 1.0),
        'snippet': count == 0 ? '' : _searchSnippet(markdown, needle),
      });
    }
    results.sort((a, b) {
      final byCount = (b['count'] as int).compareTo(a['count'] as int);
      if (byCount != 0) return byCount;
      final aPath = a['path'] as String;
      final bPath = b['path'] as String;
      final ai = site.pages.indexWhere((page) => page.path == aPath);
      final bi = site.pages.indexWhere((page) => page.path == bPath);
      return ai.compareTo(bi);
    });
    return {
      'query': query,
      'results': results.take(50).toList(growable: false),
      'truncated': results.length > 50,
    };
  }

  Future<_CachedBookText?> _readBookText(
    BookPage page, {
    bool includeImages = true,
  }) async {
    final generated = page.content;
    if (generated != null) {
      final cacheKey = 'gen:${page.path}';
      final cached = _bookTextCache[cacheKey];
      if (cached != null && cached.size == generated.length) return cached;
      final frontMatter = FrontMatter.parse(generated);
      final meta = Map<String, Object?>.from(frontMatter.toMetadataJson())
        ..remove('tags');
      final text = _CachedBookText(
        modified: DateTime.fromMillisecondsSinceEpoch(0),
        size: generated.length,
        title: frontMatter.title ?? page.title,
        meta: meta,
        markdown: frontMatter.body,
      );
      _bookTextCache[cacheKey] = text;
      return text;
    }
    final file = await _safeRepoFile(page.path);
    if (file == null) return null;
    FileStat stat;
    try {
      stat = await file.stat();
    } on Object {
      return null;
    }
    if (stat.type != FileSystemEntityType.file) return null;
    final cacheKey = '${includeImages ? 'img' : 'txt'}:${page.path}';
    final cached = _bookTextCache[cacheKey];
    if (cached != null &&
        cached.modified == stat.modified &&
        cached.size == stat.size) {
      return cached;
    }
    try {
      final raw = decodeTextBytes(await file.readAsBytes());
      final isNotebook = page.path.toLowerCase().endsWith('.ipynb');
      final frontMatter = isNotebook
          ? const FrontMatter(body: '')
          : FrontMatter.parse(raw);
      var body = isNotebook
          ? IpynbConverter.toMarkdown(
              raw,
              includeImages: includeImages,
              strings: AppStrings.forLanguageCode(_lang),
            )
          : frontMatter.body;
      if (page.path.toLowerCase().endsWith('.mdx')) {
        body = stripMdxModuleSyntax(body);
      }
      if (_obsidianCompat && !isNotebook) {
        body = transformObsidianSyntax(body);
      }
      final meta = Map<String, Object?>.from(frontMatter.toMetadataJson());
      meta.remove('tags');
      if (!isNotebook) {
        final tags = TagOverrides.load(Directory(_repoRoot))
            .apply(frontMatter.tags);
        if (tags.isNotEmpty) meta['tags'] = tags;
      }
      final text = _CachedBookText(
        modified: stat.modified,
        size: stat.size,
        title: frontMatter.title,
        meta: meta,
        markdown: body,
      );
      _bookTextCache[cacheKey] = text;
      return text;
    } on Object {
      return null;
    }
  }

  /// Repository-relative path to a real file inside the repository root
  /// (blocks traversal and symlink escapes).
  Future<File?> _safeRepoFile(String relative) async {
    final candidate = p.normalize(p.join(_repoRoot, relative));
    final rootPrefix = _repoRoot.endsWith(p.separator)
        ? _repoRoot
        : '$_repoRoot${p.separator}';
    if (candidate != _repoRoot && !candidate.startsWith(rootPrefix)) {
      return null;
    }
    final file = File(candidate);
    if (!await file.exists()) return null;
    String canonical;
    try {
      canonical = await file.resolveSymbolicLinks();
    } on Object {
      return null;
    }
    if (canonical != _repoRoot && !canonical.startsWith(rootPrefix)) {
      return null;
    }
    return file;
  }

  static String _searchSnippet(String text, String lowerNeedle) {
    final index = text.toLowerCase().indexOf(lowerNeedle);
    if (index < 0) return '';
    final start = max(0, index - 36);
    final end = min(text.length, index + lowerNeedle.length + 64);
    var snippet = text
        .substring(start, end)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (start > 0) snippet = '…$snippet';
    if (end < text.length) snippet = '$snippet…';
    return snippet;
  }
}
