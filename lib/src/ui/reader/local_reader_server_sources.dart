part of 'local_reader_server.dart';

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
