import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../git/repo_meta.dart';
import '../../notes/note_scanner.dart';
import '../../theme/app_prefs.dart';
import '../../utils/uri_text.dart';
import '../open_note.dart';
import 'local_reader_server.dart';
import 'reader_controller.dart';

/// 实验性 Web 渲染阅读页：正文交给离线打包的 markdown-it + DOMPurify +
/// highlight.js + KaTeX，Flutter 只保留标题栏、目录、查找与进度桥。
///
/// 这是 PoC，不替换原生 [ReaderPane]：入口在原生阅读器菜单里，用户可随时
/// 返回对照。仓库文件通过 [LocalReaderServer] 的随机 token + 回环地址读取，
/// 不申请额外的文件访问权限。
class WebReaderPage extends StatefulWidget {
  const WebReaderPage({
    required this.note,
    required this.repoRoot,
    this.initialAnchor,
    super.key,
  });

  final NoteFile note;
  final String repoRoot;

  /// 从仓库内 `#anchor` 链接跳转进来时直接定位的标题 id。
  final String? initialAnchor;

  @override
  State<WebReaderPage> createState() => _WebReaderPageState();
}

class _WebReaderPageState extends State<WebReaderPage> {
  LocalReaderServer? _server;
  WebViewController? _web;
  String _originPrefix = '';
  Timer? _readyTimer;
  Timer? _findDebounce;

  bool _loading = true;
  String? _error;
  String _title = '';
  List<_WebTocEntry> _toc = const [];
  double _fraction = 0;
  int _heading = -1;
  bool _manualScroll = false;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  bool _findOpen = false;
  int _findTotal = 0;
  int _findIndex = 0;
  final TextEditingController _findController = TextEditingController();
  final FocusNode _findFocus = FocusNode();

  bool? _lastDark;

  @override
  void initState() {
    super.initState();
    _title = widget.note.fileName;
    unawaited(_boot());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_lastDark != null && _lastDark != dark && _web != null) {
      unawaited(_evaluate('window.reader && window.reader.setTheme($dark)'));
    }
    _lastDark = dark;
  }

  Future<void> _boot() async {
    _readyTimer?.cancel();
    _closeOldServer();
    _server = null;
    final controller = ReaderController(
      note: widget.note,
      repoRoot: widget.repoRoot,
    );
    try {
      final markdown = await controller.load(normalizeHtml: false);
      if (!mounted) return;
      final (fraction, heading) = RepoMeta.readProgressInfo(
        widget.repoRoot,
        widget.note.relativePath,
      );
      final server = await LocalReaderServer.start(
        repoRoot: widget.repoRoot,
        noteRelativePath: widget.note.relativePath,
        markdown: markdown,
        title: controller.displayTitle,
      );
      if (!mounted) {
        await server.close();
        return;
      }
      final theme = Theme.of(context);
      final uri = server.documentUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: (AppPrefs.instance?.readingFontSize ?? 16).round(),
        fraction: fraction,
        heading: heading ?? -1,
        anchor: widget.initialAnchor,
      );
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(theme.colorScheme.surface);
      await web.addJavaScriptChannel('Reader', onMessageReceived: _onJsMessage);
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            // 不允许页面自行离开本地文档；正文里的链接统一走 JS 桥。
            if (request.isMainFrame &&
                _originPrefix.isNotEmpty &&
                !request.url.startsWith(_originPrefix)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              final message = error.description;
              setState(() {
                _loading = false;
                _error = '页面加载失败：$message';
              });
            }
          },
        ),
      );
      _server = server;
      _originPrefix = '${server.origin}/';
      _web = web;
      _title = controller.displayTitle;
      _readyTimer = Timer(const Duration(seconds: 20), () {
        if (mounted && _loading) {
          setState(() {
            _loading = false;
            _error = '页面加载超时，请重试。';
          });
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
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法打开 Web 阅读器：$e';
      });
    }
  }

  /// 旧服务由 [_boot] 重试时替换；单独抽成扩展点避免把 dispose 的异步
  /// 清理塞进 setState 流程。
  void _closeOldServer() {
    final old = _server;
    if (old != null) unawaited(old.close());
  }

  Future<void> _retry() async {
    _closeOldServer();
    _server = null;
    _web = null;
    setState(() {
      _loading = true;
      _error = null;
      _toc = const [];
    });
    await _boot();
  }

  @override
  void dispose() {
    _readyTimer?.cancel();
    _findDebounce?.cancel();
    _findController.dispose();
    _findFocus.dispose();
    if (_manualScroll) _saveProgress(force: true);
    final server = _server;
    if (server != null) unawaited(server.close());
    super.dispose();
  }

  void _onJsMessage(JavaScriptMessage message) {
    if (!mounted) return;
    Object? decoded;
    try {
      decoded = jsonDecode(message.message);
    } on Object {
      return;
    }
    if (decoded is! Map) return;
    final data = decoded;
    switch (data['type']) {
      case 'ready':
        _readyTimer?.cancel();
        final rawToc = data['toc'];
        final toc = <_WebTocEntry>[];
        if (rawToc is List) {
          for (final item in rawToc) {
            if (item is! Map) continue;
            final id = item['id'];
            if (id is! String || id.isEmpty) continue;
            toc.add(
              _WebTocEntry(
                level: (item['level'] as num?)?.toInt() ?? 1,
                text: (item['text'] as String?)?.trim() ?? '',
                id: id,
              ),
            );
          }
        }
        final title = data['title'];
        setState(() {
          _loading = false;
          _error = null;
          _toc = toc;
          if (title is String && title.trim().isNotEmpty) {
            _title = title.trim();
          }
        });
        _sendAppearance();
      case 'toc':
        // 当前版本 ready 已带目录；保留增量消息兼容后续扩展。
        break;
      case 'scroll':
        final fraction = (data['fraction'] as num?)?.toDouble();
        if (fraction == null) break;
        _fraction = fraction.clamp(0.0, 1.0);
        _heading = (data['heading'] as num?)?.toInt() ?? -1;
        if (data['manual'] == true) {
          _manualScroll = true;
          _saveProgress();
        }
      case 'link':
        final href = data['href'];
        if (href is String) unawaited(_openLink(href));
      case 'findResult':
        if (!mounted) break;
        setState(() {
          _findTotal = (data['total'] as num?)?.toInt() ?? 0;
          _findIndex = (data['index'] as num?)?.toInt() ?? 0;
        });
      case 'error':
        final text = data['message'];
        setState(() {
          _loading = false;
          _error = text is String && text.trim().isNotEmpty
              ? text.trim()
              : 'Web 渲染失败';
        });
    }
  }

  void _sendAppearance() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    _lastDark = dark;
    final size = (AppPrefs.instance?.readingFontSize ?? 16).round();
    unawaited(_evaluate('window.reader && window.reader.setTheme($dark)'));
    unawaited(_evaluate('window.reader && window.reader.setFontSize($size)'));
  }

  Future<void> _evaluate(String script) async {
    final web = _web;
    if (web == null) return;
    try {
      await web.runJavaScript(script);
    } on Object {
      // 页面尚未 ready 或已经销毁：下一次消息会补上。
    }
  }

  void _saveProgress({bool force = false}) {
    if (!_manualScroll) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSave).inMilliseconds < 1200) return;
    _lastSave = now;
    try {
      RepoMeta.saveProgressInfo(
        widget.repoRoot,
        widget.note.relativePath,
        _fraction,
        _heading >= 0 ? _heading : null,
      );
    } on Object {
      // 仓库被删除/切走时静默失败，不打断阅读。
    }
  }

  Future<void> _openLink(String href) async {
    final raw = href.trim();
    if (raw.isEmpty) return;
    if (raw.startsWith('#')) {
      await _evaluate(
        'window.reader && window.reader.scrollToId(${jsonEncode(raw.substring(1))})',
      );
      return;
    }
    final uri = Uri.tryParse(raw);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (raw.startsWith('//')) {
      await _launchExternal(Uri.parse('https:$raw'));
      return;
    }
    if (scheme == 'http' || scheme == 'https') {
      await _launchExternal(uri!);
      return;
    }
    if (scheme == 'mailto' || scheme == 'tel' || scheme == 'sms') {
      await _launchExternal(uri!);
      return;
    }
    if (scheme.isNotEmpty || raw.startsWith('data:')) return;

    final target = _resolveRepoPath(raw);
    if (target == null) {
      _hint('链接目标不在当前仓库内');
      return;
    }
    var file = File(target);
    if (!file.existsSync() && Directory(target).existsSync()) {
      for (final name in const ['README.md', 'index.md', 'readme.md']) {
        final candidate = File(p.join(target, name));
        if (candidate.existsSync()) {
          file = candidate;
          break;
        }
      }
    }
    if (!file.existsSync()) {
      _hint('链接目标不存在：${p.basename(target)}');
      return;
    }
    final hash = raw.indexOf('#');
    final anchor = hash < 0
        ? null
        : decodeUriPathLenient(raw.substring(hash + 1));
    final ext = p.extension(file.path).toLowerCase();
    if (ext == '.md' || ext == '.mdx' || ext == '.ipynb') {
      final stat = file.statSync();
      final note = NoteFile(
        relativePath: p
            .relative(file.path, from: widget.repoRoot)
            .replaceAll('\\', '/'),
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      );
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => WebReaderPage(
            note: note,
            repoRoot: widget.repoRoot,
            initialAnchor: anchor,
          ),
        ),
      );
      return;
    }
    final stat = file.statSync();
    final note = NoteFile(
      relativePath: p
          .relative(file.path, from: widget.repoRoot)
          .replaceAll('\\', '/'),
      absolutePath: file.path,
      modified: stat.modified,
      sizeBytes: stat.size,
    );
    if (!mounted) return;
    await openNoteFile(context, repoRoot: widget.repoRoot, note: note);
  }

  Future<void> _launchExternal(Uri uri) async {
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        _hint('当前设备没有能打开此链接的应用');
      }
    } on Object {
      _hint('打开链接失败');
    }
  }

  void _hint(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String? _resolveRepoPath(String href) {
    var pathPart = href;
    final hash = pathPart.indexOf('#');
    if (hash >= 0) pathPart = pathPart.substring(0, hash);
    final query = pathPart.indexOf('?');
    if (query >= 0) pathPart = pathPart.substring(0, query);
    if (pathPart.isEmpty) return null;
    final decoded = decodeUriPathLenient(pathPart);
    final noteRel = widget.note.relativePath.replaceAll('\\', '/');
    final baseDir = decoded.startsWith('/') ? '' : p.url.dirname(noteRel);
    final rel = p.url.normalize(
      p.url.join(
        baseDir == '.' ? '' : baseDir,
        decoded.replaceFirst(RegExp(r'^/+'), ''),
      ),
    );
    if (rel == '..' || rel.startsWith('../')) return null;
    final root = p.normalize(widget.repoRoot);
    final target = p.normalize(
      p.joinAll([root, ...rel.split('/').where((s) => s.isNotEmpty)]),
    );
    final prefix = root.endsWith(p.separator) ? root : '$root${p.separator}';
    if (target != root && !target.startsWith(prefix)) return null;
    return target;
  }

  void _toggleFind() {
    if (_findOpen) {
      _closeFind();
      return;
    }
    setState(() => _findOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _findFocus.requestFocus();
    });
  }

  void _closeFind() {
    _findDebounce?.cancel();
    _findController.clear();
    unawaited(_evaluate('window.reader && window.reader.clearFind()'));
    setState(() {
      _findOpen = false;
      _findTotal = 0;
      _findIndex = 0;
    });
  }

  void _onFindChanged(String value) {
    _findDebounce?.cancel();
    _findDebounce = Timer(const Duration(milliseconds: 220), () {
      final query = value.trim();
      if (query.isEmpty) {
        unawaited(_evaluate('window.reader && window.reader.clearFind()'));
        if (mounted) {
          setState(() {
            _findTotal = 0;
            _findIndex = 0;
          });
        }
        return;
      }
      unawaited(
        _evaluate('window.reader && window.reader.find(${jsonEncode(query)})'),
      );
    });
  }

  void _findNext(int direction) {
    unawaited(_evaluate('window.reader && window.reader.findNext($direction)'));
  }

  Future<void> _showToc() async {
    if (_toc.isEmpty) {
      _hint('这篇文档没有标题');
      return;
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final theme = Theme.of(context);
        final height = MediaQuery.sizeOf(context).height * 0.72;
        return SafeArea(
          child: SizedBox(
            height: height,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    '目录 · ${_toc.length} 项',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _toc.length,
                    itemBuilder: (context, index) {
                      final item = _toc[index];
                      final indent = (item.level - 1).clamp(0, 5) * 14.0;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.only(
                          left: 20 + indent,
                          right: 16,
                        ),
                        title: Text(
                          item.text.isEmpty ? '未命名标题' : item.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: item.level <= 2
                                ? FontWeight.w600
                                : FontWeight.w400,
                            fontSize: item.level <= 2 ? null : 13.5,
                          ),
                        ),
                        onTap: () => Navigator.pop(context, item.id),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null) {
      await _evaluate(
        'window.reader && window.reader.scrollToId(${jsonEncode(selected)})',
      );
    }
  }

  void _reload() {
    _readyTimer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    _readyTimer = Timer(const Duration(seconds: 20), () {
      if (mounted && _loading) {
        setState(() {
          _loading = false;
          _error = '页面加载超时，请重试。';
        });
      }
    });
    unawaited(_web?.reload() ?? Future<void>.value());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _title.isEmpty ? widget.note.fileName : _title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '网页渲染 · 实验',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '目录',
            onPressed: _toc.isEmpty ? null : _showToc,
            icon: const Icon(Icons.toc),
          ),
          IconButton(
            tooltip: '查找',
            onPressed: _toggleFind,
            icon: const Icon(Icons.search),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (value) {
              switch (value) {
                case 'reload':
                  _reload();
                case 'close':
                  Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'reload',
                child: Row(
                  children: [
                    Icon(Icons.refresh, size: 18),
                    SizedBox(width: 12),
                    Text('重新加载'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'close',
                child: Row(
                  children: [
                    Icon(Icons.arrow_back, size: 18),
                    SizedBox(width: 12),
                    Text('返回原生阅读'),
                  ],
                ),
              ),
            ],
          ),
        ],
        bottom: _findOpen
            ? PreferredSize(
                preferredSize: const Size.fromHeight(52),
                child: _FindBar(
                  controller: _findController,
                  focusNode: _findFocus,
                  total: _findTotal,
                  index: _findIndex,
                  onChanged: _onFindChanged,
                  onNext: () => _findNext(1),
                  onPrevious: () => _findNext(-1),
                  onClose: _closeFind,
                ),
              )
            : null,
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: _web == null
                ? const SizedBox.shrink()
                : WebViewWidget(controller: _web!),
          ),
          if (_loading)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x66000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          if (_error != null)
            Positioned.fill(
              child: ColoredBox(
                color: theme.colorScheme.surface,
                child: Center(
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
                          _error!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _retry,
                          icon: const Icon(Icons.refresh),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FindBar extends StatelessWidget {
  const _FindBar({
    required this.controller,
    required this.focusNode,
    required this.total,
    required this.index,
    required this.onChanged,
    required this.onNext,
    required this.onPrevious,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int total;
  final int index;
  final ValueChanged<String> onChanged;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: onChanged,
                onSubmitted: (_) => onNext(),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: '在正文中查找',
                ),
              ),
            ),
            if (total > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '$index/$total',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            IconButton(
              tooltip: '上一处',
              visualDensity: VisualDensity.compact,
              onPressed: total > 0 ? onPrevious : null,
              icon: const Icon(Icons.keyboard_arrow_up),
            ),
            IconButton(
              tooltip: '下一处',
              visualDensity: VisualDensity.compact,
              onPressed: total > 0 ? onNext : null,
              icon: const Icon(Icons.keyboard_arrow_down),
            ),
            IconButton(
              tooltip: '关闭查找',
              visualDensity: VisualDensity.compact,
              onPressed: onClose,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}

class _WebTocEntry {
  const _WebTocEntry({
    required this.level,
    required this.text,
    required this.id,
  });

  final int level;
  final String text;
  final String id;
}
