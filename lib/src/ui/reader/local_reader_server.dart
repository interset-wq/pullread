import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../books/book_cover_style.dart';
import '../../books/book_site.dart';
import '../../i18n/app_strings.dart';
import '../../notes/ipynb.dart';
import '../../notes/ipynb_images.dart';
import '../../notes/markdown_source.dart';
import '../../notes/note_scanner.dart';
import '../../notes/obsidian_syntax.dart';
import '../../notes/tag_overrides.dart';
import '../../utils/text_encoding.dart';
import '../image_prefetch.dart';
import 'standalone_preview_policy.dart';

/// Web 阅读器的本地只读 HTTP 服务。
///
/// Android/iOS 的 WebView 不能可靠地直接通过 `file://` 读取仓库目录，
/// 相对路径图片也需要一个稳定的 origin。这里在回环地址上起一个随机端口
/// 的只读服务：
///
/// - `/t/<token>/reader/*`：离线打包的 `assets/reader/` 前端资源；
/// - `/t/<token>/api/note`：单篇笔记正文（由 Dart 侧解析 front-matter/
///   notebook 后传入，前端只负责 Markdown/HTML 渲染）；
/// - `/t/<token>/api/site`、`/api/page`、`/api/search`：Pages 模式的书站
///   元数据、按需读取的章节正文与全书检索；
/// - `/t/<token>/repo/*`：当前仓库内的图片/音视频，带路径边界与扩展名
///   白名单，防止通过链接读到仓库外的文件。
/// - `/t/<token>/ipynb/*`：当前打开 notebook 的内存侧存储图片（按内容哈希
///   寻址，只提供已知的位图/SVG 键）。
/// - `/t/<token>/img?url=...`：远程图片代理（读/写离线图片缓存，离线时
///   直接回放已缓存图片；缺失或失败返回 502 让前端展示可重试占位）。
///
/// URL 中的随机 token 阻止同机其他应用/浏览器猜测并读取笔记仓库。
class LocalReaderServer {
  LocalReaderServer._(
    this._server,
    this._token,
    this._repoRoot,
    this._document,
    this._site,
    this._obsidianCompat,
    this._ui,
    this._lang, {
    required String noteRelativePath,
    this._standaloneRelativePath,
  }) : _noteRelativePath = noteRelativePath,
       _noteDir = p.url.dirname(noteRelativePath) == '.'
           ? ''
           : p.url.dirname(noteRelativePath);

  final HttpServer _server;
  final String _token;
  final String _repoRoot;
  final _WebDocument? _document;
  final BookSite? _site;
  final bool _obsidianCompat;
  final Map<String, String> _ui;
  final String _lang;
  final String _noteRelativePath;
  final String? _standaloneRelativePath;
  final String _noteDir;

  final Map<String, Uint8List> _assetCache = {};
  final Map<String, _CachedBookText> _bookTextCache = {};

  /// 活跃使用者计数：页面和后台 PDF 导出可同时持有同一个回环服务。
  /// 只有所有持有者都释放后才真正关闭 HTTP 服务（页面关闭后导出仍能读完）。
  int _holders = 1;
  bool _closeStarted = false;
  Future<void>? _closeFuture;

  /// 允许通过 `/repo/` 读取的扩展名：只提供正文会用到的媒体，
  /// 不把仓库里的 HTML/JS 暴露成可执行页面。
  static const _mediaTypes = {
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.gif': 'image/gif',
    '.webp': 'image/webp',
    '.avif': 'image/avif',
    '.bmp': 'image/bmp',
    '.ico': 'image/x-icon',
    '.svg': 'image/svg+xml',
    '.mp4': 'video/mp4',
    '.webm': 'video/webm',
    '.ogv': 'video/ogg',
    '.mp3': 'audio/mpeg',
    '.m4a': 'audio/mp4',
    '.wav': 'audio/wav',
    '.ogg': 'audio/ogg',
    '.oga': 'audio/ogg',
    '.flac': 'audio/flac',
  };

  static const _assetTypes = {
    '.html': 'text/html; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.css': 'text/css; charset=utf-8',
    '.json': 'application/json; charset=utf-8',
    '.woff2': 'font/woff2',
    '.woff': 'font/woff',
    '.ttf': 'font/ttf',
    '.svg': 'image/svg+xml',
  };

  /// 独立 HTML/SVG 预览允许读取的静态资源类型；文本/密钥/Markdown
  /// 等不在白名单内的文件一律拒绝，避免被预览页脚本当作数据源读取。
  static const _standaloneAssetTypes = {
    '.html': 'text/html; charset=utf-8',
    '.htm': 'text/html; charset=utf-8',
    '.svg': 'image/svg+xml; charset=utf-8',
    '.css': 'text/css; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.mjs': 'text/javascript; charset=utf-8',
    '.json': 'application/json; charset=utf-8',
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.gif': 'image/gif',
    '.webp': 'image/webp',
    '.avif': 'image/avif',
    '.bmp': 'image/bmp',
    '.ico': 'image/x-icon',
    '.woff': 'font/woff',
    '.woff2': 'font/woff2',
    '.ttf': 'font/ttf',
    '.otf': 'font/otf',
    '.eot': 'application/vnd.ms-fontobject',
    '.mp4': 'video/mp4',
    '.webm': 'video/webm',
    '.ogv': 'video/ogg',
    '.mp3': 'audio/mpeg',
    '.m4a': 'audio/mp4',
    '.wav': 'audio/wav',
    '.ogg': 'audio/ogg',
    '.oga': 'audio/ogg',
    '.flac': 'audio/flac',
  };

  String get origin => 'http://127.0.0.1:${_server.port}/t/$_token';

  /// 打开阅读页的 URL：把主题、字号、行距、页边距与上次进度一并带进前端，
  /// 避免页面先按默认样式闪一下再被 Flutter 纠正。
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
    return Uri.parse('$origin/reader/index.html').replace(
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

  /// 独立 HTML/SVG 预览的同源根地址（供导航策略判断是否仍留在预览内）。
  Uri get standalonePreviewRootUri => Uri.parse('$origin/preview/');

  /// 独立 HTML/SVG 预览文档地址；`scripts` 决定该文档的 CSP 是否放开脚本。
  Uri standalonePreviewUri({required bool allowScripts}) {
    final relative = _standaloneRelativePath;
    if (relative == null) {
      throw StateError('Not a standalone preview server');
    }
    return Uri.parse('$origin/preview/${_encodePath(relative)}')
        .replace(queryParameters: {'scripts': allowScripts ? '1' : '0'});
  }

  /// 打开 Pages 模式的 URL：路由、主题与排版参数一并带进前端。
  ///
  /// [route] 为书根相对的页面路由（首页为空字符串）；[fraction] /
  /// [heading] 只用于首屏恢复，后续页面由 Flutter 在 `ready` 后按章节进度
  /// 下发。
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
    return Uri.parse('$origin/reader/index.html').replace(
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

  /// 打开用于原生打印 / PDF 导出的静态文档页。
  ///
  /// `book=true` 时导出整本书（逐章读取 `/api/page`，自动跳过缺失章节），
  /// 否则导出当前单篇笔记；页面复用与阅读器相同的离线渲染资源。
  Uri printUri({bool book = false}) {
    return Uri.parse('$origin/reader/print.html').replace(
      queryParameters: {
        if (book) 'mode': 'book',
        if (Platform.isIOS) 'platform': 'ios',
      },
    );
  }

  /// 启动单篇笔记服务。回环地址 + 端口 0 让系统分配空闲端口。
  static Future<LocalReaderServer> start({
    required String repoRoot,
    required String noteRelativePath,
    required String markdown,
    required String title,
    Map<String, Object?> meta = const {},
    Map<String, String> ui = const {},
    String lang = 'en',
  }) async {
    final instance = await _bind(
      repoRoot: repoRoot,
      document: _WebDocument(markdown: markdown, title: title, meta: meta),
      noteRelativePath: noteRelativePath,
      siteUi: ui,
      lang: lang,
    );
    return instance;
  }

  /// 启动 Pages 模式的书站服务：正文按章节懒加载，不把整本书塞进内存。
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

  /// 启动独立 HTML/SVG 只读预览服务：仅按白名单提供仓库内静态资源。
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

  static Future<LocalReaderServer> _bind({
    required String repoRoot,
    required String noteRelativePath,
    _WebDocument? document,
    BookSite? site,
    String? standaloneRelativePath,
    bool obsidianCompat = false,
    Map<String, String> siteUi = const {},
    String lang = 'en',
  }) async {
    final token = _randomToken();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var root = Directory(repoRoot).absolute.path;
    try {
      root = await Directory(root).resolveSymbolicLinks();
    } on Object {
      // 目录不存在时保留原路径，后续请求会得到 404。
    }
    final instance = LocalReaderServer._(
      server,
      token,
      root,
      document,
      site,
      obsidianCompat,
      Map<String, String>.unmodifiable(siteUi),
      lang,
      noteRelativePath: noteRelativePath.replaceAll('\\', '/'),
      standaloneRelativePath: standaloneRelativePath,
    );
    server.listen(
      instance._handle,
      onError: (Object error) {
        // 单个请求的异常不应关掉整个阅读页；由 _handle 内部兜底。
      },
    );
    return instance;
  }

  /// 额外持有一个服务租约，供后台 PDF 导出在当前阅读页关闭后继续读取。
  LocalReaderServerLease retain() {
    if (_holders <= 0 || _closeStarted) {
      throw StateError('LocalReaderServer is already closed');
    }
    _holders++;
    return LocalReaderServerLease._(this);
  }

  /// 释放当前持有者（页面/导出）；最后一个持有者退出时关闭服务。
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
    final closing = _server.close(force: true);
    _closeFuture = closing;
    return closing;
  }

  static String _randomToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      if (request.method != 'GET') {
        await _plain(
          request,
          HttpStatus.methodNotAllowed,
          'Method Not Allowed',
        );
        return;
      }
      final segments = request.uri.pathSegments;
      if (segments.length < 3 || segments[0] != 't' || segments[1] != _token) {
        await _plain(request, HttpStatus.notFound, 'Not Found');
        return;
      }
      switch (segments[2]) {
        case 'reader':
          await _serveAsset(request, segments.sublist(3));
          break;
        case 'api':
          if (segments.length != 4) {
            await _plain(request, HttpStatus.notFound, 'Not Found');
            break;
          }
          switch (segments[3]) {
            case 'note':
              await _serveNote(request);
            case 'site':
              await _serveSite(request);
            case 'page':
              await _serveBookPage(request);
            case 'search':
              await _serveBookSearch(request);
            default:
              await _plain(request, HttpStatus.notFound, 'Not Found');
          }
          break;
        case 'repo':
          await _serveRepo(request, segments.sublist(3));
          break;
        case 'ipynb':
          await _serveIpynbImage(request, segments.sublist(3));
          break;
        case 'preview':
          await _serveStandalonePreview(request, segments.sublist(3));
          break;
        case 'img':
          if (segments.length != 3) {
            await _plain(request, HttpStatus.notFound, 'Not Found');
            break;
          }
          await _serveRemoteImage(request);
          break;
        default:
          await _plain(request, HttpStatus.notFound, 'Not Found');
      }
    } on Object {
      // 客户端在加载图片时取消请求很常见（滚动离开），忽略即可。
      try {
        await request.response.close();
      } on Object {
        // ignore
      }
    }
  }

  Future<void> _serveNote(HttpRequest request) async {
    final document = _document;
    if (document == null) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final noteDir = _noteDir;
    final encodedDir = _encodePath(noteDir);
    final repoBase = '$origin/repo/';
    final noteBase = encodedDir.isEmpty ? repoBase : '$repoBase$encodedDir/';
    await _json(request, {
      'markdown': _rewriteNotebookImages(document.markdown, _noteRelativePath),
      'title': document.title,
      'meta': document.meta,
      'notePath': _noteRelativePath,
      'noteBaseUrl': noteBase,
      'repoBaseUrl': repoBase,
      'generatedCover': generatedBookCoverStyle(document.title).toJson(),
    });
  }

  /// Notebook 内嵌图由 [IpynbImageStore] 按内容哈希暂存；正文只保留短引用，
  /// 这里改写为相对当前笔记基准地址的同源 HTTP 路径，WebView 才能加载并
  /// 经图片点按送回 Flutter 图库。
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

  /// 只按固定 key 格式读取 notebook 内存图片；未知/被淘汰的图片返回 404，
  /// 不暴露任意内存查表或文件路径。
  Future<void> _serveIpynbImage(HttpRequest request, List<String> parts) async {
    if (parts.length != 1 ||
        !RegExp(r'^[0-9a-f]{16}\.(?:png|jpg|gif|svg)$')
            .hasMatch(parts.single)) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final key = parts.single;
    final bytes = IpynbImageStore.bytesFor('${IpynbImageStore.scheme}$key');
    if (bytes == null) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final ext = p.url.extension(key).toLowerCase();
    final contentType = switch (ext) {
      '.png' => 'image/png',
      '.jpg' => 'image/jpeg',
      '.gif' => 'image/gif',
      '.svg' => 'image/svg+xml',
      _ => 'application/octet-stream',
    };
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(contentType)
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.set('X-Content-Type-Options', 'nosniff')
      ..contentLength = bytes.length;
    if (ext == '.svg') {
      response.headers.set(
        'Content-Security-Policy',
        "default-src 'none'; style-src 'unsafe-inline'",
      );
    }
    response.add(bytes);
    await response.close();
  }

  Future<void> _serveSite(HttpRequest request) async {
    final site = _site;
    if (site == null) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final repoBase = '$origin/repo/';
    final encodedRoot = _encodePath(site.contentBasePath);
    final bookBase = encodedRoot.isEmpty ? repoBase : '$repoBase$encodedRoot/';
    final coverUrl = site.coverPath == null || site.coverPath!.trim().isEmpty
        ? null
        : '$repoBase${_encodePath(site.coverPath!.replaceAll('\\', '/'))}';
    await _json(request, {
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
    });
  }

  Future<void> _serveBookPage(HttpRequest request) async {
    final site = _site;
    if (site == null) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final requested =
        request.uri.queryParameters['path'] ??
        request.uri.queryParameters['route'];
    if (requested == null || requested.trim().isEmpty) {
      await _plain(request, HttpStatus.badRequest, 'Missing page path');
      return;
    }
    final page = site.pageForPath(requested) ?? site.pageForRoute(requested);
    if (page == null) {
      await _plain(request, HttpStatus.notFound, 'Page not found');
      return;
    }
    final text = await _readBookText(page);
    final index = site.pages.indexOf(page);
    final previous = index > 0 ? site.pages[index - 1] : null;
    final next = index >= 0 && index < site.pages.length - 1
        ? site.pages[index + 1]
        : null;
    final repoBase = '$origin/repo/';
    final encodedDir = _encodePath(
      p.url.dirname(page.path) == '.' ? '' : p.url.dirname(page.path),
    );
    final noteBase = encodedDir.isEmpty ? repoBase : '$repoBase$encodedDir/';
    final encodedRoot = _encodePath(site.contentBasePath);
    final bookBase = encodedRoot.isEmpty ? repoBase : '$repoBase$encodedRoot/';
    if (text == null) {
      // The chapter is still part of the book list (for example a file was
      // deleted by a pull). Return a structured placeholder instead of a
      // bare 404 so Pages mode can show recovery actions and keep progress.
      await _json(request, {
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
      });
      return;
    }
    await _json(request, {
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
    });
  }

  Future<void> _serveBookSearch(HttpRequest request) async {
    final site = _site;
    if (site == null) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final query = (request.uri.queryParameters['q'] ?? '').trim();
    if (query.isEmpty) {
      await _json(request, {
        'query': '',
        'results': const <Object>[],
        'truncated': false,
      });
      return;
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
    await _json(request, {
      'query': query,
      'results': results.take(50).toList(growable: false),
      'truncated': results.length > 50,
    });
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
    // 检索与渲染使用不同缓存：检索跳过 notebook base64 图片解码，渲染章节
    // 需要图片引用；两者互不污染（同一路径同一 stat 才命中）。
    final cacheKey = '${includeImages ? 'img' : 'txt'}:${page.path}';
    final cached = _bookTextCache[cacheKey];
    if (cached != null &&
        cached.modified == stat.modified &&
        cached.size == stat.size) {
      return cached;
    }
    try {
      String raw = decodeTextBytes(await file.readAsBytes());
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

  /// 仓库相对路径 → 仓库边界内的真实文件（防穿越与软链接逃逸）。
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

  Future<void> _json(HttpRequest request, Map<String, Object?> payload) async {
    final bytes = utf8.encode(jsonEncode(payload));
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType(
        'application',
        'json',
        charset: 'utf-8',
      )
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.set('X-Content-Type-Options', 'nosniff')
      ..contentLength = bytes.length;
    response.add(bytes);
    await response.close();
  }

  Future<void> _serveAsset(HttpRequest request, List<String> parts) async {
    if (parts.isEmpty || parts.any((s) => s.isEmpty || s == '..' || s == '.')) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final name = parts.join('/');
    if (name == 'ui.js') {
      final script =
          'window.__PULLREAD_LANG__ = ${jsonEncode(_lang)};\n'
          'window.__PULLREAD_UI__ = ${jsonEncode(_ui)};\n';
      final bytes = utf8.encode(script);
      final response = request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.parse(_assetTypes['.js']!)
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..headers.set('X-Content-Type-Options', 'nosniff')
        ..contentLength = bytes.length
        ..add(bytes);
      await response.close();
      return;
    }
    var bytes = _assetCache[name];
    if (bytes == null) {
      try {
        final data = await rootBundle.load('assets/reader/$name');
        bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        _assetCache[name] = bytes;
      } on Object {
        await _plain(request, HttpStatus.notFound, 'Not Found');
        return;
      }
    }
    final extension = p.url.extension(name).toLowerCase();
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(
        _assetTypes[extension] ?? 'application/octet-stream',
      )
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.set('X-Content-Type-Options', 'nosniff');
    if (extension == '.html') {
      // 只允许同源脚本；图片/媒体允许常见外链，方便 README 徽章与动图。
      response.headers.set(
        'Content-Security-Policy',
        "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
            "img-src 'self' data:; media-src 'self' http: https:; "
            "font-src 'self' data:; connect-src 'self'; frame-src 'none'; "
            "object-src 'none'; base-uri 'none'; form-action 'none'",
      );
    }
    response.contentLength = bytes.length;
    response.add(bytes);
    await response.close();
  }

  /// 远程图片代理：只接受 http/https URL，优先复用 [ImageDiskCache]。
  /// 下载失败返回 502（WebView 触发 img error -> 占位与重试）。
  Future<void> _serveRemoteImage(HttpRequest request) async {
    final url = (request.uri.queryParameters['url'] ?? '').trim();
    if (!isRemoteImageUrl(url)) {
      await _plain(request, HttpStatus.badRequest, 'Bad Request');
      return;
    }
    final force = request.uri.queryParameters['refresh'] == '1';
    final bytes = await fetchRemoteImageBytes(url, force: force);
    if (bytes == null || bytes.isEmpty) {
      await _plain(request, HttpStatus.badGateway, 'Image Unavailable');
      return;
    }
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(
        _sniffImageContentType(bytes, Uri.parse(url).path),
      )
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.set('X-Content-Type-Options', 'nosniff')
      ..contentLength = bytes.length;
    response.add(bytes);
    await response.close();
  }

  /// 按文件头嗅探图片类型；未知格式回退 URL 扩展名（如 svg/avif）。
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
    return _mediaTypes[ext] ?? 'application/octet-stream';
  }

  /// 独立 HTML/SVG 预览：仅提供白名单静态资源，按请求决定文档 CSP；
  /// HTML/SVG 文本统一解码为 UTF-8，使 GBK/UTF-16 等源文件也能正确预览。
  Future<void> _serveStandalonePreview(
    HttpRequest request,
    List<String> parts,
  ) async {
    if (_standaloneRelativePath == null) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    if (parts.isEmpty ||
        parts.any(
          (segment) =>
              segment.isEmpty ||
              segment == '.' ||
              segment == '..' ||
              segment.startsWith('.') ||
              segment.contains('/') ||
              segment.contains('\\'),
        )) {
      await _plain(request, HttpStatus.forbidden, 'Forbidden');
      return;
    }
    final relative = parts.join('/');
    final extension = p.posix.extension(relative).toLowerCase();
    final contentType = _standaloneAssetTypes[extension];
    if (contentType == null) {
      await _plain(request, HttpStatus.forbidden, 'Forbidden');
      return;
    }
    final file = await _safeRepoFile(relative);
    if (file == null) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    FileStat stat;
    try {
      stat = await file.stat();
    } on Object {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    if (stat.type != FileSystemEntityType.file) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final isMarkup =
        extension == '.html' || extension == '.htm' || extension == '.svg';
    Uint8List? decodedBytes;
    if (isMarkup) {
      try {
        final raw = await file.readAsBytes();
        String text;
        try {
          text = decodeTextBytes(raw);
        } on Object {
          text = utf8.decode(raw, allowMalformed: true);
        }
        decodedBytes = Uint8List.fromList(utf8.encode(text));
      } on Object {
        await _plain(request, HttpStatus.notFound, 'Not Found');
        return;
      }
    }
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(contentType)
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.set('X-Content-Type-Options', 'nosniff');
    if (isMarkup) {
      final allowScripts = request.uri.queryParameters['scripts'] == '1';
      response.headers.set(
        'Content-Security-Policy',
        standalonePreviewCsp(allowScripts: allowScripts),
      );
    }
    if (decodedBytes != null) {
      response.contentLength = decodedBytes.length;
      response.add(decodedBytes);
    } else {
      response.contentLength = stat.size;
      await response.addStream(file.openRead());
    }
    await response.close();
  }

  Future<void> _serveRepo(HttpRequest request, List<String> parts) async {
    if (parts.isEmpty) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    final extension = p.url.extension(parts.last).toLowerCase();
    final mediaType = _mediaTypes[extension];
    if (mediaType == null) {
      await _plain(request, HttpStatus.forbidden, 'Forbidden');
      return;
    }
    final relative = parts.join('/');
    final candidate = p.normalize(p.join(_repoRoot, relative));
    final rootPrefix = _repoRoot.endsWith(p.separator)
        ? _repoRoot
        : '$_repoRoot${p.separator}';
    if (candidate != _repoRoot && !candidate.startsWith(rootPrefix)) {
      await _plain(request, HttpStatus.forbidden, 'Forbidden');
      return;
    }
    final file = File(candidate);
    if (!await file.exists()) {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    // 软链接可能指向仓库外：以真实路径再校验一次边界。
    String canonical;
    try {
      canonical = await file.resolveSymbolicLinks();
    } on Object {
      await _plain(request, HttpStatus.notFound, 'Not Found');
      return;
    }
    if (canonical != _repoRoot && !canonical.startsWith(rootPrefix)) {
      await _plain(request, HttpStatus.forbidden, 'Forbidden');
      return;
    }
    final total = await file.length();
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    var start = 0;
    var end = total - 1;
    var partial = false;
    if (rangeHeader != null) {
      final range = _parseByteRange(rangeHeader, total);
      if (range == null) {
        final response = request.response
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..headers.contentType = ContentType('text', 'plain', charset: 'utf-8')
          ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total')
          ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
          ..headers.set('X-Content-Type-Options', 'nosniff');
        response.write('Range Not Satisfiable');
        await response.close();
        return;
      }
      start = range.start;
      end = range.end;
      partial = true;
    }
    final length = total == 0 ? 0 : end - start + 1;
    final response = request.response
      ..statusCode = partial ? HttpStatus.partialContent : HttpStatus.ok
      ..headers.contentType = ContentType.parse(mediaType)
      ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.set('X-Content-Type-Options', 'nosniff');
    if (partial) {
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
    }
    response.contentLength = length;
    if (length == 0) {
      await response.close();
      return;
    }
    await response.addStream(file.openRead(start, end + 1));
    await response.close();
  }

  /// 解析单段 `Range: bytes=…` 请求头（`start-end` / `start-` / `-suffix`）。
  ///
  /// 返回闭区间 `[start, end]`；格式非法、多段范围或落在文件之外时返回
  /// `null`，由调用方以 416 响应。
  static ({int start, int end})? _parseByteRange(String header, int total) {
    final match = RegExp(
      r'^\s*bytes\s*=\s*(\d*)-(\d*)\s*$',
      caseSensitive: false,
    ).firstMatch(header);
    if (match == null || total <= 0) return null;
    final startText = match.group(1)!;
    final endText = match.group(2)!;
    if (startText.isEmpty && endText.isEmpty) return null;
    if (startText.isEmpty) {
      final suffix = int.tryParse(endText);
      if (suffix == null || suffix <= 0) return null;
      return (start: max(0, total - suffix), end: total - 1);
    }
    final start = int.tryParse(startText);
    if (start == null || start < 0 || start >= total) return null;
    if (endText.isEmpty) return (start: start, end: total - 1);
    final end = int.tryParse(endText);
    if (end == null || end < start) return null;
    return (start: start, end: min(end, total - 1));
  }

  Future<void> _plain(HttpRequest request, int status, String message) async {
    final response = request.response
      ..statusCode = status
      ..headers.contentType = ContentType('text', 'plain', charset: 'utf-8')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(message);
    await response.close();
  }

  /// 逐段编码仓库相对路径（保留 `/`），用于拼进 URL。
  static String _encodePath(String relative) {
    if (relative.isEmpty) return '';
    return relative
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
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

/// [LocalReaderServer.retain] 返回的租约；重复释放无副作用。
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
