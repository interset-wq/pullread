import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../i18n/app_strings.dart';
import '../reader/reader_typography.dart';
import '../theme/app_prefs.dart';
import 'reader/local_reader_server.dart';
import 'reader/reader_bridge.dart';
import 'reader/web_reader_labels.dart';

/// Markdown 编辑器的预览视图：把编辑区当前（可能尚未保存）的 Markdown
/// 交给离线 WebView 前端渲染，和阅读页共用同一套 markdown-it / KaTeX /
/// highlight.js / Mermaid 资源与排版设置。
class MarkdownPreview extends StatefulWidget {
  const MarkdownPreview({
    required this.markdown,
    required this.title,
    required this.repoRoot,
    required this.relativePath,
    super.key,
  });

  final String markdown;
  final String title;
  final String repoRoot;
  final String relativePath;

  @override
  State<MarkdownPreview> createState() => _MarkdownPreviewState();
}

class _MarkdownPreviewState extends State<MarkdownPreview> {
  LocalReaderServer? _server;
  WebViewController? _web;
  ReaderBridge? _bridge;
  StreamSubscription<ReaderPageEvent>? _bridgeEvents;
  String _originPrefix = '';
  Timer? _loadTimer;
  bool _bootStarted = false;
  bool _loading = true;
  String? _error;

  bool get _webSupported =>
      Platform.isAndroid || Platform.isIOS || WebViewPlatform.instance != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bootStarted && _webSupported) {
      _bootStarted = true;
      unawaited(_boot());
    }
  }

  void _releaseBridge() {
    final old = _bridge;
    _bridge = null;
    final events = _bridgeEvents;
    _bridgeEvents = null;
    if (events != null) unawaited(events.cancel());
    if (old != null) unawaited(old.dispose());
  }

  @override
  void dispose() {
    _loadTimer?.cancel();
    _releaseBridge();
    final server = _server;
    if (server != null) unawaited(server.close());
    super.dispose();
  }

  double _effectiveFontSize(BuildContext context) {
    final prefs = AppPrefs.instance;
    final base = prefs?.readingFontSize ?? 16;
    final multiplier = prefs?.textScaleMultiplier ?? 1.0;
    final scaler = MediaQuery.textScalerOf(context);
    final scale = (scaler.scale(16) / 16).clamp(0.5, 3.0);
    return (base * scale * multiplier).clamp(12.0, 48.0);
  }

  Future<void> _boot() async {
    final strings = context.strings;
    final theme = Theme.of(context);
    final prefs = AppPrefs.instance;
    final typography = ReaderTypographyStore.resolve(
      global: prefs?.globalTypography ?? ReaderTypography.defaults,
      repoRoot: widget.repoRoot,
    );
    final fontSize = _effectiveFontSize(context).round();
    LocalReaderServer? server;
    try {
      server = await LocalReaderServer.start(
        repoRoot: widget.repoRoot,
        noteRelativePath: widget.relativePath,
        markdown: widget.markdown,
        title: widget.title,
        ui: webReaderUiLabels(strings),
        lang: webReaderLangTag(strings),
      );
      if (!mounted) {
        await server.close();
        return;
      }
      _server = server;
      _originPrefix = '${server.origin}/';
      final uri = server.documentUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: fontSize,
        lineHeight: prefs?.lineHeight ?? 1.75,
        pageMargin: prefs?.pageMargin ?? 16,
        fraction: 0,
        heading: -1,
        fontFamily: typography.fontFamily,
        textAlign: typography.align,
        paragraphSpacing: typography.paragraphSpacing,
        paragraphIndent: typography.paragraphIndent,
      );
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(theme.colorScheme.surface);
      _releaseBridge();
      final bridge = ReaderBridge(
        evaluate: (script) => web.runJavaScript(script),
      );
      _bridge = bridge;
      _bridgeEvents = bridge.events.listen(_onBridgeEvent);
      await web.addJavaScriptChannel(
        bridge.channelName,
        onMessageReceived: (message) => bridge.handleMessage(message.message),
      );
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (request.isMainFrame &&
                _originPrefix.isNotEmpty &&
                !request.url.startsWith(_originPrefix)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true) return;
            _fail(
              context.s(
                'reader.pageLoadFailed',
                args: {'message': error.description},
              ),
            );
          },
        ),
      );
      if (!mounted) {
        await server.close();
        return;
      }
      _web = web;
      _loadTimer?.cancel();
      _loadTimer = Timer(const Duration(seconds: 20), () {
        if (mounted && _loading) {
          _fail(context.s('reader.pageLoadTimeout'));
        }
      });
      if (mounted) {
        setState(() {
          _loading = true;
          _error = null;
        });
      }
      await web.loadRequest(uri);
    } on Object catch (e) {
      if (!mounted) {
        if (server != null) unawaited(server.close());
        return;
      }
      final failedServer = _server ?? server;
      _server = null;
      _web = null;
      if (failedServer != null) unawaited(failedServer.close());
      _fail(context.s('reader.pageLoadFailed', args: {'message': e}));
    }
  }

  void _onBridgeEvent(ReaderPageEvent event) {
    if (!mounted) return;
    final data = event.data;
    switch (event.type) {
      case 'ready':
        _loadTimer?.cancel();
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = null;
        });
      case 'error':
        final text = data['message'];
        _fail(
          text is String && text.trim().isNotEmpty
              ? text.trim()
              : context.s('reader.webRenderFailed'),
        );
      case 'copy':
        final text = data['text'];
        if (text is String && text.isNotEmpty) {
          unawaited(Clipboard.setData(ClipboardData(text: text)));
        }
    }
  }

  void _fail(String message) {
    _loadTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = message;
    });
  }

  void _retry() {
    _loadTimer?.cancel();
    _releaseBridge();
    final old = _server;
    _server = null;
    _web = null;
    if (old != null) unawaited(old.close());
    setState(() {
      _loading = true;
      _error = null;
    });
    _bootStarted = true;
    unawaited(_boot());
  }

  Widget _buildError(ThemeData theme, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 36, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            SelectableText(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: Text(context.s('reader.retry')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_webSupported) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.s('code.previewUnavailable'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    final error = _error;
    if (error != null) return _buildError(theme, error);
    final web = _web;
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Stack(
        children: [
          if (web != null)
            Positioned.fill(
              child: WebViewWidget(
                key: const ValueKey('editor-preview-webview'),
                controller: web,
              ),
            ),
          if (_loading)
            const Positioned.fill(
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

/// Renders a markdown string with the same offline WebView reader frontend.
class MarkdownSnippet extends StatefulWidget {
  const MarkdownSnippet({required this.markdown, this.title = '', super.key});

  final String markdown;
  final String title;

  @override
  State<MarkdownSnippet> createState() => _MarkdownSnippetState();
}

class _MarkdownSnippetState extends State<MarkdownSnippet> {
  String? _repoRoot;

  bool get _webSupported =>
      Platform.isAndroid || Platform.isIOS || WebViewPlatform.instance != null;

  @override
  void initState() {
    super.initState();
    if (_webSupported) unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final dir = await Directory.systemTemp.createTemp('pullread_ai_');
    if (!mounted) {
      try {
        await dir.delete(recursive: true);
      } on Object {
        // Ignore cleanup failure.
      }
      return;
    }
    setState(() => _repoRoot = dir.path);
  }

  @override
  void dispose() {
    final root = _repoRoot;
    if (root != null) {
      unawaited(() async {
        try {
          await Directory(root).delete(recursive: true);
        } on Object {
          // Ignore cleanup failure.
        }
      }());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_webSupported) {
      return SelectableText(
        widget.markdown,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.65),
      );
    }
    final root = _repoRoot;
    if (root == null) {
      return const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return MarkdownPreview(
      markdown: widget.markdown,
      title: widget.title,
      repoRoot: root,
      relativePath: 'ai.md',
    );
  }
}
