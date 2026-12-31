import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../i18n/app_strings.dart';
import '../notes/file_artifact.dart';
import '../notes/note_scanner.dart';
import '../utils/dir_size.dart';
import 'artifact_icon.dart';
import 'artifact_platform.dart';
import 'hex_view.dart';
import 'reader/local_reader_server.dart';
import 'reader/web_reader_labels.dart';

/// PDF、Office、音视频和其他二进制资产的只读查看页。
///
/// PDF、DOCX、XLSX/XLS/ODS and PPTX files use the bundled offline WebView
/// document viewer on mobile. Other artifacts try the system viewer (Android
/// Intent / iOS QuickLook) and always keep the paginated hex preview as a
/// fallback. Files are never modified; native viewers receive a read-only cache
/// copy.
class ArtifactViewerPage extends StatefulWidget {
  const ArtifactViewerPage({
    required this.note,
    this.supportsEmbeddedPreview,
    super.key,
  });

  final NoteFile note;

  /// Test override; defaults to Android/iOS.
  final bool? supportsEmbeddedPreview;

  @override
  State<ArtifactViewerPage> createState() => _ArtifactViewerPageState();
}

enum _ArtifactNotice { noViewer, platformUnsupported, failed }

class _ArtifactViewerPageState extends State<ArtifactViewerPage> {
  bool _opening = false;
  _ArtifactNotice? _notice;
  String? _noticeError;

  LocalReaderServer? _previewServer;
  WebViewController? _previewWeb;
  Timer? _previewTimer;
  bool _previewLoading = false;
  bool _previewStarted = false;
  String? _previewError;

  String get _fileName => widget.note.relativePath.split('/').last;

  String get _mimeType => mimeTypeForExtension(widget.note.extension);

  DocumentPreviewKind? get _previewKind =>
      documentPreviewKindForExtension(widget.note.extension);

  bool get _useEmbeddedPreview =>
      _previewKind != null &&
      (widget.supportsEmbeddedPreview ??
          (Platform.isAndroid || Platform.isIOS));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_useEmbeddedPreview) {
        unawaited(_bootPreview());
      } else {
        unawaited(_openWithSystem());
      }
    });
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    final server = _previewServer;
    _previewServer = null;
    if (server != null) unawaited(server.close());
    super.dispose();
  }

  Future<void> _bootPreview() async {
    if (_previewStarted) return;
    _previewStarted = true;
    final strings = context.strings;
    final background = Theme.of(context).colorScheme.surface;
    setState(() {
      _previewLoading = true;
      _previewError = null;
    });
    LocalReaderServer? server;
    try {
      server = await LocalReaderServer.startDocumentPreview(
        filePath: widget.note.absolutePath,
        fileName: _fileName,
        ui: webReaderUiLabels(strings),
        lang: webReaderLangTag(strings),
      );
      if (!mounted) {
        await server.close();
        return;
      }
      _previewServer = server;
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(background);
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            final origin = Uri.parse(server!.origin);
            if (uri.scheme == origin.scheme &&
                uri.host == origin.host &&
                uri.port == origin.port) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onPageFinished: (_) {
            if (!mounted) return;
            _previewTimer?.cancel();
            setState(() => _previewLoading = false);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true || !mounted) return;
            _previewTimer?.cancel();
            setState(() {
              _previewLoading = false;
              _previewError = strings(
                'artifact.previewFailed',
                args: {'error': error.description},
              );
            });
          },
        ),
      );
      if (!mounted) {
        await server.close();
        return;
      }
      _previewWeb = web;
      _previewTimer = Timer(const Duration(seconds: 25), () {
        if (!mounted || !_previewLoading) return;
        setState(() {
          _previewLoading = false;
          _previewError = strings(
            'artifact.previewFailed',
            args: {'error': strings('artifact.unknownError')},
          );
        });
      });
      await web.loadRequest(server.documentPreviewUri());
    } on Object catch (error) {
      if (server != null) await server.close();
      if (!mounted) return;
      _previewServer = null;
      _previewWeb = null;
      _previewStarted = false;
      setState(() {
        _previewLoading = false;
        _previewError = strings(
          'artifact.previewFailed',
          args: {'error': error},
        );
      });
    }
  }

  void _retryPreview() {
    _previewTimer?.cancel();
    final old = _previewServer;
    _previewServer = null;
    _previewWeb = null;
    _previewStarted = false;
    if (old != null) unawaited(old.close());
    setState(() {
      _previewLoading = true;
      _previewError = null;
    });
    unawaited(_bootPreview());
  }

  Future<void> _openWithSystem() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _notice = null;
      _noticeError = null;
    });
    final result = await openArtifactWithSystemViewer(
      path: widget.note.absolutePath,
      fileName: _fileName,
      mimeType: _mimeType,
    );
    if (!mounted) return;
    setState(() {
      _opening = false;
      switch (result.status) {
        case ArtifactOpenStatus.opened:
          _notice = null;
          _noticeError = null;
        case ArtifactOpenStatus.noViewer:
          _notice = _ArtifactNotice.noViewer;
          _noticeError = null;
        case ArtifactOpenStatus.unsupported:
          _notice = _ArtifactNotice.platformUnsupported;
          _noticeError = null;
        case ArtifactOpenStatus.failed:
          _notice = _ArtifactNotice.failed;
          _noticeError = result.error;
      }
    });
  }

  Widget _buildSummary(ThemeData theme) {
    final strings = context.strings;
    final extension = widget.note.extension;
    final formatLabel = extension.isEmpty
        ? strings('artifact.unknownFormat')
        : extension.substring(1).toUpperCase();
    final meta = strings(
      'artifact.metaLine',
      args: {
        'format': formatLabel,
        'size': formatBytes(widget.note.sizeBytes),
        'mime': _mimeType,
      },
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    artifactIconForExtension(extension),
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('artifact-open-external'),
              onPressed: _opening ? null : _openWithSystem,
              icon: _opening
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.open_in_new),
              label: Text(
                strings(
                  _opening ? 'artifact.opening' : 'artifact.openWithSystem',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotice(ThemeData theme) {
    final notice = _notice;
    if (notice == null) return const SizedBox.shrink();
    final strings = context.strings;
    final (
      IconData icon,
      String text,
      Color background,
      Color foreground,
    ) = switch (notice) {
      _ArtifactNotice.noViewer => (
        Icons.info_outline,
        strings('artifact.noViewer'),
        theme.colorScheme.secondaryContainer,
        theme.colorScheme.onSecondaryContainer,
      ),
      _ArtifactNotice.platformUnsupported => (
        Icons.info_outline,
        strings('artifact.platformUnsupported'),
        theme.colorScheme.secondaryContainer,
        theme.colorScheme.onSecondaryContainer,
      ),
      _ArtifactNotice.failed => (
        Icons.error_outline,
        strings(
          'artifact.openFailed',
          args: {'error': _noticeError ?? strings('artifact.unknownError')},
        ),
        theme.colorScheme.errorContainer,
        theme.colorScheme.onErrorContainer,
      ),
    };
    return Container(
      key: const ValueKey('artifact-notice'),
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmbeddedPreview(ThemeData theme) {
    final strings = context.strings;
    final error = _previewError;
    return Scaffold(
      appBar: AppBar(
        title: Text(_fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const ValueKey('artifact-open-external-appbar'),
            tooltip: strings('artifact.openWithSystem'),
            icon: const Icon(Icons.open_in_new),
            onPressed: _opening ? null : _openWithSystem,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildNotice(theme),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: _previewWeb != null
                      ? WebViewWidget(controller: _previewWeb!)
                      : const SizedBox.shrink(),
                ),
                if (_previewLoading)
                  const Center(child: CircularProgressIndicator()),
                if (error != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 42,
                            color: theme.colorScheme.error,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            error,
                            key: const ValueKey('artifact-preview-error'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            key: const ValueKey('artifact-preview-retry'),
                            onPressed: _retryPreview,
                            icon: const Icon(Icons.refresh),
                            label: Text(strings('reader.retry')),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _opening ? null : _openWithSystem,
                            icon: const Icon(Icons.open_in_new),
                            label: Text(strings('artifact.openWithSystem')),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    if (_useEmbeddedPreview) {
      return _buildEmbeddedPreview(theme);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(_fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const ValueKey('artifact-open-external-appbar'),
            tooltip: strings('artifact.openWithSystem'),
            icon: const Icon(Icons.open_in_new),
            onPressed: _opening ? null : _openWithSystem,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildSummary(theme),
          _buildNotice(theme),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
            child: Row(
              children: [
                Icon(
                  Icons.data_object,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  strings('artifact.hexPreview'),
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
          ),
          Expanded(child: HexView(path: widget.note.absolutePath)),
        ],
      ),
    );
  }
}
