import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Web 阅读器的本地只读 HTTP 服务。
///
/// Android/iOS 的 WebView 不能可靠地直接通过 `file://` 读取仓库目录，
/// 相对路径图片也需要一个稳定的 origin。这里在回环地址上起一个随机端口
/// 的只读服务：
///
/// - `/t/<token>/reader/*`：离线打包的 `assets/reader/` 前端资源；
/// - `/t/<token>/api/note`：当前笔记正文（由 Dart 侧解析 front-matter/
///   notebook 后传入，前端只负责 Markdown/HTML 渲染）；
/// - `/t/<token>/repo/*`：当前仓库内的图片/音视频，带路径边界与扩展名
///   白名单，防止通过链接读到仓库外的文件。
///
/// URL 中的随机 token 阻止同机其他应用/浏览器猜测并读取笔记仓库。
class LocalReaderServer {
  LocalReaderServer._(
    this._server,
    this._token,
    this._repoRoot,
    this._document, {
    required String noteRelativePath,
  }) : _noteRelativePath = noteRelativePath,
       _noteDir = p.url.dirname(noteRelativePath) == '.'
           ? ''
           : p.url.dirname(noteRelativePath);

  final HttpServer _server;
  final String _token;
  final String _repoRoot;
  final _WebDocument _document;
  final String _noteRelativePath;
  final String _noteDir;

  final Map<String, Uint8List> _assetCache = {};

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
  }) {
    return Uri.parse('$origin/reader/index.html').replace(
      queryParameters: {
        'path': _noteRelativePath,
        'theme': dark ? 'dark' : 'light',
        'font': '$fontSize',
        'lh': lineHeight.toStringAsFixed(2),
        'margin': pageMargin.round().toString(),
        'progress': fraction.clamp(0.0, 1.0).toStringAsFixed(4),
        'heading': '$heading',
        if (anchor != null && anchor.isNotEmpty) 'anchor': anchor,
      },
    );
  }

  /// 启动服务。回环地址 + 端口 0 让系统分配空闲端口。
  static Future<LocalReaderServer> start({
    required String repoRoot,
    required String noteRelativePath,
    required String markdown,
    required String title,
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
      _WebDocument(markdown: markdown, title: title),
      noteRelativePath: noteRelativePath.replaceAll('\\', '/'),
    );
    server.listen(
      instance._handle,
      onError: (Object error) {
        // 单个请求的异常不应关掉整个阅读页；由 _handle 内部兜底。
      },
    );
    return instance;
  }

  Future<void> close() async {
    await _server.close(force: true);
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
          if (segments.length == 4 && segments[3] == 'note') {
            await _serveNote(request);
          } else {
            await _plain(request, HttpStatus.notFound, 'Not Found');
          }
          break;
        case 'repo':
          await _serveRepo(request, segments.sublist(3));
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
    final noteDir = _noteDir;
    final encodedDir = _encodePath(noteDir);
    final repoBase = '$origin/repo/';
    final noteBase = encodedDir.isEmpty ? repoBase : '$repoBase$encodedDir/';
    final payload = <String, Object>{
      'markdown': _document.markdown,
      'title': _document.title,
      'notePath': _noteRelativePath,
      'noteBaseUrl': noteBase,
      'repoBaseUrl': repoBase,
    };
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
            "img-src 'self' data: http: https:; media-src 'self' http: https:; "
            "font-src 'self' data:; connect-src 'self'; frame-src 'none'; "
            "object-src 'none'; base-uri 'none'; form-action 'none'",
      );
    }
    response.contentLength = bytes.length;
    response.add(bytes);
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
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(mediaType)
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.set('X-Content-Type-Options', 'nosniff');
    response.contentLength = await file.length();
    await response.addStream(file.openRead());
    await response.close();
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
  const _WebDocument({required this.markdown, required this.title});

  final String markdown;
  final String title;
}
