import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:webview_content_kit/webview_content_kit.dart';

import '../../books/book_cover_style.dart';
import '../../books/book_site.dart';
import '../../i18n/app_strings.dart';
import '../../notes/file_artifact.dart';
import '../../notes/ipynb.dart';
import '../../notes/ipynb_images.dart';
import '../../notes/markdown_source.dart';
import '../../notes/note_scanner.dart';
import '../../notes/obsidian_syntax.dart';
import '../../notes/tag_overrides.dart';
import '../../utils/text_encoding.dart';
import '../image_prefetch.dart';

/// Token-guarded loopback HTTP server for the WebView reader.
///
/// The generic HTTP mechanics (mounts, path/symlink safety, MIME types,
/// ranges, CSP, JSON/raw routes, config scripts) come from the published
/// `webview_content_kit` package. This class is the thin PullRead adapter that
/// maps app-specific routes under `/t/<token>/`:
///
/// - `/t/<token>/reader/*`: bundled `assets/reader/` frontend files plus the
///   package-provided bridge runtime;
/// - `/t/<token>/config/ui.js`: localized startup globals;
/// - `/t/<token>/api/note`, `site`, `page`, `search`: note/book data;
/// - `/t/<token>/repo/*`: repository media, extension- and symlink-guarded;
/// - `/t/<token>/ipynb/*`: in-memory notebook image store;
/// - `/t/<token>/preview/*`: standalone HTML/SVG preview with a script toggle;
/// - `/t/<token>/routes/img?url=...`: remote image proxy backed by the disk
///   cache (offline replay or 502 so the frontend shows its retry placeholder).
class LocalReaderServer {
  LocalReaderServer._(
    this._server,
    this._repoRoot,
    this._document,
    this._site,
    this._obsidianCompat,
    this._ui,
    this._lang, {
    required String noteRelativePath,
    this._standaloneRelativePath,
    this._documentFileName,
  }) : _noteRelativePath = noteRelativePath,
       _noteDir = p.url.dirname(noteRelativePath) == '.'
           ? ''
           : p.url.dirname(noteRelativePath);

  final OfflineContentServer _server;
  final String _repoRoot;
  final _WebDocument? _document;
  final BookSite? _site;
  final bool _obsidianCompat;
  final Map<String, String> _ui;
  final String _lang;
  final String _noteRelativePath;
  final String? _standaloneRelativePath;
  final String? _documentFileName;
  final String _noteDir;

  final Map<String, _CachedBookText> _bookTextCache = {};

  /// Active holder count: the page and a background PDF export may retain the
  /// same loopback server; only the last holder closes the HTTP server.
  int _holders = 1;
  bool _closeStarted = false;
  Future<void>? _closeFuture;

  /// Extensions served from `/repo/`: only reading media, never executable
  /// HTML/JS from the repository.
  static const _mediaTypes = {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.avif',
    '.bmp',
    '.ico',
    '.svg',
    '.mp4',
    '.webm',
    '.ogv',
    '.mp3',
    '.m4a',
    '.wav',
    '.ogg',
    '.oga',
    '.flac',
  };

  static const _assetExtensions = {
    '.html',
    '.js',
    '.css',
    '.json',
    '.woff2',
    '.woff',
    '.ttf',
    '.svg',
    '.bcmap',
    '.pfb',
  };

  static const _documentPreviewExtensions = {
    '.pdf',
    '.docx',
    '.xlsx',
    '.xls',
    '.ods',
    '.pptx',
  };

  /// Extensions allowed in standalone HTML/SVG previews. Text/secret/Markdown
  /// files are excluded so preview scripts cannot read arbitrary repo data.
  static const _standaloneAssetExtensions = {
    '.html',
    '.htm',
    '.svg',
    '.css',
    '.js',
    '.mjs',
    '.json',
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.avif',
    '.bmp',
    '.ico',
    '.woff',
    '.woff2',
    '.ttf',
    '.otf',
    '.eot',
    '.mp4',
    '.webm',
    '.ogv',
    '.mp3',
    '.m4a',
    '.wav',
    '.ogg',
    '.oga',
    '.flac',
  };

  String get origin => _server.origin;

  /// URL of the reader page with typography, theme and progress parameters.
  Uri documentUri({
    required bool dark,
    required int fontSize,
    required double lineHeight,
    required double pageMargin,
    required double fraction,
    required int heading,
    String? anchor,
    String? fontFamily,
    String? textAlign,
    double? paragraphSpacing,
    double? paragraphIndent,
  }) {
    return _server.mountUri(
      'reader',
      'index.html',
      queryParameters: {
        'path': _noteRelativePath,
        'theme': dark ? 'dark' : 'light',
        'font': '$fontSize',
        'lh': lineHeight.toStringAsFixed(2),
        'margin': pageMargin.round().toString(),
        if (fontFamily != null && fontFamily.isNotEmpty) 'ff': fontFamily,
        if (textAlign != null && textAlign.isNotEmpty) 'align': textAlign,
        if (paragraphSpacing != null) 'ps': paragraphSpacing.toStringAsFixed(2),
        if (paragraphIndent != null) 'pi': paragraphIndent.toStringAsFixed(2),
        'progress': fraction.clamp(0.0, 1.0).toStringAsFixed(4),
        'heading': '$heading',
        if (anchor != null && anchor.isNotEmpty) 'anchor': anchor,
      },
    );
  }

  /// Same-origin root for standalone preview navigation policy checks.
  Uri get standalonePreviewRootUri =>
      Uri.parse(_server.mountBaseUrl('preview'));

  /// Standalone HTML/SVG preview document URL.
  Uri standalonePreviewUri({required bool allowScripts}) {
    final relative = _standaloneRelativePath;
    if (relative == null) {
      throw StateError('Not a standalone preview server');
    }
    return _server.mountUri(
      'preview',
      relative,
      queryParameters: {'scripts': allowScripts ? '1' : '0'},
    );
  }

  /// URL of the bundled offline document viewer for this preview session.
  Uri documentPreviewUri() {
    final name = _documentFileName;
    if (name == null) {
      throw StateError('Not a document preview server');
    }
    return _server.mountUri(
      'reader',
      'viewer/index.html',
      queryParameters: {'file': name},
    );
  }

  /// URL of the Pages-mode reader with route, theme and typography params.
  Uri bookUri({
    required bool dark,
    required int fontSize,
    required double lineHeight,
    required double pageMargin,
    required String route,
    double fraction = 0,
    int heading = -1,
    String? anchor,
    String? fontFamily,
    String? textAlign,
    double? paragraphSpacing,
    double? paragraphIndent,
  }) {
    return _server.mountUri(
      'reader',
      'index.html',
      queryParameters: {
        'site': '1',
        'page': route,
        'theme': dark ? 'dark' : 'light',
        'font': '$fontSize',
        'lh': lineHeight.toStringAsFixed(2),
        'margin': pageMargin.round().toString(),
        if (fontFamily != null && fontFamily.isNotEmpty) 'ff': fontFamily,
        if (textAlign != null && textAlign.isNotEmpty) 'align': textAlign,
        if (paragraphSpacing != null) 'ps': paragraphSpacing.toStringAsFixed(2),
        if (paragraphIndent != null) 'pi': paragraphIndent.toStringAsFixed(2),
        'progress': fraction.clamp(0.0, 1.0).toStringAsFixed(4),
        'heading': '$heading',
        if (anchor != null && anchor.isNotEmpty) 'anchor': anchor,
      },
    );
  }

  /// Static print/PDF page URL; `book=true` exports all chapters.
  Uri printUri({bool book = false}) {
    return _server.mountUri(
      'reader',
      'print.html',
      queryParameters: {
        if (book) 'mode': 'book',
        if (Platform.isIOS) 'platform': 'ios',
      },
    );
  }

  /// Starts the loopback server for a single note.
  static Future<LocalReaderServer> start({
    required String repoRoot,
    required String noteRelativePath,
    required String markdown,
    required String title,
    Map<String, Object?> meta = const {},
    Map<String, String> ui = const {},
    String lang = 'en',
  }) async {
    return _bind(
      repoRoot: repoRoot,
      document: _WebDocument(markdown: markdown, title: title, meta: meta),
      noteRelativePath: noteRelativePath,
      siteUi: ui,
      lang: lang,
    );
  }

  /// Starts the loopback server for a Pages-mode book site.
  static Future<LocalReaderServer> startBook({
    required String repoRoot,
    required BookSite site,
    bool obsidianCompat = false,
    Map<String, String> ui = const {},
    String lang = 'en',
  }) async {
    return _bind(
      repoRoot: repoRoot,
      site: site,
      noteRelativePath: site.initialPath,
      obsidianCompat: obsidianCompat,
      siteUi: ui,
      lang: lang,
    );
  }

  /// Starts a read-only server for a standalone HTML/SVG preview.
  static Future<LocalReaderServer> startStandalonePreview({
    required String repoRoot,
    required String relativePath,
  }) async {
    final normalized = relativePath.replaceAll('\\', '/');
    return _bind(
      repoRoot: repoRoot,
      noteRelativePath: normalized,
      standaloneRelativePath: normalized,
    );
  }

  /// Starts a read-only server for the bundled in-app PDF/Office viewer.
  static Future<LocalReaderServer> startDocumentPreview({
    required String filePath,
    required String fileName,
    Map<String, String> ui = const {},
    String lang = 'en',
  }) async {
    final file = File(filePath).absolute;
    return _bind(
      repoRoot: file.parent.path,
      noteRelativePath: fileName,
      documentFilePath: file.path,
      documentFileName: fileName,
      documentPreview: true,
      siteUi: ui,
      lang: lang,
    );
  }

  static Future<LocalReaderServer> _bind({
    required String repoRoot,
    required String noteRelativePath,
    _WebDocument? document,
    BookSite? site,
    String? standaloneRelativePath,
    String? documentFilePath,
    String? documentFileName,
    bool documentPreview = false,
    bool obsidianCompat = false,
    Map<String, String> siteUi = const {},
    String lang = 'en',
  }) async {
    var root = Directory(repoRoot).absolute.path;
    try {
      root = await Directory(root).resolveSymbolicLinks();
    } on Object {
      // Missing repo keeps the path; requests return 404.
    }
    final normalizedNotePath = noteRelativePath.replaceAll('\\', '/');
    final normalizedStandalone = standaloneRelativePath?.replaceAll('\\', '/');

    final mounts = <ContentMount>[
      ContentMount(
        prefix: 'reader',
        source: _ReaderAssetSource(),
        policy: const ContentPolicy(allowedExtensions: _assetExtensions),
      ),
      if (!documentPreview)
        ContentMount(
          prefix: 'repo',
          source: DirectoryContentSource(root),
          policy: const ContentPolicy(allowedExtensions: _mediaTypes),
        ),
      ContentMount(
        prefix: 'ipynb',
        source: _IpynbImageSource(),
        policy: const ContentPolicy(
          allowedExtensions: {'.png', '.jpg', '.gif', '.svg'},
          applyCspToSvg: true,
          contentSecurityPolicy: ContentSecurityPolicy({
            'default-src': ["'none'"],
            'style-src': ["'unsafe-inline'"],
          }),
        ),
      ),
      if (normalizedStandalone != null)
        ContentMount(
          prefix: 'preview',
          source: _PreviewContentSource(root),
          policy: ContentPolicy(
            allowedExtensions: _standaloneAssetExtensions,
            rejectHiddenPaths: true,
            applyCspToSvg: true,
            resolveContentSecurityPolicy: (request, path, contentType) =>
                ContentSecurityPolicy.standalonePreview(
                  allowScripts: request.query('scripts') == '1',
                ),
          ),
        ),
      if (documentFilePath != null && documentFileName != null)
        ContentMount(
          prefix: 'doc',
          source: _SingleFileContentSource(
            File(documentFilePath),
            documentFileName,
          ),
          policy: const ContentPolicy(
            allowedExtensions: _documentPreviewExtensions,
          ),
        ),
    ];

    late final LocalReaderServer instance;
    final server = await OfflineContentServer.start(
      contentSecurityPolicy: documentPreview
          ? _documentPreviewCsp()
          : ContentSecurityPolicy.offlineDefault(),
      rejectInvalidRanges: true,
      configs: [
        ConfigScript(
          path: 'ui.js',
          globals: {
            '__PULLREAD_LANG__': lang,
            '__PULLREAD_UI__': Map<String, String>.unmodifiable(siteUi),
          },
        ),
      ],
      mounts: mounts,
      jsonRoutes: {
        'note': (request) => instance._noteResponse(),
        'site': (request) => instance._siteResponse(),
        'page': (request) => instance._bookPageResponse(request),
        'search': (request) => instance._bookSearchResponse(request),
      },
      routes: {'img': (request) => instance._remoteImageResponse(request)},
    );
    instance = LocalReaderServer._(
      server,
      root,
      document,
      site,
      obsidianCompat,
      Map<String, String>.unmodifiable(siteUi),
      lang,
      noteRelativePath: normalizedNotePath,
      standaloneRelativePath: normalizedStandalone,
      documentFileName: documentFileName,
    );
    return instance;
  }

  /// Retains an extra lease so background PDF export can finish after the
  /// reader page closes.
  LocalReaderServerLease retain() {
    if (_holders <= 0 || _closeStarted) {
      throw StateError('LocalReaderServer is already closed');
    }
    _holders++;
    return LocalReaderServerLease._(this);
  }

  /// Releases one holder, closing the loopback server after the last one.
  Future<void> close() {
    if (_holders > 0) _holders--;
    return _maybeClose();
  }

  Future<void> _releaseLease() {
    if (_holders > 0) _holders--;
    return _maybeClose();
  }

  Future<void> _maybeClose() {
    if (_holders > 0) return _closeFuture ?? Future<void>.value();
    if (_closeStarted) return _closeFuture ?? Future<void>.value();
    _closeStarted = true;
    final closing = _server.close();
    _closeFuture = closing;
    return closing;
  }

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

  /// Remote image proxy: accepts only http/https URLs and replays the disk
  /// cache first. Failures return 502 so the reader shows a retry placeholder.
  Future<OfflineResponse> _remoteImageResponse(OfflineRequest request) async {
    final url = (request.uri.queryParameters['url'] ?? '').trim();
    if (!isRemoteImageUrl(url)) {
      throw const OfflineHttpException(400, 'Bad Request');
    }
    final force = request.uri.queryParameters['refresh'] == '1';
    final bytes = await fetchRemoteImageBytes(url, force: force);
    if (bytes == null || bytes.isEmpty) {
      throw const OfflineHttpException(502, 'Image Unavailable');
    }
    return OfflineResponse.bytes(
      bytes,
      contentType: _sniffImageContentType(bytes, Uri.parse(url).path),
      cacheControl: 'no-store',
      supportsRanges: false,
    );
  }

  /// Sniffs image type from magic bytes, falling back to the URL extension.
  static String _sniffImageContentType(Uint8List bytes, String urlPath) {
    bool startsWith(List<int> sig) {
      if (bytes.length < sig.length) return false;
      for (var i = 0; i < sig.length; i++) {
        if (bytes[i] != sig[i]) return false;
      }
      return true;
    }

    if (startsWith(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
    if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (startsWith(const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
    if (startsWith(const [0x52, 0x49, 0x46, 0x46]) &&
        bytes.length >= 12 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (startsWith(const [0x42, 0x4D])) return 'image/bmp';
    if (startsWith(const [0x00, 0x00, 0x01, 0x00])) return 'image/x-icon';
    final head = String.fromCharCodes(bytes.take(512)).toLowerCase();
    if (head.contains('<svg') || head.contains('<?xml')) {
      return 'image/svg+xml';
    }
    final ext = p.url.extension(urlPath).toLowerCase();
    return _extendedMediaTypes[ext] ?? 'application/octet-stream';
  }

  static const _extendedMediaTypes = {
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.gif': 'image/gif',
    '.webp': 'image/webp',
    '.avif': 'image/avif',
    '.bmp': 'image/bmp',
    '.ico': 'image/x-icon',
    '.svg': 'image/svg+xml',
  };

  /// URL-encodes each segment of a repository-relative path while keeping `/`.
  static String _encodePath(String relative) {
    if (relative.isEmpty) return '';
    return relative
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
  }
}

ContentSecurityPolicy _documentPreviewCsp() => const ContentSecurityPolicy({
  'default-src': ["'self'"],
  'script-src': ["'self'", "'unsafe-eval'"],
  'style-src': ["'self'", "'unsafe-inline'"],
  'img-src': ["'self'", 'data:', 'blob:'],
  'media-src': ["'self'", 'data:', 'blob:'],
  'font-src': ["'self'", 'data:', 'blob:'],
  'connect-src': ["'self'"],
  'worker-src': ["'self'", 'blob:'],
  'frame-src': ["'none'"],
  'object-src': ["'none'"],
  'base-uri': ["'self'"],
  'form-action': ["'none'"],
});

/// Serves exactly one local document file for the in-app viewer; every other
/// path is rejected so the viewer cannot enumerate repository files.
class _SingleFileContentSource implements StreamingContentSource {
  _SingleFileContentSource(this._file, this._name);

  final File _file;
  final String _name;

  String get _contentType => mimeTypeForExtension(p.extension(_name));

  @override
  Future<ContentAsset?> load(String path) async {
    if (path != _name) return null;
    final bytes = await _file.readAsBytes();
    final stat = await _file.stat();
    return ContentAsset(
      bytes,
      contentType: _contentType,
      etag: _etag(stat),
      lastModified: stat.modified.toUtc(),
    );
  }

  String _etag(FileStat stat) {
    final modified = stat.modified.toUtc();
    return '"${stat.size.toRadixString(16)}-'
        '${modified.millisecondsSinceEpoch.toRadixString(16)}"';
  }

  @override
  Future<ContentFileInfo?> stat(String path) async {
    if (path != _name) return null;
    final stat = await _file.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    return ContentFileInfo(
      length: stat.size,
      contentType: _contentType,
      etag: _etag(stat),
      lastModified: stat.modified.toUtc(),
    );
  }

  @override
  Future<Stream<List<int>>> openRead(
    String path, {
    int start = 0,
    int? end,
  }) async {
    if (path != _name) {
      throw FileSystemException('File not found', path);
    }
    final size = (await _file.stat()).size;
    final stop = end ?? size;
    RangeError.checkValidRange(start, stop, size);
    return _file.openRead(start, stop);
  }
}

/// Serves bundled `assets/reader/` files plus the package-provided bridge
/// runtime at `vendor/webview-content-kit.js`.
class _ReaderAssetSource implements ContentSource {
  final Map<String, Uint8List> _cache = {};

  @override
  Future<ContentAsset?> load(String path) async {
    if (path == 'vendor/webview-content-kit.js') {
      return ContentAsset.text(
        webViewContentKitRuntime,
        contentType: 'text/javascript; charset=utf-8',
      );
    }
    final bytes = _cache[path] ?? await _loadAsset(path);
    if (bytes == null) return null;
    _cache[path] = bytes;
    final extension = p.url.extension(path).toLowerCase();
    final contentType = switch (extension) {
      '.html' => 'text/html; charset=utf-8',
      '.js' => 'text/javascript; charset=utf-8',
      '.css' => 'text/css; charset=utf-8',
      '.json' => 'application/json; charset=utf-8',
      '.woff2' => 'font/woff2',
      '.woff' => 'font/woff',
      '.ttf' => 'font/ttf',
      '.svg' => 'image/svg+xml',
      '.bcmap' => 'application/octet-stream',
      '.pfb' => 'application/octet-stream',
      _ => 'application/octet-stream',
    };
    return ContentAsset(bytes, contentType: contentType);
  }

  Future<Uint8List?> _loadAsset(String path) async {
    try {
      final data = await rootBundle.load('assets/reader/$path');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } on Object {
      return null;
    }
  }
}

/// Memory-backed content source for notebook images keyed by content hash.
class _IpynbImageSource implements ContentSource {
  static final _keyPattern = RegExp(r'^[0-9a-f]{16}\.(?:png|jpg|gif|svg)$');

  @override
  Future<ContentAsset?> load(String path) async {
    if (!_keyPattern.hasMatch(path)) return null;
    final bytes = IpynbImageStore.bytesFor('${IpynbImageStore.scheme}$path');
    if (bytes == null) return null;
    final extension = p.url.extension(path).toLowerCase();
    final contentType = switch (extension) {
      '.png' => 'image/png',
      '.jpg' => 'image/jpeg',
      '.gif' => 'image/gif',
      '.svg' => 'image/svg+xml',
      _ => 'application/octet-stream',
    };
    return ContentAsset(bytes, contentType: contentType);
  }
}

/// Repository-backed preview source that decodes HTML/SVG markup (GBK,
/// UTF-16, etc.) to UTF-8 while delegating boundaries to the package's
/// [DirectoryContentSource].
class _PreviewContentSource implements StreamingContentSource {
  _PreviewContentSource(String root)
    : _directory = DirectoryContentSource(root);

  final DirectoryContentSource _directory;

  static bool _isMarkup(String path) {
    final extension = p.posix.extension(path).toLowerCase();
    return extension == '.html' || extension == '.htm' || extension == '.svg';
  }

  @override
  Future<ContentAsset?> load(String path) async {
    final asset = await _directory.load(path);
    if (asset == null) return null;
    if (!_isMarkup(path)) return asset;
    final raw = Uint8List.fromList(asset.bytes);
    String text;
    try {
      text = decodeTextBytes(raw);
    } on Object {
      text = utf8.decode(raw, allowMalformed: true);
    }
    return ContentAsset(
      Uint8List.fromList(utf8.encode(text)),
      contentType: asset.contentType,
    );
  }

  @override
  Future<ContentFileInfo?> stat(String path) async {
    if (!_isMarkup(path)) return _directory.stat(path);
    final asset = await load(path);
    if (asset == null) return null;
    return ContentFileInfo(
      length: asset.bytes.length,
      contentType: asset.contentType,
    );
  }

  @override
  Future<Stream<List<int>>> openRead(
    String path, {
    int start = 0,
    int? end,
  }) async {
    if (!_isMarkup(path)) {
      return _directory.openRead(path, start: start, end: end);
    }
    final asset = await load(path);
    if (asset == null) {
      throw FileSystemException('Preview file not found', path);
    }
    final stop = end ?? asset.bytes.length;
    return Stream<List<int>>.value(asset.bytes.sublist(start, stop));
  }
}

class _WebDocument {
  const _WebDocument({
    required this.markdown,
    required this.title,
    this.meta = const {},
  });

  final String markdown;
  final String title;
  final Map<String, Object?> meta;
}

class _CachedBookText {
  const _CachedBookText({
    required this.modified,
    required this.size,
    required this.title,
    required this.meta,
    required this.markdown,
  });

  final DateTime modified;
  final int size;
  final String? title;
  final Map<String, Object?> meta;
  final String markdown;
}

/// Lease returned by [LocalReaderServer.retain]; releasing twice is harmless.
class LocalReaderServerLease {
  LocalReaderServerLease._(this._server);

  final LocalReaderServer _server;
  bool _released = false;

  Future<void> release() {
    if (_released) return Future<void>.value();
    _released = true;
    return _server._releaseLease();
  }
}
