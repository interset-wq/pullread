import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../books/book_site.dart';
import '../../git/repo_meta.dart';
import '../../local/local_folder_service.dart';
import '../../notes/note_index.dart';
import '../../notes/note_scanner.dart';
import '../../theme/app_prefs.dart';
import '../../utils/markdown_plain_text.dart';
import '../../utils/uri_text.dart';
import '../code_viewer.dart';
import '../markdown_editor.dart';
import '../markdown_viewer.dart';
import '../open_note.dart';
import '../repo_page.dart';
import '../tag_page.dart';
import 'local_reader_server.dart';
import 'reader_controller.dart';
import 'reader_nav.dart';
import 'reader_pane.dart';
import 'reading_wakelock.dart';
import 'share_card.dart';

/// Web 渲染阅读页：正文交给离线打包的 markdown-it + DOMPurify +
/// highlight.js + KaTeX，Flutter 只保留标题栏、目录、查找与进度桥。
///
/// 默认渲染引擎（设置「阅读与显示 → 正文渲染」）。仓库文件通过
/// [LocalReaderServer] 的随机 token + 回环地址读取，不申请额外的文件
/// 访问权限。传入 [book] 时进入 Pages 模式：整本书按章节懒加载，
/// 书目录、全书搜索与上下章在 WebView 内完成；分屏与 mermaid 图表
/// 仍由原生 [ReaderPane] 承担。
class WebReaderPage extends StatefulWidget {
  const WebReaderPage({
    required this.note,
    required this.repoRoot,
    this.book,
    this.initialAnchor,
    this.initialFindQuery,
    this.initialFraction,
    super.key,
  });

  final NoteFile note;
  final String repoRoot;

  /// 电子书 Pages 模式站点；为空时渲染单篇 [note]。
  final BookSite? book;

  /// 从仓库内 `#anchor` 链接跳转进来时直接定位的标题 id。
  final String? initialAnchor;

  /// 从正文搜索结果进入时携带的检索词：加载完成后自动打开查找条。
  final String? initialFindQuery;

  /// 从书签进入时携带的全篇滚动比例（0~1），优先于续读进度。
  final double? initialFraction;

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

  /// 同目录的 Markdown 笔记（上一篇/下一篇）与当前位置。
  List<NoteFile> _siblings = const [];
  int _siblingIndex = -1;

  /// 续读提示只弹一次（ready 可能在重载时重复到达）。
  bool _restoredHinted = false;

  /// 原始 Markdown（front-matter 之后的正文源码）：复制全文、分享卡片用。
  String? _rawMarkdown;
  bool _starred = false;
  bool _exporting = false;

  /// 当前页（单篇或 Pages 模式的当前章节）。
  String _activePath = '';
  int _currentIndex = -1;
  String _chapterTitle = '';
  bool _bookInitialReady = false;

  bool get _bookMode => widget.book != null;

  String get _absolutePath => _bookMode
      ? p.joinAll([widget.repoRoot, ..._activePath.split('/')])
      : widget.note.absolutePath;

  String get _activeFileName => p.basename(_activePath);

  bool get _isLocalMirrorMd =>
      (_bookMode || widget.note.isMarkdown) &&
      LocalFolderService.isLocalMirror(widget.repoRoot);

  List<Bookmark> get _noteBookmarks => [
    for (final b in RepoMeta.readBookmarks(widget.repoRoot))
      if (b.relativePath == _activePath) b,
  ];

  @override
  void initState() {
    super.initState();
    final initial = widget.book?.initialPage;
    _activePath = initial?.path ?? widget.note.relativePath;
    _currentIndex = initial == null ? -1 : widget.book!.pages.indexOf(initial);
    _chapterTitle = initial?.title ?? '';
    _title = initial?.title ?? widget.note.fileName;
    _starred = RepoMeta.isStarred(widget.repoRoot, _activePath);
    // 音量键翻页：与原生阅读器同一套全局 handler，页面销毁即注销。
    HardwareKeyboard.instance.addHandler(_handleVolumeKey);
    if (AppPrefs.instance?.keepScreenOn ?? false) {
      unawaited(ReadingWakelock.acquire());
    }
    unawaited(_boot());
    if (_bookMode) return;
    // 先同步读文件索引缓存（有缓存时翻页条首帧就在），缺失再后台扫描。
    final cached = NoteIndexCache.read(widget.repoRoot);
    if (cached != null) {
      _setSiblingState(cached);
    } else {
      unawaited(_rescanSiblings());
    }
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
    if (_bookMode) {
      await _bootBook();
      return;
    }
    _readyTimer?.cancel();
    _closeOldServer();
    _server = null;
    _activePath = widget.note.relativePath;
    _chapterTitle = '';
    _currentIndex = -1;
    final controller = ReaderController(
      note: widget.note,
      repoRoot: widget.repoRoot,
    );
    try {
      final markdown = await controller.load(normalizeHtml: false);
      if (!mounted) return;
      _rawMarkdown = markdown;
      final (savedFraction, savedHeading) = RepoMeta.readProgressInfo(
        widget.repoRoot,
        widget.note.relativePath,
      );
      // 书签携带的比例优先于续读进度；有比例时不再按标题槽位恢复。
      final fromBookmark = widget.initialFraction != null;
      final fraction = fromBookmark
          ? widget.initialFraction!.clamp(0.0, 1.0)
          : savedFraction;
      final heading = fromBookmark ? -1 : (savedHeading ?? -1);
      _fraction = fraction;
      _heading = heading;
      final server = await LocalReaderServer.start(
        repoRoot: widget.repoRoot,
        noteRelativePath: widget.note.relativePath,
        markdown: markdown,
        title: controller.displayTitle,
        meta: controller.metadata,
      );
      if (!mounted) {
        await server.close();
        return;
      }
      final theme = Theme.of(context);
      final uri = server.documentUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: (AppPrefs.instance?.readingFontSize ?? 16).round(),
        lineHeight: AppPrefs.instance?.lineHeight ?? 1.75,
        pageMargin: AppPrefs.instance?.pageMargin ?? 16,
        fraction: fraction,
        heading: heading,
        anchor: widget.initialAnchor,
      );
      _title = controller.displayTitle;
      await _attachWeb(server, uri);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法打开 Web 阅读器：$e';
      });
    }
  }

  Future<void> _bootBook() async {
    _readyTimer?.cancel();
    _closeOldServer();
    _server = null;
    final site = widget.book!;
    final page = site.pageForPath(_activePath) ?? site.initialPage;
    _activePath = page.path;
    _currentIndex = site.pages.indexOf(page);
    _chapterTitle = page.title;
    _title = page.title;
    _bookInitialReady = false;
    _manualScroll = false;
    _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
    _rawMarkdown = null;
    final (savedFraction, savedHeading) = RepoMeta.readProgressInfo(
      widget.repoRoot,
      page.path,
    );
    _fraction = savedFraction;
    _heading = savedHeading ?? -1;
    try {
      final server = await LocalReaderServer.startBook(
        repoRoot: widget.repoRoot,
        site: site,
        obsidianCompat: AppPrefs.instance?.obsidianCompat ?? false,
      );
      if (!mounted) {
        await server.close();
        return;
      }
      final theme = Theme.of(context);
      final uri = server.bookUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: (AppPrefs.instance?.readingFontSize ?? 16).round(),
        lineHeight: AppPrefs.instance?.lineHeight ?? 1.75,
        pageMargin: AppPrefs.instance?.pageMargin ?? 16,
        route: page.route,
        fraction: _fraction,
        heading: _heading,
        anchor: widget.initialAnchor,
      );
      await _attachWeb(server, uri);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法打开 Pages 阅读器：$e';
      });
    }
  }

  Future<void> _attachWeb(LocalReaderServer server, Uri uri) async {
    final theme = Theme.of(context);
    final web = WebViewController();
    await web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await web.setBackgroundColor(theme.colorScheme.surface);
    await web.addJavaScriptChannel('Reader', onMessageReceived: _onJsMessage);
    _originPrefix = '${server.origin}/';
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
    _web = web;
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
    HardwareKeyboard.instance.removeHandler(_handleVolumeKey);
    if (AppPrefs.instance?.keepScreenOn ?? false) {
      unawaited(ReadingWakelock.release());
    }
    if (_manualScroll) _saveProgress(force: true);
    final server = _server;
    if (server != null) unawaited(server.close());
    super.dispose();
  }

  /// 音量键翻页：上下键滚动约一屏，返回 handled 阻止系统调音量。
  bool _handleVolumeKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (_error != null) return false;
    final key = event.logicalKey;
    final up = key == LogicalKeyboardKey.audioVolumeUp;
    final down = key == LogicalKeyboardKey.audioVolumeDown;
    if (!up && !down) return false;
    unawaited(
      _evaluate(
        'window.reader && window.reader.scrollByScreens(${down ? 1 : -1})',
      ),
    );
    return true;
  }

  /// 从正文搜索进入时，等首屏渲染完成后再定位，避免恢复滚动把它冲掉。
  void _applyInitialFindQuery() {
    final query = widget.initialFindQuery?.trim();
    if (query == null || query.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findController.text = query;
      setState(() => _findOpen = true);
      unawaited(
        _evaluate('window.reader && window.reader.find(${jsonEncode(query)})'),
      );
    });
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
        final toc = _parseToc(data['toc']);
        if (_bookMode && data['mode'] == 'book') {
          _handleBookReady(data, toc);
          break;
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
        _applyInitialFindQuery();
        _showRestoredHint(_fraction);
      case 'pageMarkdown':
        if (!_bookMode) break;
        final path = data['path'];
        final markdown = data['markdown'];
        if (markdown is! String) break;
        if (path is String && path.isNotEmpty && path != _activePath) break;
        _rawMarkdown = markdown;
      case 'toc':
        // 当前版本 ready 已带目录；保留增量消息兼容后续扩展。
        break;
      case 'scroll':
        final fraction = (data['fraction'] as num?)?.toDouble();
        if (fraction == null) break;
        if (_bookMode) {
          final path = data['path'];
          if (path is String && path.isNotEmpty && path != _activePath) break;
        }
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
      case 'copy':
        // WebView 内 navigator.clipboard 在部分系统 WebView 上不可用，
        // 复制按钮统一经桥交给 Flutter 写系统剪贴板。
        final text = data['text'];
        if (text is String && text.isNotEmpty) {
          unawaited(Clipboard.setData(ClipboardData(text: text)));
        }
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

  List<_WebTocEntry> _parseToc(Object? rawToc) {
    final toc = <_WebTocEntry>[];
    if (rawToc is! List) return toc;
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
    return toc;
  }

  /// Pages 模式章节切换后的状态同步：当前章节、收藏、书级进度与章节内
  /// 保存位置的恢复。正文渲染本身完全在 WebView 内完成。
  void _handleBookReady(Map<dynamic, dynamic> data, List<_WebTocEntry> toc) {
    final site = widget.book!;
    // 离开上一章前把节流窗口里的最后一点进度落盘。
    if (_manualScroll && _activePath.isNotEmpty) {
      _saveProgress(force: true);
    }
    final rawPath = data['path'];
    final requested = rawPath is String && rawPath.isNotEmpty
        ? rawPath
        : _activePath;
    final page = site.pageForPath(requested) ?? site.initialPage;
    final changed = page.path != _activePath;
    final rawChapterTitle = data['chapterTitle'];
    final chapterTitle =
        rawChapterTitle is String && rawChapterTitle.trim().isNotEmpty
        ? rawChapterTitle.trim()
        : page.title;
    final rawTitle = data['title'];
    final title = rawTitle is String && rawTitle.trim().isNotEmpty
        ? rawTitle.trim()
        : chapterTitle;
    final rawIndex = data['index'];
    final index = rawIndex is num ? rawIndex.toInt() : site.pages.indexOf(page);
    setState(() {
      _loading = false;
      _error = null;
      _toc = toc;
      _activePath = page.path;
      _currentIndex = index;
      _chapterTitle = chapterTitle;
      _title = title;
      _starred = RepoMeta.isStarred(widget.repoRoot, page.path);
      if (changed) {
        _rawMarkdown = null;
        _manualScroll = false;
        _fraction = 0;
        _heading = -1;
        _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
      }
    });
    try {
      RepoMeta.saveBookProgress(widget.repoRoot, site.rootPath, page.path);
    } on Object {
      // 仓库被删除/切走时静默失败，不打断阅读。
    }
    _sendAppearance();
    unawaited(_evaluate('window.reader && window.reader.requestMarkdown()'));
    final query = _findController.text.trim();
    final searching = _findOpen && query.isNotEmpty;
    if (searching) {
      unawaited(
        _evaluate('window.reader && window.reader.find(${jsonEncode(query)})'),
      );
    }
    if (!_bookInitialReady) {
      // 首章 URL 已携带初始位置，由前端自己恢复。
      _bookInitialReady = true;
      _applyInitialFindQuery();
      return;
    }
    // 显式锚点或正在查找时落点已确定，不再按章节旧进度跳回去。
    final rawAnchor = data['anchor'];
    if ((rawAnchor is String && rawAnchor.isNotEmpty) || searching) return;
    final (fraction, heading) = RepoMeta.readProgressInfo(
      widget.repoRoot,
      page.path,
    );
    if (fraction > 0.001 || (heading ?? -1) >= 0) {
      unawaited(
        _evaluate(
          'window.reader && window.reader.restoreProgress('
          '${fraction.toStringAsFixed(4)}, ${heading ?? -1})',
        ),
      );
    }
  }

  void _sendAppearance() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    _lastDark = dark;
    final prefs = AppPrefs.instance;
    final size = (prefs?.readingFontSize ?? 16).round();
    unawaited(_evaluate('window.reader && window.reader.setTheme($dark)'));
    unawaited(_evaluate('window.reader && window.reader.setFontSize($size)'));
    unawaited(
      _evaluate(
        'window.reader && window.reader.setLineHeight('
        '${(prefs?.lineHeight ?? 1.75).toStringAsFixed(2)})',
      ),
    );
    unawaited(
      _evaluate(
        'window.reader && window.reader.setPageMargin('
        '${(prefs?.pageMargin ?? 16).round()})',
      ),
    );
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
    final path = _bookMode ? _activePath : widget.note.relativePath;
    if (path.isEmpty) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSave).inMilliseconds < 1200) return;
    _lastSave = now;
    try {
      RepoMeta.saveProgressInfo(
        widget.repoRoot,
        path,
        _fraction,
        _heading >= 0 ? _heading : null,
      );
      if (_bookMode) {
        RepoMeta.saveBookProgress(widget.repoRoot, widget.book!.rootPath, path);
      }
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
    if (scheme == 'pullread-tag') {
      final tag = decodeUriPathLenient(
        raw.substring('pullread-tag:'.length),
      );
      if (tag.isNotEmpty) unawaited(_openTag(tag));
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
    if (ext == '.md' ||
        ext == '.mdx' ||
        ext == '.markdown' ||
        ext == '.ipynb') {
      final stat = file.statSync();
      final noteRel = p
          .relative(file.path, from: widget.repoRoot)
          .replaceAll('\\', '/');
      if (_bookMode) {
        final page = widget.book!.pageForPath(noteRel);
        if (page != null) {
          await _evaluate(
            'window.reader && window.reader.loadRoute('
            '${jsonEncode(page.route)}, ${jsonEncode(anchor ?? '')})',
          );
          return;
        }
      }
      final note = NoteFile(
        relativePath: noteRel,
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

  /// 打开标签页并预选指定标签（与首页标签页同一聚合口径：仓库 + 本地镜像）。
  Future<void> _openTag(String tag) async {
    final roots = <Directory>[Directory(widget.repoRoot)];
    try {
      for (final folder in await LocalFolderService.listFolders()) {
        roots.add(await LocalFolderService.mirrorDir(folder.name));
      }
    } on Object {
      // 镜像目录解析失败时只按当前仓库过滤
    }
    if (!mounted) return;
    unawaited(
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => TagPage(roots: roots, initialTags: [tag]),
        ),
      ),
    );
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
    final noteRel = (_bookMode ? _activePath : widget.note.relativePath)
        .replaceAll('\\', '/');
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

  void _onMenu(String value) {
    switch (value) {
      case 'bookToc':
        unawaited(_evaluate('window.reader && window.reader.toggleSidebar()'));
      case 'bookSearch':
        unawaited(_evaluate('window.reader && window.reader.openSearch()'));
      case 'find':
        _toggleFind();
      case 'star':
        _toggleStar();
      case 'raw':
        _openRawSource();
      case 'font':
        unawaited(_showFontSheet());
      case 'bookmark':
        _addBookmark();
      case 'bookmarks':
        unawaited(_showBookmarksSheet());
      case 'copy':
        unawaited(_copyWithChoice());
      case 'card':
        unawaited(_exportShareCard());
      case 'edit':
        unawaited(_openEditor());
      case 'native':
        _openNativeReader();
      case 'reload':
        _reload();
      case 'top':
        _scrollToTop();
      case 'dir':
        _openRepoDir();
      case 'close':
        Navigator.pop(context);
    }
  }

  List<PopupMenuEntry<String>> _menuItems(BuildContext context) {
    final theme = Theme.of(context);
    final detailStyle = TextStyle(
      fontSize: 12.5,
      color: theme.colorScheme.onSurfaceVariant,
    );
    PopupMenuItem<String> header(String text) => PopupMenuItem<String>(
      enabled: false,
      height: 32,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 1.5,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    PopupMenuItem<String> tile(
      String value,
      IconData icon,
      String label, {
      String? detail,
    }) => PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 17),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          if (detail != null) Text(detail, style: detailStyle),
        ],
      ),
    );
    return [
      header('阅读'),
      if (_bookMode) ...[
        tile('bookToc', Icons.library_books_outlined, '书目录'),
        tile('bookSearch', Icons.manage_search, '全书搜索'),
      ],
      tile('find', Icons.search, '查找'),
      tile(
        'star',
        _starred ? Icons.star_rounded : Icons.star_outline_rounded,
        _starred ? '取消收藏' : '收藏',
      ),
      tile('raw', Icons.code, '原文源码'),
      tile(
        'font',
        Icons.format_size,
        '字号',
        detail: '${AppPrefs.instance?.readingFontSize.round() ?? 16} dp',
      ),
      header('导航'),
      tile('top', Icons.vertical_align_top, '从头读'),
      tile('dir', Icons.folder_outlined, '所在目录'),
      header('书签'),
      tile('bookmark', Icons.bookmark_add_outlined, '在此处加书签'),
      tile(
        'bookmarks',
        Icons.bookmark_outline,
        '书签列表',
        detail: '${_noteBookmarks.length}',
      ),
      header('导出与分享'),
      tile('copy', Icons.copy_outlined, '复制全文', detail: 'MD / 纯文本'),
      if (_isLocalMirrorMd) tile('edit', Icons.edit_outlined, '编辑'),
      tile('card', Icons.ios_share_outlined, '分享卡片'),
      header('渲染'),
      if (!_bookMode) tile('native', Icons.memory, '原生渲染', detail: '分屏 / 回退'),
      tile('reload', Icons.refresh, '重新加载'),
      tile('close', Icons.arrow_back, '返回'),
    ];
  }

  void _toggleStar() {
    final starred = RepoMeta.toggleStar(widget.repoRoot, _activePath);
    setState(() => _starred = starred);
    _hint(starred ? '已收藏' : '已取消收藏');
  }

  Future<void> _showFontSheet() async {
    final prefs = AppPrefs.instance;
    if (prefs == null) return;
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < AppPrefs.kReadingFontSizes.length; i++)
              ListTile(
                title: Text(
                  '${AppPrefs.kReadingFontSizes[i].toStringAsFixed(0)} dp',
                ),
                trailing: i == prefs.readingFontIndex
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(sheet, i),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await prefs.setReadingFontIndex(selected);
    if (!mounted) return;
    await _evaluate(
      'window.reader && window.reader.setFontSize('
      '${AppPrefs.kReadingFontSizes[selected].round()})',
    );
    setState(() {});
  }

  /// 原文源码：复用代码查看页（行号/查找/复制都已具备）。
  void _openRawSource() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CodeViewerPage(
          path: _absolutePath,
          fileName: p.basename(_absolutePath),
        ),
      ),
    );
  }

  Future<void> _copyWithChoice() async {
    final raw = _rawMarkdown;
    if (raw == null || raw.isEmpty) {
      _hint('内容尚未加载完成');
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('复制全文'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, 'md'),
            child: const Text('Markdown 源码'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, 'text'),
            child: const Text('纯文本'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    final text = choice == 'text' ? markdownToPlainText(raw) : raw;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _hint(choice == 'text' ? '已复制全文（纯文本）' : '已复制全文（Markdown）');
  }

  void _addBookmark() {
    final heading = _heading >= 0 && _heading < _toc.length ? _heading : null;
    final bookmark = Bookmark(
      relativePath: _activePath,
      fraction: _fraction.clamp(0.0, 1.0),
      title: heading != null
          ? _toc[heading].text
          : (_title.isEmpty ? _activeFileName : _title),
      headingIndex: heading,
      createdAt: DateTime.now(),
    );
    RepoMeta.addBookmark(widget.repoRoot, bookmark);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已加书签：${bookmark.title}'),
          duration: const Duration(seconds: 2),
          persist: false,
          action: SnackBarAction(
            label: '查看',
            onPressed: () => unawaited(_showBookmarksSheet()),
          ),
        ),
      );
  }

  Future<void> _showBookmarksSheet() async {
    final list = _noteBookmarks;
    if (list.isEmpty) {
      _hint('这篇还没有书签');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Text(
                '书签 · ${list.length}',
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final bookmark in list)
                    ListTile(
                      title: Text(
                        bookmark.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '读到 ${(bookmark.fraction * 100).round()}%',
                      ),
                      trailing: IconButton(
                        tooltip: '删除书签',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () {
                          RepoMeta.removeBookmark(widget.repoRoot, bookmark);
                          Navigator.pop(sheet);
                          if (mounted) setState(() {});
                        },
                      ),
                      onTap: () {
                        Navigator.pop(sheet);
                        unawaited(
                          _evaluate(
                            'window.reader && window.reader.scrollToFraction('
                            '${bookmark.fraction.toStringAsFixed(4)})',
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 编辑（仅本地镜像 md）：保存后重建服务与页面，让修改立即生效。
  Future<void> _openEditor() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => MarkdownEditorPage(
          filePath: _absolutePath,
          mirrorRoot: widget.repoRoot,
          displayTitle: _title.isEmpty ? _activeFileName : _title,
          relativePath: _activePath,
        ),
      ),
    );
    if (saved == true && mounted) await _retry();
  }

  Future<void> _exportShareCard() async {
    if (_exporting) return;
    final raw = _rawMarkdown;
    if (raw == null || raw.isEmpty) {
      _hint('内容尚未加载完成');
      return;
    }
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final theme = Theme.of(context);
    try {
      final png = await ShareCard.render(
        markdown: raw,
        title: _title.isEmpty ? _activeFileName : _title,
        repoRoot: widget.repoRoot,
        scheme: theme.colorScheme,
        textTheme: theme.textTheme,
        dpr: dpr,
      );
      await ShareCard.saveAndShare(
        png,
        messenger,
        name: 'pullread-card-${DateTime.now().millisecondsSinceEpoch}',
        text: _title,
      );
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('卡片生成失败：$e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// 原生渲染：同一篇文档、同一阅读位置；电子书章节、分屏等原生专有能力从这里进。
  void _openNativeReader() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReaderPane(
          note: widget.note,
          repoRoot: widget.repoRoot,
          initialFraction: _fraction > 0.001 ? _fraction : null,
        ),
      ),
    );
  }

  /// 同目录文章列表：底部翻页条与「所在目录」共用。
  /// 与原生阅读页一样优先用文件索引缓存，缺失时才后台扫描并回写，
  /// 大仓库打开文章不会被全仓扫描拖慢首帧。
  void _setSiblingState(List<NoteFile> files) {
    final rel = widget.note.relativePath.replaceAll('\\', '/');
    final siblings = siblingsInDirectory(files, rel);
    _siblings = siblings;
    _siblingIndex = siblings.indexWhere(
      (note) => note.relativePath.replaceAll('\\', '/') == rel,
    );
  }

  Future<void> _rescanSiblings() async {
    try {
      final files = await scanNotesInBackground(widget.repoRoot);
      await NoteIndexCache.write(widget.repoRoot, files);
      if (!mounted) return;
      setState(() => _setSiblingState(files));
    } on Object {
      // 扫描失败只影响翻页条，阅读本身不受影响。
    }
  }

  /// 上一篇/下一篇：与原生一致用 pushReplacement，连续翻页不堆路由，
  /// 返回时直接回到打开阅读页的目录/列表。经 [MarkdownViewerPage] 路由，
  /// 相邻的 `.ipynb` 仍会按规则回退到原生引擎。
  void _openSibling(NoteFile note) {
    if (!File(note.absolutePath).existsSync()) {
      _hint('文件不存在：${note.relativePath}');
      unawaited(_rescanSiblings());
      return;
    }
    Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            MarkdownViewerPage(note: note, repoRoot: widget.repoRoot),
      ),
    );
  }

  /// 从头读：回到文首，并把进度写成 0（否则退出后又会跳回原处）。
  void _scrollToTop() {
    unawaited(_evaluate('window.reader && window.reader.scrollToFraction(0)'));
    _fraction = 0;
    _heading = -1;
    _manualScroll = true;
    _saveProgress(force: true);
  }

  /// 打开笔记所在目录（原生阅读页的面包屑等价入口）。
  void _openRepoDir() {
    final rel = (_bookMode ? _activePath : widget.note.relativePath).replaceAll(
      '\\',
      '/',
    );
    final slash = rel.lastIndexOf('/');
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RepoPage(
          repoDir: Directory(widget.repoRoot),
          subPath: slash <= 0 ? '' : rel.substring(0, slash),
        ),
      ),
    );
  }

  /// 续读提示：与原生一致给「从头读」撤销入口，不弹模态框打断。
  void _showRestoredHint(double fraction) {
    if (_bookMode || _restoredHinted || !mounted) return;
    // 从查找/书签/锚点进来时落点是明确的，不提示「回到上次位置」。
    final explicit =
        (widget.initialFindQuery ?? '').trim().isNotEmpty ||
        widget.initialFraction != null ||
        (widget.initialAnchor ?? '').isNotEmpty;
    if (explicit || fraction <= 0.005) return;
    _restoredHinted = true;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('已回到上次位置（约 ${(fraction * 100).round()}%）'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        persist: false,
        action: SnackBarAction(label: '从头读', onPressed: _scrollToTop),
      ),
    );
  }

  Widget? _buildFooterNav() {
    if (_bookMode) return null;
    if (_siblings.length < 2 || _siblingIndex < 0) return null;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: ReaderPrevNextNav(
          siblings: _siblings,
          index: _siblingIndex,
          onOpen: _openSibling,
        ),
      ),
    );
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
    final book = widget.book;
    final displayTitle = _bookMode
        ? (_chapterTitle.isEmpty ? _activeFileName : _chapterTitle)
        : (_title.isEmpty ? widget.note.fileName : _title);
    final subtitle = _bookMode
        ? '${book!.title} · '
              '${(_currentIndex < 0 ? 0 : _currentIndex) + 1}/'
              '${book.pages.length}'
        : '网页渲染';
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (_bookMode)
            IconButton(
              tooltip: '书目录',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: () => unawaited(
                _evaluate('window.reader && window.reader.toggleSidebar()'),
              ),
            ),
          IconButton(
            tooltip: '目录',
            onPressed: _toc.isEmpty ? null : _showToc,
            icon: const Icon(Icons.toc),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: _onMenu,
            itemBuilder: (context) => _menuItems(context),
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
      bottomNavigationBar: _buildFooterNav(),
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
