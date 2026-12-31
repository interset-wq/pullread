import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';
import '../utils/dir_size.dart';
import '../utils/text_encoding.dart';
import 'code_view.dart';
import 'reader/local_reader_server.dart';
import 'reader/standalone_preview_policy.dart';
import 'text_format_labels.dart';

/// 独立 `.html` / `.htm` / `.svg` 文件预览页：预览与源码切换。
///
/// 预览通过本地回环服务只读提供文件及白名单静态资源，脚本默认禁用；
/// 用户可对当前文件显式允许 JavaScript（关闭页面后失效）。主框架导航被
/// 限制在预览服务内，外部链接交给系统浏览器/应用打开。
class StandalonePreviewPage extends StatefulWidget {
  const StandalonePreviewPage({
    required this.repoRoot,
    required this.note,
    super.key,
  });

  final String repoRoot;
  final NoteFile note;

  @override
  State<StandalonePreviewPage> createState() => _StandalonePreviewPageState();
}

class _StandalonePreviewPageState extends State<StandalonePreviewPage> {
  static const int _maxSourceBytes = 5 * 1024 * 1024;

  late final bool _webSupported;
  bool _showSource = false;
  bool _allowScripts = false;
  bool _previewBootStarted = false;
  bool _previewLoading = true;
  Color _previewBackground = const Color(0xFFFFFFFF);
  String? _previewError;
  LocalReaderServer? _server;
  WebViewController? _web;
  Timer? _loadTimer;

  bool _sourceLoading = true;
  String? _sourceError;
  String _sourceText = '';
  bool _sourceTruncated = false;
  int _totalBytes = 0;
  TextFileEncoding _encoding = TextFileEncoding.utf8;
  TextLineEnding _lineEnding = TextLineEnding.none;

  String get _baseName => widget.note.relativePath.split('/').last;

  @override
  void initState() {
    super.initState();
    _webSupported = Platform.isAndroid || Platform.isIOS;
    _showSource = !_webSupported;
    unawaited(_loadSource());
    if (_webSupported) unawaited(_bootPreview());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _previewBackground = Theme.of(context).colorScheme.surface;
  }

  @override
  void dispose() {
    _loadTimer?.cancel();
    final server = _server;
    if (server != null) unawaited(server.close());
    super.dispose();
  }

  Future<void> _loadSource() async {
    try {
      final file = File(widget.note.absolutePath);
      final total = await file.length();
      final limit = total > _maxSourceBytes ? _maxSourceBytes : total;
      Uint8List bytes;
      if (limit <= 0) {
        bytes = Uint8List(0);
      } else {
        final raf = await file.open();
        try {
          bytes = await raf.read(limit);
        } finally {
          await raf.close();
        }
      }
      final encoding = detectTextEncoding(bytes);
      String text;
      try {
        text = decodeTextBytes(bytes);
      } on Object {
        text = utf8.decode(bytes, allowMalformed: true);
      }
      if (!mounted) return;
      setState(() {
        _sourceLoading = false;
        _sourceError = null;
        _sourceText = text;
        _sourceTruncated = total > _maxSourceBytes;
        _totalBytes = total;
        _encoding = encoding;
        _lineEnding = detectLineEnding(text);
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _sourceLoading = false;
        _sourceError = e.toString();
      });
    }
  }

  Future<void> _bootPreview() async {
    if (_previewBootStarted) return;
    _previewBootStarted = true;
    try {
      final server = await LocalReaderServer.startStandalonePreview(
        repoRoot: widget.repoRoot,
        relativePath: widget.note.relativePath,
      );
      if (!mounted) {
        await server.close();
        return;
      }
      _server = server;
      final web = WebViewController();
      await web.setJavaScriptMode(
        _allowScripts ? JavaScriptMode.unrestricted : JavaScriptMode.disabled,
      );
      await web.setBackgroundColor(_previewBackground);
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            switch (standalonePreviewNavigation(
              uri,
              previewRoot: server.standalonePreviewRootUri,
              isMainFrame: request.isMainFrame,
            )) {
              case StandalonePreviewNavigation.allow:
                return NavigationDecision.navigate;
              case StandalonePreviewNavigation.openExternal:
                unawaited(_launchExternal(uri));
                return NavigationDecision.prevent;
              case StandalonePreviewNavigation.block:
                return NavigationDecision.prevent;
            }
          },
          onPageFinished: (_) {
            if (!mounted) return;
            _loadTimer?.cancel();
            setState(() => _previewLoading = false);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true || !mounted) return;
            _loadTimer?.cancel();
            setState(() {
              _previewLoading = false;
              _previewError = context.s(
                'reader.pageLoadFailed',
                args: {'message': error.description},
              );
            });
          },
        ),
      );
      if (!mounted) {
        await server.close();
        return;
      }
      _web = web;
      await _loadPreviewDocument(server, web);
    } on Object catch (e) {
      if (!mounted) return;
      final server = _server;
      _server = null;
      _web = null;
      _previewBootStarted = false;
      _loadTimer?.cancel();
      if (server != null) unawaited(server.close());
      setState(() {
        _previewLoading = false;
        _previewError = context.s(
          'reader.pageLoadFailed',
          args: {'message': e},
        );
      });
    }
  }

  Future<void> _loadPreviewDocument(
    LocalReaderServer server,
    WebViewController web,
  ) async {
    _loadTimer?.cancel();
    _loadTimer = Timer(const Duration(seconds: 20), () {
      if (!mounted || !_previewLoading) return;
      setState(() {
        _previewLoading = false;
        _previewError = context.s('reader.pageLoadTimeout');
      });
    });
    await web.loadRequest(
      server.standalonePreviewUri(allowScripts: _allowScripts),
    );
  }

  void _retryPreview() {
    _loadTimer?.cancel();
    final old = _server;
    _server = null;
    _web = null;
    _previewBootStarted = false;
    if (old != null) unawaited(old.close());
    setState(() {
      _previewLoading = true;
      _previewError = null;
    });
    unawaited(_bootPreview());
  }

  Future<void> _setScripts(bool allow) async {
    final server = _server;
    final web = _web;
    if (server == null || web == null) return;
    setState(() {
      _allowScripts = allow;
      _previewLoading = true;
      _previewError = null;
    });
    try {
      await web.setJavaScriptMode(
        allow ? JavaScriptMode.unrestricted : JavaScriptMode.disabled,
      );
      await _loadPreviewDocument(server, web);
    } on Object catch (e) {
      if (!mounted) return;
      _loadTimer?.cancel();
      setState(() {
        _previewLoading = false;
        _previewError = context.s(
          'reader.pageLoadFailed',
          args: {'message': e},
        );
      });
    }
  }

  Future<void> _toggleScripts() async {
    if (_allowScripts) {
      await _setScripts(false);
      return;
    }
    final allow = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.s('code.allowScriptsTitle')),
        content: Text(context.s('code.allowScriptsBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.s('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey('preview-scripts-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.s('code.allowScripts')),
          ),
        ],
      ),
    );
    if (allow != true || !mounted) return;
    await _setScripts(true);
  }

  Future<void> _launchExternal(Uri uri) async {
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        _hint('reader.noAppForLink');
      }
    } on Object {
      _hint('reader.openLinkFailed');
    }
  }

  void _hint(String key) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.s(key))));
  }

  Widget _buildPreview(ThemeData theme) {
    final error = _previewError;
    final web = _web;
    Widget content;
    if (error != null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 36,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              SelectableText(
                error,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _retryPreview,
                icon: const Icon(Icons.refresh),
                label: Text(context.s('reader.retry')),
              ),
            ],
          ),
        ),
      );
    } else if (web == null) {
      content = const Center(child: CircularProgressIndicator());
    } else {
      content = Stack(
        children: [
          Positioned.fill(child: WebViewWidget(controller: web)),
          if (_previewLoading)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x66000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      );
    }
    return Column(
      children: [
        if (web != null && error == null) _buildScriptBanner(theme),
        Expanded(child: content),
      ],
    );
  }

  Widget _buildScriptBanner(ThemeData theme) {
    final enabled = _allowScripts;
    final fg = enabled
        ? theme.colorScheme.onTertiaryContainer
        : theme.colorScheme.onSecondaryContainer;
    return Material(
      key: const ValueKey('preview-script-banner'),
      color: enabled
          ? theme.colorScheme.tertiaryContainer
          : theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
        child: Row(
          children: [
            Icon(
              enabled ? Icons.javascript : Icons.lock_outline,
              size: 16,
              color: fg,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                context.s(
                  enabled
                      ? 'code.scriptsEnabledBanner'
                      : 'code.scriptsDisabledBanner',
                ),
                style: theme.textTheme.bodySmall?.copyWith(color: fg),
              ),
            ),
            TextButton(
              key: const ValueKey('preview-script-toggle'),
              style: TextButton.styleFrom(foregroundColor: fg),
              onPressed: _toggleScripts,
              child: Text(
                context.s(
                  enabled ? 'code.turnOffScripts' : 'code.allowScripts',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSource(ThemeData theme) {
    if (_sourceLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _sourceError;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.s('code.readFailed', args: {'error': error}),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final code = CodeView(
      content: _sourceText,
      language: 'xml',
      sizeLabel: _sourceTruncated
          ? context.s('code.first5Mb')
          : formatBytes(_totalBytes),
      encodingLabel: encodingDisplayName(context, _encoding),
      lineEndingLabel: lineEndingDisplayName(context, _lineEnding),
    );
    if (!_sourceTruncated) return code;
    return Column(
      children: [
        Container(
          key: const ValueKey('preview-source-truncated'),
          width: double.infinity,
          color: theme.colorScheme.secondaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            context.s(
              'code.truncatedBanner',
              args: {'size': formatBytes(_totalBytes)},
            ),
            style: theme.textTheme.bodySmall,
          ),
        ),
        Expanded(child: code),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_baseName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_webSupported)
            IconButton(
              key: const ValueKey('preview-mode-toggle'),
              tooltip: context.s(_showSource ? 'code.preview' : 'code.source'),
              icon: Icon(_showSource ? Icons.visibility_outlined : Icons.code),
              onPressed: () => setState(() => _showSource = !_showSource),
            ),
        ],
      ),
      body: _webSupported
          ? Stack(
              children: [
                Positioned.fill(
                  child: Offstage(
                    offstage: _showSource,
                    child: _buildPreview(theme),
                  ),
                ),
                Positioned.fill(
                  child: Offstage(
                    offstage: !_showSource,
                    child: _buildSource(theme),
                  ),
                ),
              ],
            )
          : _buildSource(theme),
    );
  }
}
