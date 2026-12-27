import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../annotations/annotation.dart';
import '../../annotations/annotation_store.dart';
import '../../books/book_index.dart';
import '../../books/book_navigation.dart';
import '../../books/book_site.dart';
import '../../diagnostics/app_log.dart';
import '../../export/pdf_export.dart';
import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import '../../local/local_folder_service.dart';
import '../../notes/ipynb_images.dart';
import '../../notes/note_index.dart';
import '../../notes/note_scanner.dart';
import '../../reader/read_aloud.dart';
import '../../reader/reader_typography.dart';
import '../../theme/app_prefs.dart';
import '../../utils/uri_text.dart';
import '../code_viewer.dart';
import '../collection_picker_sheet.dart';
import '../image_gallery.dart';
import '../image_prefetch_dialog.dart';
import '../markdown_editor.dart';
import '../markdown_viewer.dart';
import '../open_note.dart';
import '../pdf_export_progress.dart';
import '../repo_page.dart';
import '../tag_page.dart';
import 'annotation_widgets.dart';
import 'book_reader_sheets.dart';
import 'local_reader_server.dart';
import 'reader_appearance_sheet.dart';
import 'reader_book_header.dart';
import 'reader_bookmarks_sheet.dart';
import 'reader_controller.dart';
import 'reader_copy_full_text.dart';
import 'reader_nav.dart';
import 'read_aloud_bar.dart';
import 'reader_typography_sheet.dart';
import 'reading_chrome.dart';
import 'reading_wakelock.dart';
import 'selection_menu.dart';
import 'web_reader_labels.dart';

part 'web_reader_page_annotations.dart';
part 'web_reader_page_book.dart';
part 'web_reader_page_bridge.dart';
part 'web_reader_page_chrome.dart';
part 'web_reader_page_links.dart';
part 'web_reader_page_tts.dart';
part 'web_reader_widgets.dart';

/// 正文纸色，与 `assets/reader/reader.css` 的 `--bg` 保持一致；状态栏、
/// 顶栏和隐藏顶栏后的安全区也使用同一底色，避免边缘出现色带。
const Color _readerPageBackgroundLight = Color(0xFFFFFFFF);
const Color _readerPageBackgroundDark = Color(0xFF0D1117);

Color _readerPageBackground(ThemeData theme) =>
    theme.brightness == Brightness.dark
    ? _readerPageBackgroundDark
    : _readerPageBackgroundLight;

SystemUiOverlayStyle _readerOverlayStyle(ThemeData theme) {
  final dark = theme.brightness == Brightness.dark;
  final background = _readerPageBackground(theme);
  return SystemUiOverlayStyle(
    // 状态栏保持透明，让 Scaffold 的同色底透出来；不透明色块会盖住
    // debug 模式右上角横幅等应用层内容。
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: background,
    systemNavigationBarDividerColor: background,
    systemNavigationBarIconBrightness: dark
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  );
}

/// Web 渲染阅读页：正文交给离线打包的 markdown-it + DOMPurify +
/// highlight.js + KaTeX，Flutter 只保留标题栏、目录、查找与进度桥。
///
/// 离线 WebView 前端（markdown-it + DOMPurify + highlight.js + KaTeX +
/// Mermaid）是唯一正式渲染引擎。仓库文件通过 [LocalReaderServer] 的随机
/// token + 回环地址读取，不申请额外的文件访问权限。传入 [book] 时进入
/// Pages 模式：整本书按章节懒加载，书目录、全书搜索与上下章在 WebView
/// 内完成；`.ipynb` 章节与单篇笔记也先转换为 Markdown 后交给同一前端。
class WebReaderPage extends StatefulWidget {
  const WebReaderPage({
    required this.note,
    required this.repoRoot,
    this.book,
    this.initialAnchor,
    this.initialFindQuery,
    this.initialFraction,
    this.initialAnnotationId,
    this.chromeController,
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

  /// 从全局批注页进入时携带的批注 id，渲染完成后定位到其高亮。
  final String? initialAnnotationId;

  /// 可选的沉浸式阅读栏状态；省略时页面自建并在销毁时释放。
  final ReadingChromeController? chromeController;

  @override
  State<WebReaderPage> createState() => _WebReaderPageState();
}

class _WebReaderPageState extends State<WebReaderPage> {
  LocalReaderServer? _server;
  WebViewController? _web;
  String _originPrefix = '';
  Timer? _readyTimer;
  Timer? _findDebounce;
  late final ReadingChromeController _chrome;
  late final bool _ownsChrome;

  bool _loading = true;
  String? _error;
  String _title = '';
  List<_WebTocEntry> _toc = const [];
  double _fraction = 0;
  int _heading = -1;
  bool _manualScroll = false;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  /// 滑到页面底部时单独露出上一篇/下一篇条，即使顶栏仍处于隐藏状态；
  /// 用户向上滚动、点按切换全屏或重载页面后清除。
  bool _showFooterAtBottom = false;

  bool _findOpen = false;
  int _findTotal = 0;
  int _findIndex = 0;
  bool _findWholeWord = false;
  bool _findWrap = true;
  final TextEditingController _findController = TextEditingController();
  final FocusNode _findFocus = FocusNode();

  bool? _lastDark;
  double? _lastTextScale;

  /// 同目录的 Markdown 笔记（上一篇/下一篇）与当前位置。
  List<NoteFile> _siblings = const [];
  int _siblingIndex = -1;

  /// 续读提示只弹一次（ready 可能在重载时重复到达）。
  bool _restoredHinted = false;

  /// 首屏批注同步完成后要定位的批注 id（用完清空）。
  String? _pendingInitialAnnotationId;

  /// 原始 Markdown（front-matter 之后的正文源码）：复制全文用。
  String? _rawMarkdown;
  bool _starred = false;
  bool _queued = false;

  /// 当前页（单篇或 Pages 模式的当前章节）。
  String _activePath = '';
  int _currentIndex = -1;
  String _chapterTitle = '';
  bool _bookInitialReady = false;
  bool _bootStarted = false;
  bool _chapterMissing = false;
  bool _allowBookPop = false;
  bool _suppressHistoryPush = false;
  final BookChapterHistory _chapterHistory = BookChapterHistory();
  _BookJump? _pendingBookJump;

  final ReadAloudController _readAloud = ReadAloudController.instance;
  SelectionMenuChannel? _selectionMenu;
  bool? _selectionMenuEnabled;
  String? _selectionMenuHighlight;
  String? _selectionMenuNote;

  /// 阅读页 WebView 常驻安全区大小；栏位显隐只改内部 CSS inset，不重排
  /// 平台视图，避免 Android WebView 在滚动中因尺寸变化反向跳动。
  double _webChromeTopInset = 0;
  double _webChromeBottomInset = 0;
  bool _chromeInsetsScheduled = false;
  int? _readAloudSession;
  int _readAloudSeenIndex = -1;
  int _readAloudErrorSeen = 0;
  int _readAloudCompletionSeen = 0;
  bool _readAloudNextChapter = false;
  bool _readAloudStarting = false;

  /// 每次加载/重试递增；过期的启动流程不得挂载 WebView 或覆盖错误状态。
  int _bootGeneration = 0;
  bool _retryInFlight = false;

  bool get _bookMode => widget.book != null;

  /// 单本书排版覆盖的存储键；非书模式为 null。
  String? get _bookTypographyKey =>
      _bookMode ? 'root:${widget.book!.rootPath}' : null;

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
    _chrome = widget.chromeController ?? ReadingChromeController();
    _ownsChrome = widget.chromeController == null;
    _chrome.setAutoHide(AppPrefs.instance?.autoHideChrome ?? true);
    _chrome.addListener(_onChromeChanged);
    _readAloud.addListener(_onReadAloudChanged);
    _readAloudErrorSeen = _readAloud.errorSerial;
    _readAloudCompletionSeen = _readAloud.completionSerial;
    final initial = widget.book?.initialPage;
    _activePath = initial?.path ?? widget.note.relativePath;
    _currentIndex = initial == null ? -1 : widget.book!.pages.indexOf(initial);
    _chapterTitle = initial?.title ?? '';
    _title = initial?.title ?? widget.note.fileName;
    _starred = RepoMeta.isStarred(widget.repoRoot, _activePath);
    _queued = RepoMeta.isInReadingQueue(widget.repoRoot, _activePath);
    _pendingInitialAnnotationId = widget.initialAnnotationId;
    // 音量键翻页：与原生阅读器同一套全局 handler，页面销毁即注销。
    HardwareKeyboard.instance.addHandler(_handleVolumeKey);
    if (AppPrefs.instance?.keepScreenOn ?? false) {
      unawaited(ReadingWakelock.acquire());
    }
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
    final scale = _systemTextScale(context);
    final changed =
        (_lastDark != null && _lastDark != dark) ||
        (_lastTextScale != null && (_lastTextScale! - scale).abs() > 0.01);
    if (changed && _web != null) {
      _sendAppearance();
    }
    _lastDark = dark;
    _lastTextScale = scale;
    final autoHide = AppPrefs.instance?.autoHideChrome ?? true;
    if (_chrome.autoHideEnabled != autoHide) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _chrome.setAutoHide(autoHide);
      });
    }
    final strings = context.strings;
    final selectionMenu = _selectionMenu ??= SelectionMenuChannel(
      _onNativeSelectionAction,
    );
    final selectionMenuEnabled =
        SelectionMenuChannel.usesNativeMenu &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (selectionMenuEnabled != _selectionMenuEnabled ||
        strings('reader.highlight') != _selectionMenuHighlight ||
        strings('reader.note') != _selectionMenuNote) {
      _selectionMenuEnabled = selectionMenuEnabled;
      _selectionMenuHighlight = strings('reader.highlight');
      _selectionMenuNote = strings('reader.note');
      unawaited(
        selectionMenu.configure(
          highlightLabel: _selectionMenuHighlight!,
          noteLabel: _selectionMenuNote!,
          enabled: selectionMenuEnabled,
        ),
      );
    }
    if (!_bootStarted) {
      // 需要从 widget 树取 AppStrings / Theme（以及 Pages 模式书站）。
      _bootStarted = true;
      unawaited(_boot());
    }
  }

  /// 系统字体缩放（含非线性缩放时以 16px 为基准折算倍率）。
  double _systemTextScale(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final ratio = scaler.scale(16) / 16;
    return ratio.clamp(0.5, 3.0);
  }

  /// 阅读字号 = 基础档位 × 系统缩放 × 用户倍率，并限幅在 12–48 px。
  double _effectiveFontSize() {
    final prefs = AppPrefs.instance;
    final base = prefs?.readingFontSize ?? 16;
    final multiplier = prefs?.textScaleMultiplier ?? 1.0;
    final scale = _systemTextScale(context);
    return (base * scale * multiplier).clamp(12.0, 48.0);
  }

  ReaderTypography _resolvedTypography() {
    final prefs = AppPrefs.instance;
    return ReaderTypographyStore.resolve(
      global: prefs?.globalTypography ?? ReaderTypography.defaults,
      repoRoot: widget.repoRoot,
      bookKey: _bookTypographyKey,
    );
  }

  Future<void> _boot() async {
    final generation = ++_bootGeneration;
    if (_bookMode) {
      await _bootBook(generation);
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
      strings: context.strings,
    );
    try {
      final markdown = await controller.load(normalizeHtml: false);
      if (!mounted || generation != _bootGeneration) return;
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
      final strings = context.strings;
      final server = await LocalReaderServer.start(
        repoRoot: widget.repoRoot,
        noteRelativePath: widget.note.relativePath,
        markdown: markdown,
        title: controller.displayTitle,
        meta: controller.metadata,
        ui: webReaderUiLabels(strings),
        lang: webReaderLangTag(strings),
      );
      if (!mounted || generation != _bootGeneration) {
        await server.close();
        return;
      }
      final theme = Theme.of(context);
      final typography = _resolvedTypography();
      final uri = server.documentUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: _effectiveFontSize().round(),
        lineHeight: AppPrefs.instance?.lineHeight ?? 1.75,
        pageMargin: AppPrefs.instance?.pageMargin ?? 16,
        fraction: fraction,
        heading: heading,
        anchor: widget.initialAnchor,
        fontFamily: typography.fontFamily,
        textAlign: typography.align,
        paragraphSpacing: typography.paragraphSpacing,
        paragraphIndent: typography.paragraphIndent,
      );
      _title = controller.displayTitle;
      await _attachWeb(server, uri, generation);
    } on Object catch (e) {
      if (!mounted || generation != _bootGeneration) return;
      setState(() {
        _loading = false;
        _error = context.s('reader.openWebFailed', args: {'message': e});
      });
    }
  }

  Future<void> _bootBook(int generation) async {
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
    final strings = context.strings;
    try {
      final server = await LocalReaderServer.startBook(
        repoRoot: widget.repoRoot,
        site: site,
        obsidianCompat: AppPrefs.instance?.obsidianCompat ?? false,
        ui: webReaderUiLabels(strings),
        lang: webReaderLangTag(strings),
      );
      if (!mounted || generation != _bootGeneration) {
        await server.close();
        return;
      }
      final theme = Theme.of(context);
      final typography = _resolvedTypography();
      final uri = server.bookUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: _effectiveFontSize().round(),
        lineHeight: AppPrefs.instance?.lineHeight ?? 1.75,
        pageMargin: AppPrefs.instance?.pageMargin ?? 16,
        route: page.route,
        fraction: _fraction,
        heading: _heading,
        anchor: widget.initialAnchor,
        fontFamily: typography.fontFamily,
        textAlign: typography.align,
        paragraphSpacing: typography.paragraphSpacing,
        paragraphIndent: typography.paragraphIndent,
      );
      await _attachWeb(server, uri, generation);
    } on Object catch (e) {
      if (!mounted || generation != _bootGeneration) return;
      setState(() {
        _loading = false;
        _error = context.s('reader.pagesOpenFailed', args: {'message': e});
      });
    }
  }

  bool _isCurrentBoot(int generation) =>
      mounted && generation == _bootGeneration;

  /// 仅当页面仍持有该服务时关闭并清空，避免 dispose/重试后的重复关闭。
  Future<void> _releaseServer(LocalReaderServer server) async {
    if (!identical(_server, server)) return;
    _server = null;
    await server.close();
  }

  Future<void> _attachWeb(
    LocalReaderServer server,
    Uri uri,
    int generation,
  ) async {
    // 提前接管服务：即使配置 WebView 期间页面销毁/重试，dispose 也能关掉。
    _server = server;
    try {
      final theme = Theme.of(context);
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      if (!_isCurrentBoot(generation)) {
        await _releaseServer(server);
        return;
      }
      await web.setBackgroundColor(_readerPageBackground(theme));
      if (!_isCurrentBoot(generation)) {
        await _releaseServer(server);
        return;
      }
      await web.addJavaScriptChannel('Reader', onMessageReceived: _onJsMessage);
      if (!_isCurrentBoot(generation)) {
        await _releaseServer(server);
        return;
      }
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
          onPageFinished: (_) {
            unawaited(_sendChromeInsets());
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && _isCurrentBoot(generation)) {
              final message = error.description;
              setState(() {
                _loading = false;
                _error = context.s(
                  'reader.pageLoadFailed',
                  args: {'message': message},
                );
              });
            }
          },
        ),
      );
      if (!_isCurrentBoot(generation)) {
        await _releaseServer(server);
        return;
      }
      _web = web;
      _readyTimer?.cancel();
      _readyTimer = Timer(const Duration(seconds: 20), () {
        if (mounted && _loading) {
          setState(() {
            _loading = false;
            _error = context.s('reader.pageLoadTimeout');
          });
        }
      });
      setState(() {
        _loading = true;
        _error = null;
      });
      await web.loadRequest(uri);
    } on Object {
      await _releaseServer(server);
      rethrow;
    }
  }

  /// part 扩展不是 State 子类，不能直接访问受保护的 [setState]；
  /// 统一经这里刷新，并顺带避免页面已销毁时误调用。
  void _updateUi(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
  }

  void _onChromeChanged() {
    if (_chrome.visible && _showFooterAtBottom) {
      _showFooterAtBottom = false;
    }
    if (mounted) setState(() {});
  }

  /// 旧服务由 [_boot] 重试时替换；单独抽成扩展点避免把 dispose 的异步
  /// 清理塞进 setState 流程。
  void _closeOldServer() {
    final old = _server;
    if (old != null) unawaited(old.close());
  }

  Future<void> _retry() async {
    if (_retryInFlight) return;
    _retryInFlight = true;
    try {
      await _stopReadAloud();
      if (!mounted) return;
      _readAloudNextChapter = false;
      _closeOldServer();
      _server = null;
      _web = null;
      _chrome.reset();
      _showFooterAtBottom = false;
      _bootStarted = true;
      _chapterHistory.clear();
      _pendingBookJump = null;
      _allowBookPop = false;
      _suppressHistoryPush = false;
      setState(() {
        _loading = true;
        _error = null;
        _toc = const [];
      });
      await _boot();
    } finally {
      _retryInFlight = false;
    }
  }

  @override
  void dispose() {
    _bootGeneration++;
    _readyTimer?.cancel();
    _findDebounce?.cancel();
    _findController.dispose();
    _findFocus.dispose();
    _chrome.removeListener(_onChromeChanged);
    _readAloud.removeListener(_onReadAloudChanged);
    _selectionMenu?.dispose();
    _selectionMenu = null;
    _selectionMenuEnabled = null;
    if (_readAloudSession != null &&
        _readAloud.sessionId == _readAloudSession) {
      _saveReadAloudPosition(
        _bookMode ? _activePath : widget.note.relativePath,
        _readAloud.index,
      );
      unawaited(_readAloud.stop());
    }
    if (_ownsChrome) _chrome.dispose();
    HardwareKeyboard.instance.removeHandler(_handleVolumeKey);
    if (AppPrefs.instance?.keepScreenOn ?? false) {
      unawaited(ReadingWakelock.release());
    }
    if (_manualScroll) _saveProgress(force: true);
    final server = _server;
    _server = null;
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

  void _toggleStar() {
    final starred = RepoMeta.toggleStar(widget.repoRoot, _activePath);
    setState(() => _starred = starred);
    _hint(context.s(starred ? 'reader.starred' : 'reader.unstarred'));
  }

  void _toggleQueue() {
    final queued = RepoMeta.toggleReadingQueue(
      widget.repoRoot,
      _activePath,
      title: _title.isEmpty ? _activeFileName : _title,
    );
    setState(() => _queued = queued);
    _hint(
      context.s(queued ? 'reader.addedToQueue' : 'reader.removedFromQueue'),
    );
  }

  Future<void> _showCollectionPicker() async {
    await showCollectionPickerSheet(
      context,
      repoRoot: widget.repoRoot,
      relativePath: _activePath,
      title: _title.isEmpty ? _activeFileName : _title,
    );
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

  Future<void> _copyWithChoice() {
    return copyFullTextWithChoice(context, _rawMarkdown);
  }

  void _addBookmark() {
    final heading = _heading >= 0 && _heading < _toc.length ? _heading : null;
    final bookmark = createNoteBookmark(
      repoRoot: widget.repoRoot,
      relativePath: _activePath,
      fraction: _fraction,
      headingText: heading != null ? _toc[heading].text : null,
      fallbackTitle: _title.isEmpty ? _activeFileName : _title,
      headingIndex: heading,
    );
    unawaited(
      _evaluate(
        'window.reader && window.reader.requestBookmarkExcerpt('
        '${jsonEncode('${bookmark.createdAt.microsecondsSinceEpoch}')})',
      ),
    );
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            context.s('reader.bookmarkAdded', args: {'title': bookmark.title}),
          ),
          duration: const Duration(seconds: 2),
          persist: false,
          action: SnackBarAction(
            label: context.s('reader.view'),
            onPressed: () => unawaited(_showBookmarksSheet()),
          ),
        ),
      );
  }

  Future<void> _showBookmarksSheet() async {
    if (_bookMode) {
      await showBookBookmarksSheet(
        context,
        repoRoot: widget.repoRoot,
        chapterPaths: _bookChapterPaths,
        chapterTitles: _bookChapterTitles,
        onGo: (bookmark) => unawaited(_jumpToBookmark(bookmark)),
      );
      return;
    }
    if (_noteBookmarks.isEmpty) {
      _hint(context.s('reader.noBookmarks'));
      return;
    }
    await showNoteBookmarksSheet(
      context,
      repoRoot: widget.repoRoot,
      noteRelativePath: _activePath,
      onGo: (bookmark) => unawaited(
        _evaluate(
          'window.reader && window.reader.scrollToFraction('
          '${bookmark.fraction.toStringAsFixed(4)})',
        ),
      ),
    );
  }

  /// 编辑（仅本地镜像 md）：保存后重建服务与页面，让修改立即生效。
  Future<void> _openEditor() async {
    await _stopReadAloud();
    if (!mounted) return;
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
      BookIndex.refreshFromFiles(widget.repoRoot, files);
      if (!mounted) return;
      setState(() => _setSiblingState(files));
    } on Object {
      // 扫描失败只影响翻页条，阅读本身不受影响。
    }
  }

  /// 上一篇/下一篇：用 pushReplacement 连续翻页不堆路由，返回时直接回到
  /// 打开阅读页的目录/列表；`.ipynb` 也经同一 WebView 阅读页打开。
  void _openSibling(NoteFile note) {
    if (!File(note.absolutePath).existsSync()) {
      _hint(context.s('reader.fileMissing', args: {'path': note.relativePath}));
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
        content: Text(
          context.s(
            'reader.restoredHint',
            args: {'percent': (fraction * 100).round()},
          ),
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        persist: false,
        action: SnackBarAction(
          label: context.s('reader.readFromTop'),
          onPressed: _scrollToTop,
        ),
      ),
    );
  }

  Widget? _buildFooterNav() {
    if (_bookMode) return null;
    if (_siblings.length < 2 || _siblingIndex < 0) return null;
    final scheme = Theme.of(context).colorScheme;
    return Container(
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
    );
  }

  void _reload() {
    unawaited(_stopReadAloud());
    _readAloudNextChapter = false;
    _readyTimer?.cancel();
    _chrome.show();
    setState(() {
      _loading = true;
      _error = null;
      _showFooterAtBottom = false;
    });
    _readyTimer = Timer(const Duration(seconds: 20), () {
      if (mounted && _loading) {
        setState(() {
          _loading = false;
          _error = context.s('reader.pageLoadTimeout');
        });
      }
    });
    unawaited(_web?.reload() ?? Future<void>.value());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final book = widget.book;
    final titleWidget = _bookMode
        ? ReaderBookHeader(
            bookTitle: book!.title,
            chapterTitle: _chapterTitle.isEmpty
                ? (_site!.pageForPath(_activePath)?.title ?? _activeFileName)
                : _chapterTitle,
            currentIndex: _currentIndex,
            pageCount: book.pages.length,
            overallProgress: _overallBookProgress,
          )
        : Text(
            _title.isEmpty ? widget.note.fileName : _title,
            maxLines: 2,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
          );
    final pageBackground = _readerPageBackground(theme);
    final overlayStyle = _readerOverlayStyle(theme);
    final bottomHeight = (_findOpen ? 88.0 : 0.0) + (_bookMode ? 3.0 : 0.0);
    final chromeVisible = _chrome.visible;
    final mediaPadding = MediaQuery.paddingOf(context);
    final safeTop = mediaPadding.top;
    final safeBottom = mediaPadding.bottom;
    return PopScope(
      canPop: _canPopBook && !_chrome.hidden,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _chrome.hidden) {
          _chrome.exitFullscreen();
          return;
        }
        _handleSystemBack(didPop);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: Scaffold(
          backgroundColor: pageBackground,
          extendBodyBehindAppBar: true,
          extendBody: true,
          appBar: !chromeVisible
              ? null
              : AppBar(
                  backgroundColor: pageBackground,
                  systemOverlayStyle: overlayStyle,
                  title: titleWidget,
                  actions: [
                    if (_bookMode)
                      IconButton(
                        tooltip: context.s('reader.bookToc'),
                        icon: const Icon(Icons.menu_book_outlined),
                        onPressed: () => unawaited(
                          _evaluate(
                            'window.reader && window.reader.toggleSidebar()',
                          ),
                        ),
                      )
                    else
                      IconButton(
                        tooltip: context.s('reader.tocTooltip'),
                        onPressed: _toc.isEmpty ? null : _showToc,
                        icon: const Icon(Icons.toc),
                      ),
                    PopupMenuButton<String>(
                      tooltip: context.s('reader.more'),
                      onSelected: _onMenu,
                      itemBuilder: (context) => _menuItems(context),
                    ),
                  ],
                  bottom: bottomHeight <= 0
                      ? null
                      : PreferredSize(
                          preferredSize: Size.fromHeight(bottomHeight),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_findOpen)
                                _FindBar(
                                  controller: _findController,
                                  focusNode: _findFocus,
                                  total: _findTotal,
                                  index: _findIndex,
                                  wholeWord: _findWholeWord,
                                  wrap: _findWrap,
                                  onChanged: _onFindChanged,
                                  onToggleWholeWord: _toggleFindWholeWord,
                                  onToggleWrap: _toggleFindWrap,
                                  onNext: () => _findNext(1),
                                  onPrevious: () => _findNext(-1),
                                  onClose: _closeFind,
                                ),
                              if (_bookMode)
                                LinearProgressIndicator(
                                  value: _overallBookProgress,
                                  minHeight: 3,
                                ),
                            ],
                          ),
                        ),
                ),
          bottomNavigationBar: _buildBottomArea(),
          body: Builder(
            builder: (bodyContext) {
              final innerPadding = MediaQuery.paddingOf(bodyContext);
              final chromeTopInset = (innerPadding.top - safeTop).clamp(
                0.0,
                double.infinity,
              );
              final chromeBottomInset = (innerPadding.bottom - safeBottom)
                  .clamp(0.0, double.infinity);
              _syncWebChromeInsets(chromeTopInset, chromeBottomInset);
              return Stack(
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: safeTop,
                        bottom: safeBottom,
                      ),
                      child: _web == null
                          ? const SizedBox.shrink()
                          : WebViewWidget(controller: _web!),
                    ),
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
                        color: pageBackground,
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
                                  label: Text(context.s('reader.retry')),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_bookMode && _chapterMissing)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: safeTop + chromeTopInset,
                      child: Material(
                        color: theme.colorScheme.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: theme.colorScheme.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  context.s('reader.chapterMissing'),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
