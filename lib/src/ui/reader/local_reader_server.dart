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

part 'local_reader_server_sources.dart';
part 'local_reader_server_data.dart';
part 'local_reader_server_media.dart';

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
    bool snippet = false,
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
        if (snippet) 'snippet': '1',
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
      routes: {'img': _remoteImageResponse},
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
}
