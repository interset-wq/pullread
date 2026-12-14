import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:app_settings/app_settings.dart';
import 'package:markdown/markdown.dart' as m;
import 'package:markdown_widget/markdown_widget.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../utils/uri_text.dart';

import '../../books/book.dart';
import '../../git/repo_meta.dart';
import '../../local/local_folder_service.dart';
import '../../notes/code_outline.dart';
import '../../notes/details_syntax.dart';
import '../../notes/gfm_alerts.dart';
import '../../notes/markdown_source.dart';
import '../../notes/math_render.dart';
import '../../notes/note_index.dart';
import '../../notes/note_scanner.dart';
import '../../utils/markdown_plain_text.dart';
import '../../notes/toc.dart';
import '../../search/text_search.dart';
import '../../theme/app_prefs.dart';
import '../../theme/reading_paper.dart';
import '../code_view.dart';
import '../copy_button.dart';
import '../code_font.dart';
import '../desktop_shortcuts.dart';
import '../h_scrollbar.dart';
import '../image_actions.dart';
import '../repo_page.dart';
import '../image_gallery.dart';
import '../markdown_editor.dart';
import '../open_note.dart';
import '../repo_image.dart';
import '../tag_page.dart';
import 'reader_controller.dart';
import 'web_reader_page.dart';

/// 笔记阅读页：Markdown 渲染 + 代码高亮 + 相对路径图片。
/// 移动端优先：舒适边距、字号调节、顶栏菜单。
class ReaderPane extends StatefulWidget {
  const ReaderPane({
    required this.note,
    required this.repoRoot,
    this.initialFindQuery,
    this.initialFraction,
    this.book,
    this.embedded = false,
    this.leading,
    super.key,
  });

  final NoteFile note;
  final String repoRoot;

  /// 无页面壳形态：不创建 [Scaffold]/[AppBar]，由宿主提供标题栏与返回。
  /// 供分屏阅读把同一个阅读内核嵌入左右栏。
  final bool embedded;

  /// 嵌入形态下的前导按钮（关闭/返回），由宿主传入。
  final Widget? leading;

  /// 电子书上下文：上一篇/下一篇按书单章节走，而不是同目录文件名。
  final BookOutline? book;

  /// 从正文搜索结果进入时携带的检索词：加载完成后自动打开查找条并
  /// 定位到第一处命中（否则用户得自己再滚到命中位置）。
  final String? initialFindQuery;

  /// 从书签进入时携带的全篇滚动比例（0~1）：加载后直接落到该位置，
  /// 优先级低于 [initialFindQuery]。与续读恢复互斥。
  final double? initialFraction;

  @override
  State<ReaderPane> createState() => ReaderPaneState();
}

class ReaderPaneState extends State<ReaderPane> {
  // 字号档位与设置页共用同一来源（AppPrefs），index 持久化在 fontIndex key
  List<double> get _fontSizes => AppPrefs.kReadingFontSizes;
  int get _fontIndex => AppPrefs.instance?.readingFontIndex ?? 1;

  late final ReaderController _controller;

  String? get _title => _controller.title;
  List<String> get _tags => _controller.tags;
  List<TocEntry> get _toc => _controller.toc;

  /// 单页目录编号覆盖：null = 跟随全局 `AppPrefs.tocNumbering`。
  bool? _tocNumberingOverride;

  bool get _effectiveTocNumbering =>
      _tocNumberingOverride ?? AppPrefs.instance?.tocNumbering ?? false;

  void _toggleTocNumbering({void Function()? onChanged}) {
    setState(() => _tocNumberingOverride = !_effectiveTocNumbering);
    onChanged?.call();
  }
  int get _readingMinutes => _controller.readingMinutes;
  String? get _bodySource => _controller.bodySource;
  String get _rawLanguage => _controller.rawLanguage;

  /// 本仓库全部书签（含其他文章）；本文书签用 [_noteBookmarks] 过滤。
  List<Bookmark> _bookmarks = const [];

  // ---- 文内查找 ----
  bool _findOpen = false;
  final TextEditingController _findController = TextEditingController();
  String _findQuery = '';
  List<TextMatch> _findMatches = const [];
  int _findIndex = -1;

  /// 最近一次进入视口的标题索引（进度记忆的锚点）。
  int _lastHeadingIndex = -1;

  // ---- 视图状态 ----
  List<String> get _imageUrls => _controller.imageUrls;
  String? get _rawSource => _controller.rawSource;
  bool _showRaw = false;
  // Raw 模式与代码查看器共用 CodeView：独立滚动控制器，不占用阅读进度
  // 的 _scrollController（否则切视图会串位置、raw 滚动还会写坏进度）。
  final _codeController = CodeViewController();
  List<CodeSymbol> get _rawOutline => _controller.rawOutline;
  // 表格档位（按表存储）：key = 表格在文档中的序号（解析顺序，重建稳定），
  // value = 是否换行档。缺省 = 跟随设置页默认（wideTable 开 → 平铺；关 →
  // 测量驱动自动切档：该表自然宽度 > 2 倍屏宽时单独切为换行档）。
  // 用户点过某表的右上角按钮后，该表不再自动切档。
  final Map<int, bool> _tableWrapOverrides = {};
  int _tableSeq = 0;
  int _detailsSeq = 0;

  /// 表格 [index] 当前生效的换行档。
  bool _tableWraps(int index) =>
      _tableWrapOverrides[index] ?? !(AppPrefs.instance?.wideTable ?? false);
  late Future<String> _content;
  final _scrollController = AutoScrollController();

  /// 当前所在章节（TOC 高亮），-1 表示尚未定位。
  final _currentSection = ValueNotifier<int>(-1);

  /// 目录关键词过滤：只影响目录弹层/侧栏的显示条目，跳转仍用原始索引。
  String _tocFilter = '';
  final TextEditingController _tocFilterController = TextEditingController();
  final List<GlobalKey> _headingKeys = [];

  /// 每个 TOC 标题在懒列表里的条目位置（`_buildBodyBlocks` 时填充），
  /// 供 scroll_to_index 跳到尚未构建的章节。
  final Map<int, int> _headingSlots = <int, int>{};

  /// 最近一次正文构建产生的块总数（含面包屑头部，即 SliverList 里
  /// 正文区段的条目数）。文内查找按行号插值到块槽位时用作上限。
  int _bodyBlockCount = 0;

  final GlobalKey _viewportKey = GlobalKey();

  /// 长图导出的重绘边界（长图导出）：包裹正文内容
  /// （面包屑 + 渲染结果，不含文末导航）。正文为非懒加载 Column，一次
  /// 布局整篇，边界离屏图层即完整长文，滚动位置不影响截取。
  final GlobalKey _bodyCaptureKey = GlobalKey();
  bool _exportingImage = false;

  /// 导出长图期间切回整篇一次性布局：懒列表只构建视口附近的块，
  /// RepaintBoundary 截不到还没构建的部分。
  bool _eagerForCapture = false;

  /// 导出长图期间的强制展开信号（长图导出）：
  /// 截图截的是当前视图状态，折叠代码/折叠块若保持收起，长图里就是缺失的；
  /// 置 true 让所有折叠区临时展开，截图完成后复位（用户手动展开的不受影响）。
  final ValueNotifier<bool> _forceExpand = ValueNotifier(false);
  DateTime _lastSectionUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  /// 滚动进度（0~1），驱动 AppBar 底部的细进度条。
  final ValueNotifier<double> _progressNotifier = ValueNotifier(0);

  /// 同目录下的文章列表（供上一篇/下一篇切换），按文件名排序。
  /// 书内阅读时改为书单章节顺序，标题取大纲标题。
  List<NoteFile> _siblings = const [];
  List<String> _siblingTitles = const [];
  int _siblingIndex = -1;

  NoteFile _bookNote(BookChapter chapter) {
    final sep = Platform.pathSeparator;
    return NoteFile(
      relativePath: chapter.path,
      absolutePath:
          '${widget.repoRoot}$sep${chapter.path.replaceAll('/', sep)}',
      modified: DateTime.fromMillisecondsSinceEpoch(0),
      sizeBytes: 0,
    );
  }

  /// 计算同目录文章列表与当前位置（供 上一篇/下一篇）。
  ///
  /// 优先用仓库文件索引缓存：打开文章时递归扫描整个仓库在大仓库上会明显
  /// 卡顿（与仓库页的后台扫描重复）。缓存缺失才后台扫描并回写缓存。
  Future<void> _loadSiblings() async {
    final rel = widget.note.relativePath.replaceAll('\\', '/');
    final book = widget.book;
    if (book != null) {
      final titles = [for (final chapter in book.chapters) chapter.title];
      final notes = [
        for (final chapter in book.chapters) _bookNote(chapter),
      ];
      if (!mounted) return;
      setState(() {
        _siblings = notes;
        _siblingTitles = titles;
        _siblingIndex = book.chapters.indexWhere(
          (chapter) => chapter.path == rel,
        );
      });
      return;
    }
    final dirPart = rel.contains('/')
        ? rel.substring(0, rel.lastIndexOf('/') + 1)
        : '';
    var files = NoteIndexCache.read(widget.repoRoot);
    if (files == null) {
      try {
        files = await scanNotesInBackground(widget.repoRoot);
        await NoteIndexCache.write(widget.repoRoot, files);
      } on Object {
        return;
      }
    }
    if (!mounted) return;
    final siblings =
        files
            .where((n) => n.isMarkdown)
            .where(
              (n) => n.relativePath.replaceAll('\\', '/').startsWith(dirPart),
            )
            .where(
              (n) => !n.relativePath
                  .replaceAll('\\', '/')
                  .substring(dirPart.length)
                  .contains('/'),
            )
            .toList()
          ..sort((a, b) => compareNatural(a.fileName, b.fileName));
    setState(() {
      _siblings = siblings;
      _siblingTitles = [for (final note in siblings) note.fileName];
      _siblingIndex = siblings.indexWhere((n) => n.relativePath == rel);
    });
  }

  @override
  void initState() {
    super.initState();
    _controller = ReaderController(
      note: widget.note,
      repoRoot: widget.repoRoot,
    );
    // 同目录文章列表同步算好：footer 翻页条在 FutureBuilder 之外，
    // 若等 _load 里赋值，没有 setState 触发它重建——pushReplacement
    // 过来的新页面会停在空状态，翻页按钮消失
    _loadSiblings();
    _content = _load();
    final book = widget.book;
    if (book != null) {
      RepoMeta.saveBookProgress(
        widget.repoRoot,
        book.rootPath,
        widget.note.relativePath,
      );
    }
    _starred = RepoMeta.isStarred(widget.repoRoot, widget.note.relativePath);
    _bookmarks = RepoMeta.readBookmarks(widget.repoRoot);
    _scrollController.addListener(_onScroll);
    _codeController.addListener(_onCodeControllerChanged);
    // 音量键翻页：全局 handler，页面销毁即注销，其他页面不受影响
    HardwareKeyboard.instance.addHandler(_handleVolumeKey);
    // 屏幕常亮：仅阅读页生效，离开即恢复系统行为
    if (AppPrefs.instance?.keepScreenOn ?? false) {
      WakelockPlus.enable().catchError((Object _) {
        // 平台通道不可用（如测试环境）时忽略，不影响阅读
      });
    }
  }

  bool _starred = false;
  // 进度恢复只做一次（内容构建完成后）；保存按滚动节流
  bool _restorePending = true;
  DateTime _lastProgressSave = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    WakelockPlus.disable().catchError((Object _) {});
    HardwareKeyboard.instance.removeHandler(_handleVolumeKey);
    _keyboardScrollTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _codeController.removeListener(_onCodeControllerChanged);
    _codeController.dispose();
    _currentSection.dispose();
    _progressNotifier.dispose();
    _forceExpand.dispose();
    _findController.dispose();
    _tocFilterController.dispose();
    super.dispose();
  }

  /// 当前这轮滚动是否由用户发起（拖动或拖动后的惯性）。
  /// 续读恢复 / TOC 跳转都是程序化动画，不能把它们的中间位置写成进度。
  bool _userScrollActive = false;

  /// 键盘翻页后短暂保留“用户主动滚动”标记，让进度照常落盘。
  Timer? _keyboardScrollTimer;

  void _onCodeControllerChanged() {
    if (mounted) setState(() {});
  }

  /// 按窗口宽度包正文列（规范 2.3）：>=1000dp 左侧 TOC 常驻侧栏双栏；
  /// 600–1000dp 竖屏居中限宽阅读带；手机原样。
  Widget _wrapBody(
    ThemeData theme,
    bool wideLayout,
    bool tabletPortrait,
    Widget content,
  ) {
    if (wideLayout) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.book != null)
            _buildBookTocSidebar(theme)
          else
            _buildTocSidebar(theme),
          const VerticalDivider(width: 1),
          Expanded(child: content),
        ],
      );
    }
    if (tabletPortrait) {
      // 居中限宽阅读带（约 560dp 内容带，行长可控）
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: content,
        ),
      );
    }
    return content;
  }

  /// 平板横屏 TOC 常驻侧栏（约 260dp）：当前节松绿高亮 + 右缘 3px 指示条。
  Widget _buildTocSidebar(ThemeData theme) {
    final scheme = theme.colorScheme;
    return Container(
      width: 260,
      color: ReadingPaper.resolve(context, AppPrefs.instance).background,
      child: _toc.isEmpty
          ? Center(
              child: Text(
                '暂无目录',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
            )
          : Column(
              children: [
                // 章节筛选：与手机端目录弹层同一状态（_tocFilter）
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _tocFilterController,
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 18),
                            suffixIcon: _tocFilter.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.close, size: 16),
                                    onPressed: () => setState(() {
                                      _tocFilter = '';
                                      _tocFilterController.clear();
                                    }),
                                  ),
                            hintText: '筛选章节',
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (v) => setState(() => _tocFilter = v),
                        ),
                      ),
                      // 单页覆盖：只改本文的编号显示，不动全局设置
                      IconButton(
                        tooltip: _effectiveTocNumbering
                            ? '关闭本文目录编号'
                            : '开启本文目录编号',
                        icon: Icon(
                          _effectiveTocNumbering
                              ? Icons.format_list_numbered
                              : Icons.format_list_bulleted,
                          size: 20,
                        ),
                        onPressed: () => _toggleTocNumbering(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _currentSection,
                    builder: (context, currentSection, _) {
                      final indices = _filteredTocIndices();
                      if (indices.isEmpty) {
                        return Center(
                          child: Text(
                            '无匹配章节',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        );
                      }
                      final numbering = _effectiveTocNumbering;
                      return ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: indices.length,
                      itemBuilder: (context, position) {
                        final i = indices[position];
                        final selected = i == currentSection;
                        // 按标题层级缩进（板面按 一/二/三级 呈现文档结构）
                        final level = (_toc[i].level - 1).clamp(0, 3);
                        final dark = theme.brightness == Brightness.dark;
                        return Material(
                          // 当前节：浅绿底 + 深绿字（板面样式，不遮全文显眼度）
                          color: selected
                              ? (dark ? const Color(0xFF23291F) : const Color(0xFFEDF5F0))
                              : Colors.transparent,
                          child: InkWell(
                            onTap: () => _jumpToHeadingTop(i),
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border(
                                  right: BorderSide(
                                    color: selected
                                        ? const Color(0xFF1F6F54)
                                        : Colors.transparent,
                                    width: 3,
                                  ),
                                ),
                              ),
                              padding: EdgeInsets.only(
                                left: 16.0 + level * 14,
                                right: 10,
                                top: 11,
                                bottom: 11,
                              ),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    if (numbering)
                                      TextSpan(
                                        text: '${_tocNumber(i)}  ',
                                        style: TextStyle(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    TextSpan(text: _toc[i].text),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: selected
                                      ? (dark
                                            ? const Color(0xFF7BC7A5)
                                            : const Color(0xFF1F6F54))
                                      : scheme.onSurface,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  /// 书目录的层级编号（1、1.1、1.1.1…）；每书开关未开启时返回 null。
  List<String>? get _bookNumbers {
    final book = widget.book;
    if (book == null) return null;
    final on = RepoMeta.readBookNumbering(widget.repoRoot, book.rootPath) ??
        AppPrefs.instance?.tocNumbering ??
        false;
    if (!on) return null;
    return computeChapterNumbers(
      [for (final chapter in book.chapters) chapter.depth],
    );
  }

  Widget _buildBookTocSidebar(ThemeData theme) {
    final book = widget.book!;
    final scheme = theme.colorScheme;
    final paper = ReadingPaper.resolve(context, AppPrefs.instance);
    final current = _siblingIndex < 0 ? 0 : _siblingIndex;
    // 一次算完：每行调用 getter 会重复读 .meta 并重建编号，长书非常卡。
    final numbers = _bookNumbers;
    return Container(
      width: 280,
      color: paper.background,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${current + 1} / ${book.chapters.length} 章',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.menu_book_outlined,
                  size: 18,
                  color: scheme.primary,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: book.chapters.length,
              itemBuilder: (context, index) => _bookChapterTile(
                theme,
                index,
                number: numbers?[index],
                onTap: () => _openSibling(_bookNote(book.chapters[index])),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showBookTocSheet() {
    final book = widget.book;
    if (book == null) return;
    final theme = Theme.of(context);
    final paper = ReadingPaper.resolve(context, AppPrefs.instance);
    final numbers = _bookNumbers;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: paper.background,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      '${book.chapters.length} 章',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: theme.colorScheme.outlineVariant,
              ),
              Flexible(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: book.chapters.length,
                  itemBuilder: (_, index) => _bookChapterTile(
                    theme,
                    index,
                    number: numbers?[index],
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _openSibling(_bookNote(book.chapters[index]));
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bookChapterTile(
    ThemeData theme,
    int index, {
    String? number,
    required VoidCallback onTap,
  }) {
    final book = widget.book!;
    final chapter = book.chapters[index];
    final selected = index == _siblingIndex;
    final scheme = theme.colorScheme;
    final green = scheme.primary;
    return Material(
      color: selected ? green.withAlpha(18) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: selected ? green : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          padding: EdgeInsets.only(
            left: 12.0 + chapter.depth * 14,
            right: 12,
            top: 10,
            bottom: 10,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    number ?? '${index + 1}',
                    style: TextStyle(
                      fontSize: 12,
                      color: selected ? green : scheme.onSurfaceVariant,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  chapter.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: selected ? green : scheme.onSurface,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (selected)
                Icon(
                  Icons.play_arrow_rounded,
                  size: 17,
                  color: green,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    // 顶部细进度条：按滚动比例实时更新
    final maxExtent = _scrollController.position.maxScrollExtent;
    _progressNotifier.value = maxExtent > 0
        ? (_scrollController.offset / maxExtent).clamp(0.0, 1.0)
        : 0;
    // 章节定位节流：避免每次滚动帧都遍历标题
    final now = DateTime.now();
    if (now.difference(_lastSectionUpdate) >=
        const Duration(milliseconds: 120)) {
      _lastSectionUpdate = now;
      _updateCurrentSection();
    }
    // 进度：询问一次是否跳回（不强转）；之后按 800ms 节流保存比例位置
    final position = _scrollController.position;
    final max = position.maxScrollExtent;
    if (_restorePending) {
      _maybeRestoreProgress();
      return;
    }
    // 只在用户真正拖动 / 惯性滚动时保存：续读恢复用的是 animateTo /
    // scrollToIndex，也会触发 listener——若一并保存，打开后立刻返回会把
    // 进度覆盖成动画中途的位置（实测 87% 被写成 55%）。
    if (_userScrollActive &&
        max > 0 &&
        now.difference(_lastProgressSave) >=
            const Duration(milliseconds: 800)) {
      _lastProgressSave = now;
      RepoMeta.saveProgressInfo(
        widget.repoRoot,
        widget.note.relativePath,
        (_scrollController.offset / max).clamp(0.0, 1.0),
        _lastHeadingIndex,
      );
    }
  }

  /// 首次布局完成后恢复上次阅读位置（也作为滚动时的兜底，只执行一次）。
  /// 打开即续读：自动跳回并给「从头读」撤销入口，不再弹模态框打断。
  void _maybeRestoreProgress() {
    if (!_restorePending || !mounted) return;
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.maxScrollExtent <= 0) return;
    _restorePending = false;
    final (saved, headingIdx) = RepoMeta.readProgressInfo(
      widget.repoRoot,
      widget.note.relativePath,
    );
    if (saved > 0.005) _restoreProgress(saved, headingIdx);
  }

  /// 有历史阅读进度时自动跳回上次位置（标题锚点优先，比纯比例恢复更准），
  /// 并给一个「从头读」的撤销入口。
  void _restoreProgress(double saved, int? headingIdx) {
    if (!mounted || !_scrollController.hasClients) return;
    final hasHeading =
        headingIdx != null &&
        headingIdx >= 0 &&
        headingIdx < _headingKeys.length;
    if (hasHeading) {
      // 懒渲染下目标标题可能还没构建，_jumpToHeadingTop 会走 scroll_to_index
      _jumpToHeadingTop(headingIdx);
    } else {
      final max = _scrollController.position.maxScrollExtent;
      _scrollController.animateTo(
        (saved * max).clamp(0.0, max),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    // 紧凑胶囊浮在右下 pill 上方（规范 3）：不遮正文；宽屏下也对齐
    // 阅读栏右侧（给右侧浮动副钮让位）
    final windowWidth = MediaQuery.sizeOf(context).width;
    const toastWidth = 280.0;
    final leftInset = (windowWidth - toastWidth - 100).clamp(16.0, windowWidth);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '已回到上次位置（约 ${(saved * 100).round()}%）',
          style: const TextStyle(
            color: Color(0xFFFBFAF6),
            fontSize: 12.5,
          ),
        ),
        backgroundColor: const Color(0xDD26241E), // rgba(38,36,30,.88)
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.only(
          left: leftInset,
          right: 84,
          bottom: 120,
        ),
        duration: const Duration(seconds: 3),
        // Flutter 3.47 起 action != null 默认 persist=true（永不超时），
        // 提示会一直压在页面上；必须显式关闭，保留超时消失
        persist: false,
        action: SnackBarAction(
          label: '从头读',
          textColor: const Color(0xFF7BC7A5),
          onPressed: _scrollToTop,
        ),
      ),
    );
  }

  /// 当前章节 = 最后一个已进入视口顶部的标题。
  /// 懒渲染下只检查已构建的标题（未构建的都在视口外）；附近一个都没
  /// 构建时保持上一次的章节，避免长章节里高亮闪没。
  void _updateCurrentSection() {
    if (_headingKeys.isEmpty || !_scrollController.hasClients) return;
    final viewport = _viewportKey.currentContext?.findRenderObject();
    var current = -1;
    for (var i = 0; i < _headingKeys.length; i++) {
      final ro = _headingKeys[i].currentContext?.findRenderObject();
      if (ro is! RenderBox) continue;
      final dy = viewport is! RenderBox
          ? double.infinity
          : ro.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (dy <= 120) {
        current = i;
      }
    }
    if (current < 0) return;
    if (current != _currentSection.value) {
      _currentSection.value = current;
      _lastHeadingIndex = current;
    }
  }

  Future<String> _load() async {
    final body = await _controller.load();
    _headingKeys
      ..clear()
      ..addAll(List.generate(_controller.toc.length, (_) => GlobalKey()));
    // FutureBuilder 只重建正文子树，不会重建 body 外的 TOC 侧栏；
    // 目录解析完成后主动整页刷新，否则平板侧栏一直「暂无目录」
    if (mounted) setState(() {});

    // 从搜索结果进入：自动打开查找条并定位到第一处命中。跳转依赖布局
    // 完成（标题锚点/滚动范围），放到首帧之后；同时跳过续读恢复，
    // 避免两个滚动动作互相打架
    final initialFind = (widget.initialFindQuery ?? '').trim();
    if (initialFind.isNotEmpty) {
      _restorePending = false;
      _findOpen = true;
      _findQuery = initialFind;
      _findController.text = initialFind;
      _findMatches = findTextMatches(body, initialFind);
      _findIndex = _findMatches.isEmpty ? -1 : 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // 上一篇文章的「已回到上次位置」提示会随根级 SnackBar 跟过来，
        // 在搜索结果打开的新文章上显示会造成误解
        ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
        if (_findMatches.isNotEmpty) _jumpToMatch(0);
      });
    } else if (widget.initialFraction != null) {
      // 从书签进入：跳过续读，加载后直接落到书签位置
      _restorePending = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _jumpToFractionWhenReady(widget.initialFraction!);
      });
    }

    // 首帧布局完成后恢复位置：不依赖用户先滚一下才触发
    if (_restorePending) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _maybeRestoreProgress(),
      );
    }
    // Raw 分支不在 FutureBuilder 里，加载完成时若正停在 raw 需要主动刷新，
    // 否则会一直显示空内容。
    if (mounted && _showRaw) setState(() {});
    return body;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 平板形态（规范 2.3）：>=1000dp 横屏 TOC 常驻侧栏双栏；
    // 600–1000dp 竖屏居中限宽阅读带。窗口尺寸变化会触发重建。
    final windowWidth = MediaQuery.sizeOf(context).width;
    // 嵌入栏宽通常只有半屏，不能按整窗宽度启用侧栏/限宽带。
    final wideLayout = !widget.embedded && windowWidth >= 1000;
    final tabletPortrait =
        !widget.embedded && windowWidth >= 600 && windowWidth < 1000;
    final dark = theme.brightness == Brightness.dark;
    // 阅读纸色（白纸/sepia、柔和暗/OLED 纯黑）：仅覆盖阅读面背景体系
    final paper = ReadingPaper.resolve(context, AppPrefs.instance);
    return DesktopShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _toggleFindShortcut,
        const SingleActivator(LogicalKeyboardKey.escape): _closeFindShortcut,
        const SingleActivator(LogicalKeyboardKey.pageDown): () =>
            _keyboardPage(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () =>
            _keyboardPage(-1),
        const SingleActivator(LogicalKeyboardKey.space): () => _keyboardPage(1),
        const SingleActivator(LogicalKeyboardKey.space, shift: true): () =>
            _keyboardPage(-1),
        const SingleActivator(LogicalKeyboardKey.home): _keyboardTop,
        const SingleActivator(LogicalKeyboardKey.end): _keyboardBottom,
      },
      child: widget.embedded
          ? _buildEmbeddedPane(theme, paper, wideLayout)
          : Scaffold(
        backgroundColor: paper.background,
        appBar: AppBar(
          backgroundColor: paper.appBar,
          foregroundColor: paper.onAppBar,
          title: Text(
            _title ?? widget.note.fileName,
            overflow: TextOverflow.ellipsis,
          ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: ValueListenableBuilder<double>(
            valueListenable: _progressNotifier,
            builder: (context, value, _) => _showRaw
                // raw 无阅读进度可言；value:null 的 indeterminate
                // 形态是一条持续动画的横线，看着像在加载
                ? const SizedBox(height: 2)
                : LinearProgressIndicator(value: value, minHeight: 2),
          ),
        ),
        actions: [
          // 窄屏书内阅读：书级目录走底部弹层；宽屏已常驻左栏。
          if (widget.book != null && !wideLayout)
            IconButton(
              tooltip: '书目录',
              icon: const Icon(Icons.library_books_outlined),
              onPressed: _showBookTocSheet,
            ),
          // Raw 模式复用代码查看器的工具条：查找/大纲/换行都在源码坐标系里；
          // 渲染视图仍用阅读页自己的正文查找（按章节定位）。
          if (_showRaw) ...[
            IconButton(
              tooltip: '大纲',
              icon: const Icon(Icons.toc_outlined),
              onPressed: _rawOutline.isEmpty
                  ? null
                  : () => _codeController.showOutline(context),
            ),
            IconButton(
              tooltip: _codeController.findOpen ? '关闭查找' : '查找',
              icon: Icon(
                _codeController.findOpen ? Icons.search_off : Icons.search,
              ),
              onPressed: _codeController.toggleFind,
            ),
            IconButton(
              tooltip: _codeController.wrap ? '关闭自动换行' : '自动换行',
              icon: Icon(
                Icons.wrap_text,
                color: _codeController.wrap ? theme.colorScheme.primary : null,
              ),
              onPressed: _codeController.toggleWrap,
            ),
          ] else
            IconButton(
              tooltip: _findOpen ? '关闭查找' : '查找',
              icon: Icon(_findOpen ? Icons.search_off : Icons.search),
              onPressed: _toggleFind,
            ),
          IconButton(
            tooltip: _starred ? '取消收藏' : '收藏',
            icon: Icon(
              _starred ? Icons.star_rounded : Icons.star_outline_rounded,
              color: _starred ? const Color(0xFFF5B301) : null,
            ),
            onPressed: () {
              setState(() {
                _starred = RepoMeta.toggleStar(
                  widget.repoRoot,
                  widget.note.relativePath,
                );
              });
            },
          ),
          if (_tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InkWell(
                onTap: _openTagFilter,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 2,
                  ),
                  child: Text(
                    _tags.map((t) => '#$t').join('  '),
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: '更多',
            onSelected: (v) {
              switch (v) {
                case 'raw':
                  final enteringRaw = !_showRaw;
                  // 进 raw 时收起阅读正文的查找条，两套查找互不干扰
                  if (enteringRaw) _closeFind();
                  setState(() => _showRaw = enteringRaw);
                case 'font':
                  _showFontSheet();
                case 'web':
                  _openWebReader();
                case 'bookmark':
                  _addBookmark();
                case 'bookmarks':
                  _showBookmarksSheet();
                case 'copy':
                  _copyFullTextWithChoice();
                case 'exportImage':
                  _exportLongImage();
                case 'shareCard':
                  _exportShareCard();
                case 'edit':
                  _openEditor();
              }
            },
            itemBuilder: (_) => [
              // 分组结构（规范 2.2）：阅读 / 书签 / 导出与分享；
              // 8 项原文不增删，仅复制全文合并为一项
              _menuHeader('阅读'),
              PopupMenuItem(
                value: 'raw',
                height: 40,
                child: Row(
                  children: [
                    const Icon(Icons.code, size: 17),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_showRaw ? '渲染视图' : 'Raw 模式')),
                    Text(
                      _showRaw ? '开' : '关',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              // 字号只影响渲染视图；raw 固定代码字号 13
              if (!_showRaw)
                PopupMenuItem(
                  value: 'font',
                  height: 40,
                  child: Row(
                    children: [
                      const Icon(Icons.format_size, size: 17),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('字号')),
                      Text(
                        '标准',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              // 实验入口：用离线 WebView 前端渲染同一篇正文，便于对照
              // 复杂 HTML 的支持度；不改现有原生渲染路径。
              PopupMenuItem(
                value: 'web',
                height: 40,
                child: Row(
                  children: [
                    const Icon(Icons.language, size: 17),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('网页渲染')),
                    Text(
                      '实验',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (!_showRaw) ...[
                _menuHeader('书签'),
                PopupMenuItem(
                  value: 'bookmark',
                  height: 40,
                  child: Row(
                    children: [
                      const Icon(Icons.bookmark_add_outlined, size: 17),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('在此处加书签')),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'bookmarks',
                  height: 40,
                  child: Row(
                    children: [
                      const Icon(Icons.bookmark_outline, size: 17),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('书签列表')),
                      Text(
                        '${_noteBookmarks.length}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              _menuHeader('导出与分享'),
              // 复制全文合并为一项，右侧子值提示当前选择，点击出二级选择
              PopupMenuItem(
                value: 'copy',
                height: 40,
                child: Row(
                  children: [
                    const Icon(Icons.copy_outlined, size: 17),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('复制全文')),
                    Text(
                      'MD / 纯文本',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              // 编辑仅面向本地镜像 md（边界：仓库文件只读）
              if (_isLocalMirrorMd)
                PopupMenuItem(
                  value: 'edit',
                  height: 40,
                  child: Row(
                    children: [
                      const Icon(Icons.edit_outlined, size: 17),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('编辑')),
                    ],
                  ),
                ),
              // raw 模式下没有渲染内容，长图/卡片无从生成
              if (!_showRaw) ...[
                PopupMenuItem(
                  value: 'exportImage',
                  height: 40,
                  child: Row(
                    children: [
                      const Icon(Icons.image_outlined, size: 17),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('导出长图')),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'shareCard',
                  height: 40,
                  child: Row(
                    children: [
                      const Icon(Icons.ios_share_outlined, size: 17),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('分享卡片')),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 长图导出进行中：副钮位显示进度（生成整篇 PNG 可能需要一两秒）
          if (_exportingImage) ...[
            const FloatingActionButton.small(
              heroTag: 'exporting',
              tooltip: '正在生成图片',
              onPressed: null,
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            const SizedBox(height: 8),
          ],
          // raw 模式下没有渲染锚点，不提供目录；宽屏侧栏即目录（规范 2.3）
          if (!_showRaw && !wideLayout) ...[
            // TOC 主钮：48×48 圆形，纸白底描边 + 松绿图标——与副钮同一家族，
            // 不再使用实心松绿底（用户反馈：在阅读页过于显眼）
            Tooltip(
              message: '目录',
              child: Material(
                color: dark ? const Color(0xFF2A2924) : Colors.white,
                shape: CircleBorder(
                  side: BorderSide(
                    color: dark ? const Color(0xFF3A382F) : const Color(0xFFE5E2D8),
                    width: 1.2,
                  ),
                ),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _showTocSheet,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(
                      Icons.article_outlined,
                      color: dark
                          ? const Color(0xFF7BC7A5)
                          : const Color(0xFF1F6F54),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          // 副钮：36×36 白底描边（raw 下保留回顶/到文末语义）
          _ReaderFabSmall(
            tooltip: '回到顶部',
            onPressed: _showRaw ? _codeController.scrollToTop : _scrollToTop,
            icon: Icons.keyboard_arrow_up,
          ),
          const SizedBox(height: 8),
          _ReaderFabSmall(
            tooltip: '跳到文末',
            onPressed: _showRaw
                ? _codeController.scrollToBottom
                : _scrollToBottom,
            icon: Icons.keyboard_arrow_down,
          ),
        ],
      ),
      body: _wrapBody(
        theme,
        wideLayout,
        tabletPortrait,
        _buildBodyContent(theme),
      ),
        bottomNavigationBar: _buildFooterNav(theme),
      ),
    );
  }

  /// 正文区（查找条 + 渲染/源码视图），由完整页面与嵌入栏共用。
  Widget _buildBodyContent(ThemeData theme) {
    return Column(
      children: [
        if (!_showRaw && _findOpen) _buildFindBar(theme),
        Expanded(
          child: _showRaw
              ? _buildRawView()
              : FutureBuilder<String>(
                  future: _content,
                  builder: (context, snapshot) {
                    // 加载失败（文件损坏/ipynb JSON 无效等）明确提示，
                    // 不能落到 !hasData 分支永远转圈
                    if (snapshot.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            '加载失败：${snapshot.error}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final fontSize = _fontSizes[_fontIndex];
                    final isDark = theme.brightness == Brightness.dark;
                    final config = _markdownConfig(theme, isDark, fontSize);
                    return _renderBody(snapshot.data!, theme, config);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEmbeddedPane(
    ThemeData theme,
    ReadingPaper paper,
    bool wideLayout,
  ) {
    return Stack(
      children: [
        Column(
          children: [
            _buildEmbeddedBar(theme, paper),
            Expanded(
              child: _wrapBody(
                theme,
                false,
                false,
                _buildBodyContent(theme),
              ),
            ),
            _buildFooterNav(theme),
          ],
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_exportingImage) ...[
                const FloatingActionButton.small(
                  heroTag: 'embedded-exporting',
                  tooltip: '正在生成图片',
                  onPressed: null,
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              _ReaderFabSmall(
                tooltip: '回到顶部',
                onPressed: _showRaw
                    ? _codeController.scrollToTop
                    : _scrollToTop,
                icon: Icons.keyboard_arrow_up,
              ),
              const SizedBox(height: 8),
              _ReaderFabSmall(
                tooltip: '跳到文末',
                onPressed: _showRaw
                    ? _codeController.scrollToBottom
                    : _scrollToBottom,
                icon: Icons.keyboard_arrow_down,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmbeddedBar(ThemeData theme, ReadingPaper paper) {
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      color: paper.onAppBar,
      fontWeight: FontWeight.w600,
    );
    return Material(
      color: paper.appBar,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTheme.merge(
            data: IconThemeData(color: paper.onAppBar),
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  if (widget.leading != null) widget.leading!,
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: widget.leading == null ? 16 : 4,
                        right: 8,
                      ),
                      child: Text(
                        _title ?? widget.note.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                    ),
                  ),
                  if (widget.book != null)
                    IconButton(
                      tooltip: '书目录',
                      icon: const Icon(Icons.library_books_outlined),
                      onPressed: _showBookTocSheet,
                    ),
                  IconButton(
                    tooltip: _findOpen ? '关闭查找' : '查找',
                    icon: Icon(_findOpen ? Icons.search_off : Icons.search),
                    onPressed: _toggleFind,
                  ),
                  IconButton(
                    tooltip: _starred ? '取消收藏' : '收藏',
                    icon: Icon(
                      _starred ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: _starred ? const Color(0xFFF5B301) : null,
                    ),
                    onPressed: () {
                      setState(() {
                        _starred = RepoMeta.toggleStar(
                          widget.repoRoot,
                          widget.note.relativePath,
                        );
                      });
                    },
                  ),
                  IconButton(
                    tooltip: '更多',
                    icon: const Icon(Icons.more_vert),
                    onPressed: _showEmbeddedMenu,
                  ),
                ],
              ),
            ),
          ),
          ValueListenableBuilder<double>(
            valueListenable: _progressNotifier,
            builder: (context, value, _) => _showRaw
                ? const SizedBox(height: 2)
                : LinearProgressIndicator(value: value, minHeight: 2),
          ),
        ],
      ),
    );
  }

  Future<void> _showEmbeddedMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        Widget tile(
          String value,
          IconData icon,
          String label, {
          String? detail,
        }) {
          return ListTile(
            leading: Icon(icon, size: 20),
            title: Text(label),
            trailing: detail == null
                ? null
                : Text(
                    detail,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
            onTap: () => Navigator.pop(sheetContext, value),
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.book != null)
                  tile('bookToc', Icons.library_books_outlined, '书目录'),
                if (!_showRaw)
                  tile('toc', Icons.article_outlined, '目录'),
                tile(
                  'raw',
                  Icons.code,
                  _showRaw ? '渲染视图' : 'Raw 模式',
                  detail: _showRaw ? '开' : '关',
                ),
                if (!_showRaw)
                  tile('font', Icons.format_size, '字号', detail: '标准'),
                if (!_showRaw)
                  tile('bookmark', Icons.bookmark_add_outlined, '在此处加书签'),
                if (!_showRaw)
                  tile(
                    'bookmarks',
                    Icons.bookmark_outline,
                    '书签列表',
                    detail: '${_noteBookmarks.length}',
                  ),
                tile('copy', Icons.copy_outlined, '复制全文', detail: 'MD / 纯文本'),
                if (_isLocalMirrorMd)
                  tile('edit', Icons.edit_outlined, '编辑'),
                if (!_showRaw)
                  tile('exportImage', Icons.image_outlined, '导出长图'),
                if (!_showRaw)
                  tile('shareCard', Icons.ios_share_outlined, '分享卡片'),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'bookToc':
        _showBookTocSheet();
      case 'toc':
        _showTocSheet();
      case 'raw':
        final enteringRaw = !_showRaw;
        if (enteringRaw) _closeFind();
        setState(() => _showRaw = enteringRaw);
      case 'font':
        _showFontSheet();
      case 'bookmark':
        _addBookmark();
      case 'bookmarks':
        _showBookmarksSheet();
      case 'copy':
        _copyFullTextWithChoice();
      case 'edit':
        _openEditor();
      case 'exportImage':
        _exportLongImage();
      case 'shareCard':
        _exportShareCard();
    }
  }

  /// 复制全文二级选择（规范 2.2：菜单合并为一项，点击后选 MD 或纯文本）。
  Future<void> _copyFullTextWithChoice() async {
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
    if (!mounted) return;
    if (choice == 'text') {
      await _copyPlainText();
    } else if (choice == 'md') {
      await _copyFullText();
    }
  }

  /// ⋮ 菜单分组标题（规范 2.2：11px #A5A296 加宽字距，不可点）。
  PopupMenuItem<String> _menuHeader(String text) {
    return PopupMenuItem<String>(
      enabled: false,
      height: 32,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          letterSpacing: 1.5,
          color: Color(0xFFA5A296),
        ),
      ),
    );
  }

  /// 复制整篇 Markdown 源码到剪贴板（复制全文）。
  Future<void> _copyFullText() async {
    final raw = _rawSource;
    if (raw == null || raw.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('内容尚未加载完成')));
      return;
    }
    await Clipboard.setData(ClipboardData(text: raw));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已复制全文（Markdown）')));
    }
  }

  /// 当前文章是否是本地镜像里的 md（编辑入口只对它开放）。
  bool get _isLocalMirrorMd =>
      widget.note.isMarkdown &&
      LocalFolderService.isLocalMirror(widget.repoRoot);

  /// 打开实验性 Web 渲染页：保留当前原生页面在导航栈里，返回即可对照。
  void _openWebReader() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WebReaderPage(
          note: widget.note,
          repoRoot: widget.repoRoot,
        ),
      ),
    );
  }

  /// 进编辑器；保存返回后重载正文，让修改立即反映在阅读页。
  Future<void> _openEditor() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => MarkdownEditorPage(
          filePath: widget.note.absolutePath,
          mirrorRoot: widget.repoRoot,
          displayTitle: _title ?? widget.note.fileName,
          relativePath: widget.note.relativePath,
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() => _content = _load());
    }
  }

  /// 复制整篇为纯文本（纯文本导出）：
  /// GFM AST 提取正文，剥掉 Markdown 语法标记，直接可粘贴到聊天工具。
  Future<void> _copyPlainText() async {
    final raw = _rawSource;
    if (raw == null || raw.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('内容尚未加载完成')));
      return;
    }
    await Clipboard.setData(ClipboardData(text: markdownToPlainText(raw)));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已复制全文（纯文本）')));
    }
  }

  /// 导出长图（长图导出）：整篇正文截取为一张 PNG
  /// 并调起系统分享（微信/QQ 等直接选会话发送）。正文为非懒加载 Column，
  /// RepaintBoundary 离屏图层即完整内容，与滚动位置无关。
  ///
  /// 截图截的是当前视图状态：导出前先置位强制展开信号（折叠代码/折叠块
  /// 全部展开），两帧稳定后截图，完成后复位——用户手动展开的状态不受影响。
  /// 产物同时存入系统相册「PullRead」（保存失败不阻断分享）。
  Future<void> _exportLongImage() async {
    if (_exportingImage) return;
    setState(() => _exportingImage = true);
    final messenger = ScaffoldMessenger.of(context);
    // dpr 在首个 await 前采集：避免跨 async gap 使用 context
    final dpr = MediaQuery.of(context).devicePixelRatio;
    ui.Image? image;
    try {
      // 懒渲染下整篇还没构建：先切回一次性布局，同时强制展开全部折叠区。
      // 等三帧让重排（含表格/mermaid 重测量）落定，再取最终高度
      _forceExpand.value = true;
      if (mounted) {
        setState(() => _eagerForCapture = true);
      }
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _bodyCaptureKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) {
        throw Exception('正文尚未完成布局');
      }
      // GPU 纹理高度上限（保守值）：超高长图先预降采样，否则 toImage
      // 直接失败或产出被裁剪的坏图
      const maxTexture = 16384.0;
      final target = boundary.size.height * dpr;
      var ratio = target > maxTexture ? dpr * maxTexture / target : dpr;
      for (var attempt = 0; attempt < 4; attempt++) {
        try {
          final img = await boundary.toImage(pixelRatio: ratio);
          final want = (boundary.size.height * ratio).round();
          if ((img.height - want).abs() <= 2) {
            image = img;
            break;
          }
          // 极端设备上 toImage 不抛异常但按上限裁剪：高度不符即重来
          img.dispose();
        } on Object {
          // 纹理超限：降采样重试
        }
        ratio /= 2;
      }
      if (image == null) {
        throw Exception('内容过长，已降到最低清晰度仍无法生成');
      }
      ByteData? bytes;
      try {
        bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (bytes == null) throw Exception('PNG 编码失败');
      // 尽快还原视图状态，再走保存/分享的慢 IO
      _forceExpand.value = false;
      if (mounted) {
        setState(() => _eagerForCapture = false);
      }
      await WidgetsBinding.instance.endOfFrame;
      await _savePngAndShare(
        bytes.buffer.asUint8List(),
        messenger,
        name: 'pullread-${DateTime.now().millisecondsSinceEpoch}',
      );
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
    } finally {
      // 兜底还原：任何提前 return/异常路径都不得把页面留在强制展开态
      _forceExpand.value = false;
      if (mounted) {
        setState(() {
          _eagerForCapture = false;
          _exportingImage = false;
        });
      }
    }
  }

  /// PNG 产物落地共用尾段（长图/分享卡片共用）：存入系统相册「PullRead」
  /// （保存失败如拒绝权限只提示，不阻断分享），再调起系统分享。
  Future<void> _savePngAndShare(
    Uint8List png,
    ScaffoldMessengerState messenger, {
    required String name,
  }) async {
    final outcome = await saveImageBytesToGallery(png, name: name);
    if (outcome == GallerySaveOutcome.saved) {
      messenger.showSnackBar(const SnackBar(content: Text('已保存到相册「PullRead」')));
    } else if (outcome == GallerySaveOutcome.denied) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text('未获得相册权限，仅生成分享文件'),
          action: SnackBarAction(
            label: '去设置',
            onPressed: () => AppSettings.openAppSettings(),
          ),
        ),
      );
    }
    await shareImageBytes(png, name: name, text: _title, extension: '.png');
  }

  /// 分享卡片（分享卡片）：标题 + 首段摘要 + 来源仓库
  /// 的 4:5 竖版卡片图。不走 RepaintBoundary 截屏，Canvas + TextPainter 离屏
  /// 绘制：固定尺寸无纹理上限问题，也不受折叠区/滚动状态影响。
  /// 配色跟随亮暗主题（表面色 + 松绿品牌点缀），与长图共用存相册+分享尾段。
  Future<void> _exportShareCard() async {
    if (_exportingImage) return;
    setState(() => _exportingImage = true);
    final messenger = ScaffoldMessenger.of(context);
    // dpr 在首个 await 前采集：避免跨 async gap 使用 context
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final theme = Theme.of(context);
    final raw = _rawSource;
    try {
      if (raw == null || raw.isEmpty) {
        throw Exception('内容尚未加载完成');
      }
      final png = await _renderShareCard(
        title: _title ?? widget.note.fileName,
        summary: firstParagraphOfMarkdown(raw),
        source:
            RepoMeta.read(widget.repoRoot)?.source ??
            widget.repoRoot.split(Platform.pathSeparator).last,
        date: _cardDate(DateTime.now()),
        scheme: theme.colorScheme,
        textTheme: theme.textTheme,
        dpr: dpr,
      );
      await _savePngAndShare(
        png,
        messenger,
        name: 'pullread-card-${DateTime.now().millisecondsSinceEpoch}',
      );
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('卡片生成失败：$e')));
    } finally {
      if (mounted) setState(() => _exportingImage = false);
    }
  }

  /// 卡片日期行：2026-10-27 形式，来源行用
  static String _cardDate(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  /// 离屏绘制分享卡片。860×1075 逻辑像素（4:5），按 dpr 放大保证清晰度。
  /// 纯 Canvas/TextPainter 同步布局，卡片尺寸小、开销可忽略。
  static Future<Uint8List> _renderShareCard({
    required String title,
    required String summary,
    required String source,
    required String date,
    required ColorScheme scheme,
    required TextTheme textTheme,
    required double dpr,
  }) async {
    const w = 860.0;
    const h = 1075.0;
    const pad = 72.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr);

    // 配色跟随亮暗主题：表面底色 + onSurface 标题 + onSurfaceVariant 摘要，
    // 品牌点缀用 primary（Colors.teal 种子色派生的松绿）
    final fg = scheme.onSurface;
    final sub = scheme.onSurfaceVariant;
    final brand = scheme.primary;
    canvas.drawRect(
      Offset.zero & const Size(w, h),
      ui.Paint()..color = scheme.surface,
    );

    // 只布局不绘制：由调用处决定落笔位置
    TextPainter layout(
      String text, {
      required double fontSize,
      required Color color,
      FontWeight weight = FontWeight.w400,
      double height = 1.4,
      int maxLines = 1,
    }) {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: textTheme.bodyMedium!.copyWith(
            fontSize: fontSize,
            color: color,
            fontWeight: weight,
            height: height,
          ),
        ),
        maxLines: maxLines,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w - pad * 2);
    }

    // 顶部品牌字
    final brandTp = layout(
      'PullRead 拉读',
      fontSize: 28,
      color: brand,
      weight: FontWeight.w600,
    );
    brandTp.paint(canvas, Offset(pad, pad));

    // 品牌条 + 标题
    var y = pad + brandTp.height + 64;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(pad, y, 56, 10),
        const Radius.circular(5),
      ),
      ui.Paint()..color = brand,
    );
    y += 38;
    final titleTp = layout(
      title,
      fontSize: 56,
      color: fg,
      weight: FontWeight.w700,
      height: 1.3,
      maxLines: 4,
    );
    titleTp.paint(canvas, Offset(pad, y));
    y += titleTp.height + 36;

    // 首段摘要（可缺：纯代码/列表文档没有 <p> 段落）
    if (summary.isNotEmpty) {
      final summaryTp = layout(
        summary,
        fontSize: 32,
        color: sub,
        height: 1.6,
        maxLines: 5,
      );
      summaryTp.paint(canvas, Offset(pad, y));
    }

    // 底部：细分隔线 + 来源行（锚定到底边）
    final lineY = h - pad - 76;
    canvas.drawRect(
      Rect.fromLTWH(pad, lineY, w - pad * 2, 1),
      ui.Paint()..color = scheme.outlineVariant,
    );
    final sourceTp = layout('$source · $date', fontSize: 26, color: sub);
    sourceTp.paint(canvas, Offset(pad, lineY + 32));

    final picture = recorder.endRecording();
    final image = picture.toImageSync((w * dpr).round(), (h * dpr).round());
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }

  /// 手势翻页（阅读操作手感）：正文区域左右快速滑动切换
  /// 上一篇/下一篇。代码块/表格内部的横向滚动视图在手势竞技场中优先，
  /// 横滑它们不会误触翻页；慢速拖动（<500px/s）也不触发。
  void _openSiblingByDrag(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    if (v.abs() < 500) return;
    if (v < 0) {
      _openNextSibling();
    } else {
      _openPrevSibling();
    }
  }

  void _openPrevSibling() {
    if (_siblings.isEmpty || _siblingIndex <= 0) return;
    _openSibling(_siblings[_siblingIndex - 1]);
  }

  void _openNextSibling() {
    if (_siblings.isEmpty ||
        _siblingIndex < 0 ||
        _siblingIndex >= _siblings.length - 1) {
      return;
    }
    _openSibling(_siblings[_siblingIndex + 1]);
  }

  /// 音量键翻页（阅读操作手感）：阅读页内音量上/下键滚动一屏，
  /// 返回 handled 阻止系统调整音量。非本页按键一律放行。
  bool _handleVolumeKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    final up = key == LogicalKeyboardKey.audioVolumeUp;
    final down = key == LogicalKeyboardKey.audioVolumeDown;
    if (!up && !down) return false;
    if (!_scrollController.hasClients) return false;
    final pos = _scrollController.position;
    final target = (pos.pixels + (down ? 1 : -1) * pos.viewportDimension * 0.9)
        .clamp(0.0, pos.maxScrollExtent);
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
    return true;
  }

  /// 跳到仓库内 `subPath` 对应的目录页（'' = 仓库根）。
  /// 面包屑与文末导航按钮共用。
  /// 收藏/最近阅读直达时栈里没有目录页：先退栈到仓库根（没有则在
  /// 首页之上补推一个），再把途中各级目录页依次推入，保证返回栈完整。
  void _openRepoDir(String subPath) {
    var foundRepoRoute = false;
    Navigator.of(context).popUntil((route) {
      if (route.settings.name == 'repo-root') {
        foundRepoRoute = true;
        return true;
      }
      return route.isFirst;
    });
    if (!foundRepoRoute) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RepoPage(repoDir: Directory(widget.repoRoot)),
          settings: const RouteSettings(name: 'repo-root'),
        ),
      );
    }
    // 逐级推入从仓库根到目标目录之间的路径（subPath 的每一段）
    final target = subPath.isEmpty ? const <String>[] : subPath.split('/');
    for (var depth = 1; depth <= target.length; depth++) {
      final path = target.sublist(0, depth).join('/');
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              RepoPage(repoDir: Directory(widget.repoRoot), subPath: path),
        ),
      );
    }
  }

  /// 文首面包屑：文件夹图标 + 仓库 / 目录路径，与正文区分。
  /// 仓库与每一级目录都是独立点击目标，跳到各自的目录页；
  /// 根目录文章（无目录层级）不显示。
  Widget _buildBreadcrumb(ThemeData theme) {
    final repoName = widget.repoRoot.split(Platform.pathSeparator).last;
    final dirSegments =
        widget.note.relativePath.replaceAll('\\', '/').split('/')
          ..removeLast()
          ..removeWhere((s) => s.isEmpty);
    if (dirSegments.isEmpty) return const SizedBox.shrink();
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    // 单行横向滚动：长目录名不再把面包屑撑成多行、挤压正文。
    // 这里不能再用 Flexible（横向滚动给 Row 的是无界宽度，Flexible 会报错），
    // 每段保持不换行，超长路径靠横向拖动查看。
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.folder_outlined,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            // 仓库根
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => _openRepoDir(''),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                child: Text(
                  repoName,
                  style: style,
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
            for (var i = 0; i < dirSegments.length; i++) ...[
              Text(' / ', style: style, maxLines: 1, softWrap: false),
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () =>
                    _openRepoDir(dirSegments.sublist(0, i + 1).join('/')),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 4,
                  ),
                  child: Text(
                    dirSegments[i],
                    style: style,
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 文末导航：回到上级目录 / 回到仓库首页，替代纯留白。
  /// 上级目录跳到父目录页，仓库首页跳到仓库根；共用 _openRepoDir。
  Widget _buildEndNav(ThemeData theme) {
    final repoName = widget.repoRoot.split(Platform.pathSeparator).last;
    final dirSegments =
        widget.note.relativePath.replaceAll('\\', '/').split('/')
          ..removeLast()
          ..removeWhere((s) => s.isEmpty);
    final parentPath = dirSegments.isEmpty ? '' : dirSegments.join('/');

    Widget button(IconData icon, String label, VoidCallback onTap) =>
        OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            foregroundColor: theme.colorScheme.onSurfaceVariant,
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          // 自绘内容并 center：.icon 构造在拉伸宽度时会靠左排布
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );

    // 外层 _renderBody 的 Column（CrossAxisAlignment.start）给有界宽度，
    // 这里 Center + 3/5 比例才能真正居中限宽（无界宽度下 Center 会收缩）。
    return Center(
      child: FractionallySizedBox(
        widthFactor: 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            button(
              Icons.arrow_upward,
              dirSegments.isEmpty ? '目录' : dirSegments.last,
              () => _openRepoDir(parentPath),
            ),
            const SizedBox(height: 8),
            button(Icons.home_outlined, repoName, () => _openRepoDir('')),
          ],
        ),
      ),
    );
  }

  /// 底部常驻翻页条：上一篇/下一篇始终可用，不必滚到文末。
  /// 同目录仅一篇或索引未就绪时不显示。
  Widget _buildFooterNav(ThemeData theme) {
    if (_siblings.isEmpty || _siblingIndex < 0 || _siblings.length < 2) {
      return const SizedBox.shrink();
    }
    // 上一篇/下一篇 pill 始终显示（用户确认：不再滚动收起）
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: _PrevNextNav(
          siblings: _siblings,
          labels: _siblingTitles,
          index: _siblingIndex,
          onOpen: _openSibling,
        ),
      ),
    );
  }

  /// 测量驱动的表格自动切档（按表）：固有列宽首帧渲染后，该表溢出超过
  /// 视口宽（即自然宽度 > 2 倍屏宽）时单独切换为换行档。
  /// 仅在跟随设置默认时生效——wideTable 开关开启或该表已被手动指定档位
  /// （点过其右上角按钮）都不再自动切换。
  void _onTableOverflow(double overflow, int index) {
    if (!mounted || _tableWrapOverrides.containsKey(index)) return;
    if (AppPrefs.instance?.wideTable ?? false) return;
    final viewport = MediaQuery.of(context).size.width;
    if (overflow > viewport) {
      setState(() => _tableWrapOverrides[index] = true);
    }
  }

  /// 切换单个表格的档位（其右上角悬浮按钮）。
  void _toggleTableMode(int index) {
    setState(() => _tableWrapOverrides[index] = !_tableWraps(index));
  }

  MarkdownConfig _markdownConfig(
    ThemeData theme,
    bool isDark,
    double fontSize,
  ) {
    return MarkdownConfig(
      configs: [
        _H1Config(
          style: theme.textTheme.headlineLarge!.copyWith(
            fontSize: 30,
            height: 1.35,
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onSurface,
          ),
        ),
        _H2Config(
          style: theme.textTheme.headlineSmall!.copyWith(
            fontSize: 24,
            height: 1.35,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
          ),
        ),
        _H3Config(
          style: theme.textTheme.titleLarge!.copyWith(
            fontSize: 20,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
        H4Config(
          style: theme.textTheme.titleMedium!.copyWith(
            fontSize: 17,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
        PConfig(
          textStyle: theme.textTheme.bodyLarge!.copyWith(
            fontSize: fontSize,
            height: AppPrefs.instance?.lineHeight ?? 1.75,
          ),
        ),
        ListConfig(
          marker: (isOrdered, depth, index) {
            if (isOrdered) {
              return Text(
                '${index + 1}.',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontSize: fontSize,
                  height: AppPrefs.instance?.lineHeight ?? 1.75,
                  fontWeight: FontWeight.w600,
                ),
              );
            }
            return Container(
              width: (6 - depth).toDouble(),
              height: (6 - depth).toDouble(),
              margin: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withAlpha(255 - depth * 60),
                shape: BoxShape.circle,
              ),
            );
          },
        ),
        CheckBoxConfig(
          builder: (checked) => Icon(
            checked ? Icons.check_box : Icons.check_box_outline_blank,
            size: 20,
            color: theme.colorScheme.primary,
          ),
        ),
        LinkConfig(
          style: theme.textTheme.bodyLarge!.copyWith(
            fontSize: fontSize,
            color: isDark
                ? theme.colorScheme.tertiary
                : const Color(0xff0969da),
            decoration: TextDecoration.underline,
            decorationColor: isDark
                ? theme.colorScheme.tertiary.withAlpha(120)
                : const Color(0xff0969da).withAlpha(80),
          ),
          onTap: _onLinkTap,
        ),
        BlockquoteConfig(
          sideColor: isDark
              ? theme.colorScheme.outline
              : const Color(0xffd0d7de),
          textColor: theme.colorScheme.onSurfaceVariant,
        ),
        CodeConfig(
          style: currentCodeFontStyle().copyWith(
            backgroundColor: isDark
                ? theme.colorScheme.surfaceContainerHighest.withAlpha(204)
                : const Color(0xCCeff1f3),
            color: theme.colorScheme.onSurface,
          ),
        ),
        TableConfig(
          // 表头浅绿底（设计板 token #EDF5F0）；深色成对取绿调深底保证可读
          headerRowDecoration: BoxDecoration(
            color: theme.brightness == Brightness.dark
                ? const Color(0xFF26332B)
                : const Color(0xFFEDF5F0),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          ),
          // 注意：不要设置 headerStyle——包内 TBodyNode 也读取 headerStyle
          // （bodyStyle 未被使用），设置加粗表头会让全表变粗体；
          // 不设置时包内默认即"表头加粗、正文正常"。
          // 列宽与宽度外壳不在此设置：自定义的 _PerTableNode 节点按表
          // 独立决定（换行档固定 2 倍屏宽 + FlexColumnWidth 均分列宽，
          // 平铺档固有列宽 + 横向滚动），见 _PerTableNode。
          border: TableBorder.all(
            color: theme.colorScheme.outlineVariant,
            width: 1,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        _preConfig(theme, isDark),
        ImgConfig(builder: (url, alt) => _buildImage(url)),
      ],
    );
  }

  /// 正文块渲染：按 GFM 告警块分割，告警渲染为彩色提示框。
  ///
  /// 返回按文档顺序排好的块列表（面包屑 + 各段落/告警块），懒渲染与整篇
  /// 导出共用同一份结构，避免两条路径的排版分叉；标题在这里记下自己在
  /// 列表里的槽位（`_headingSlots`），供目录跳转到尚未构建的章节。
  List<Widget> _buildBodyBlocks(
    String content,
    ThemeData theme,
    MarkdownConfig config,
  ) {
    // 表格序号在本次渲染的解析过程中递增分配；每次构建归零，保证同一
    // 文档的表格在重建间拿到稳定索引（_tableWrapOverrides 的 key）。
    _tableSeq = 0;
    _detailsSeq = 0;
    _headingSlots.clear();
    final generator = MarkdownGenerator(
      inlineSyntaxList: [MathInlineSyntax(), MathBlockSyntax()],
      // markdown 包把 <details> 当原始 HTML 文本（不产出元素），自定义
      // 块级语法必须注入，否则 details 生成器永远不会被调用
      blockSyntaxList: [DetailsBlockSyntax()],
      // 查找词非空时给正文文本节点里的命中加底色（标题/加粗等富文本
      // 内部的文本同样覆盖；链接、代码块等非 TextNode 节点不处理）
      textGenerator: (node, config, visitor) {
        final text = node is m.Text ? node.text : node.textContent;
        return _FindHighlightNode(
          text,
          query: _findQuery,
          style: config.p.textStyle,
          highlightColor: theme.colorScheme.primary.withAlpha(70),
        );
      },
      generators: [
        SpanNodeGeneratorWithTag(
          tag: 'table',
          // 覆盖包默认 TableNode：按表独立决定列宽档位与宽度外壳
          generator: (element, config, visitor) {
            final index = _tableSeq++;
            return _PerTableNode(
              config,
              index: index,
              wraps: () => _tableWraps(index),
              onOverflow: (overflow) => _onTableOverflow(overflow, index),
              onToggle: () => _toggleTableMode(index),
            );
          },
        ),
        SpanNodeGeneratorWithTag(
          tag: 'details',
          // GFM 折叠块：可点击标题 + 递归渲染内部 Markdown。
          // 展开初始值：open 属性优先，否则跟随「折叠块默认展开」设置
          //（页面打开时读取，与其余设置开关一致）
          generator: (element, config, visitor) {
            final isOpen = element.attributes['open'] != null;
            return _DetailsNode(
              element,
              index: _detailsSeq++,
              initiallyExpanded:
                  isOpen || (AppPrefs.instance?.detailsExpanded ?? true),
              forceExpand: _forceExpand,
            );
          },
        ),
        SpanNodeGeneratorWithTag(
          tag: 'math',
          generator: (element, config, visitor) =>
              MathNode(element.textContent),
        ),
        SpanNodeGeneratorWithTag(
          tag: 'mathblock',
          generator: (element, config, visitor) =>
              MathNode(element.textContent, display: true),
        ),
        SpanNodeGeneratorWithTag(
          tag: 'blockquote',
          generator: (element, config, visitor) => _CardBlockquoteNode(
            visitor,
            backgroundColor: theme.colorScheme.surfaceContainerHighest
                .withAlpha(70),
            barColor: theme.colorScheme.primary.withAlpha(160),
          ),
        ),
      ],
    );
    final children = <Widget>[
      Row(
        children: [
          Expanded(child: _buildBreadcrumb(theme)),
          if (_readingMinutes > 0) ...[
            const SizedBox(width: 8),
            Icon(
              Icons.schedule_outlined,
              size: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 2),
            Text(
              '约 $_readingMinutes 分钟',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      const SizedBox(height: 4),
    ];
    var anchorIndex = 0;
    for (final segment in splitGfmAlerts(protectTableMathPipes(content))) {
      switch (segment) {
        case TextSegment(:final text):
          List<Toc>? tocs;
          final widgets = generator.buildWidgets(
            text,
            config: config,
            onTocList: (list) => tocs = list,
          );
          final tocList = tocs ?? const <Toc>[];
          for (final toc in tocList) {
            final idx = toc.widgetIndex;
            // _headingKeys 按 extractToc 的 ATX 标题数生成；markdown_widget
            // 还会识别 setext（===/--- 下划线）等形式，计数可能更多，
            // 越界时跳过锚点挂载，避免 RangeError
            if (idx >= 0 &&
                idx < widgets.length &&
                anchorIndex < _headingKeys.length) {
              // 懒渲染下只有视口附近的块会被构建；这里记下标题在整
              // 列表里的位置，供 scroll_to_index 跳到未构建的章节。
              _headingSlots[anchorIndex] = children.length + idx;
              widgets[idx] = _HeadingMarker(
                key: _headingKeys[anchorIndex],
                child: widgets[idx],
              );
            }
            anchorIndex++;
          }
          children.addAll(widgets);
        case AlertSegment(:final type, :final body):
          children.add(_alertBox(type, body, theme, config, generator));
      }
    }
    _bodyBlockCount = children.length;
    return children;
  }

  /// 正文宿主。默认走懒渲染：只有视口附近的块会被构建/布局，
  /// 长文首帧与内存开销只和屏高有关（1.1 实测：5000 行整篇布局 2.0s、
  /// 其中解析只占 0.3s；1 万行常驻内存多出约 260MB）。
  ///
  /// 导出长图时切回整篇一次性布局——RepaintBoundary 只能截到已构建的内容。
  Widget _renderBody(String content, ThemeData theme, MarkdownConfig config) {
    final body = _buildBodyBlocks(content, theme, config);
    // 文末导航：回到上级目录 / 仓库首页，替代纯留白
    // 文末导航不进长图：放在重绘边界之外，导出图只含正文内容
    final tail = <Widget>[
      const Divider(height: 32),
      _buildEndNav(theme),
      const SizedBox(height: 90),
    ];
    final margin = AppPrefs.instance?.pageMargin ?? 16;
    return NotificationListener<ScrollNotification>(
      // 拖动开始（dragDetails 非空）→ 用户滚动；结束通知覆盖惯性滚动收尾。
      // 程序化 animateTo / scrollToIndex 的 start 通知没有 dragDetails，
      // 因此不会被当成用户阅读进度。
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          _userScrollActive = true;
        } else if (notification is ScrollEndNotification) {
          _userScrollActive = false;
        }
        return false;
      },
      child: GestureDetector(
        // 手势翻页默认关闭（设置页可开）：横滑易与代码块/表格的横向滚动混淆
        onHorizontalDragEnd: (AppPrefs.instance?.swipePaging ?? false)
            ? _openSiblingByDrag
            : null,
        child: Scrollbar(
          key: _viewportKey,
          controller: _scrollController,
          thumbVisibility: true,
          thickness: 4,
          radius: const Radius.circular(4),
          child: _eagerForCapture
              ? SingleChildScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 长图导出边界：垫底页面背景色（避免透明 PNG 在聊天工具里
                      // 显示异常），整篇内容一次布局在边界内
                      RepaintBoundary(
                        key: _bodyCaptureKey,
                        child: ColoredBox(
                          color: theme.scaffoldBackgroundColor,
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: margin),
                            // 大屏行宽限制：平板/横屏/桌面窗口下正文限宽居中
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 860,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: body,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _paddedColumn(tail, margin),
                    ],
                  ),
                )
              : CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: margin),
                      sliver: SliverList.builder(
                        itemCount: body.length + tail.length,
                        itemBuilder: (context, i) {
                          final child = i < body.length
                              ? body[i]
                              : tail[i - body.length];
                          // 每个条目都登记槽位：scroll_to_index 靠连续索引
                          // 估算未构建条目的位置，只给标题挂锚点会算错
                          return AutoScrollTag(
                            key: ValueKey('slot-$i'),
                            index: i,
                            controller: _scrollController,
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 860,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  // 按块包 SelectionArea：长按选中、复制当前
                                  // 段落；不跨块选择，避免与懒加载回收和
                                  // 图片长按/代码块横向滚动的手势冲突。
                                  // 长文档不整体包一层，防止选中态随块回收丢失。
                                  child: SelectionArea(child: child),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// 文末导航的限宽包装（与正文同宽同边距）。
  Widget _paddedColumn(List<Widget> children, double margin) => Padding(
    padding: EdgeInsets.symmetric(horizontal: margin),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    ),
  );

  /// 同目录内切换文章：替换当前路由，保持返回栈不变。
  void _openSibling(NoteFile note) {
    // 书单章节可能因 pull 删文件或索引缓存过期而不存在，
    // 打开前校验，缺失时提示并刷新，避免 FileReader 直接抛异常
    if (!File(note.absolutePath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('章节文件不存在：${note.relativePath}')),
      );
      // 后台重扫刷新缓存，让书单/同目录列表剔除失效章节
      unawaited(() async {
        try {
          final files = await scanNotesInBackground(widget.repoRoot);
          await NoteIndexCache.write(widget.repoRoot, files);
        } on Object {
          // 重扫失败保持现状
        }
      }());
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReaderPane(
          note: note,
          repoRoot: widget.repoRoot,
          book: widget.book,
          embedded: widget.embedded,
          leading: widget.leading,
        ),
      ),
    );
  }

  /// 浮动按钮：回到文首 / 跳到文末。
  void _scrollToTop() {
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  Future<void> _scrollToBottom() async {
    if (!_scrollController.hasClients) return;
    // 懒渲染下 maxScrollExtent 只是估算值：滚到底会继续构建新块、
    // 总量随之变大，所以补齐几次直到位置不再增长
    for (var i = 0; i < 5; i++) {
      final before = _scrollController.position.maxScrollExtent;
      await _scrollController.animateTo(
        before,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!_scrollController.hasClients) return;
      final after = _scrollController.position.maxScrollExtent;
      if ((after - before).abs() < 1) return;
    }
  }

  /// GFM 告警框：左侧色条 + 图标标题 + 正文。
  Widget _alertBox(
    GfmAlertType type,
    String body,
    ThemeData theme,
    MarkdownConfig config,
    MarkdownGenerator generator,
  ) {
    final color = Color(type.color);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_alertIcon(type), size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                type.title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          ...generator.buildWidgets(body, config: config),
        ],
      ),
    );
  }

  IconData _alertIcon(GfmAlertType type) => switch (type) {
    GfmAlertType.note => Icons.info_outline,
    GfmAlertType.tip => Icons.lightbulb_outline,
    GfmAlertType.important => Icons.priority_high_outlined,
    GfmAlertType.warning => Icons.warning_amber_outlined,
    GfmAlertType.caution => Icons.dangerous_outlined,
  };

  /// 代码块配置：flutter_highlight 语法高亮（跟随主题），右上角一键复制。
  PreConfig _preConfig(ThemeData theme, bool isDark) {
    final highlightTheme = isDark ? atomOneDarkTheme : githubTheme;
    final prefs = AppPrefs.instance;
    return PreConfig(
      padding: EdgeInsets.zero,
      decoration: const BoxDecoration(),
      builder: (code, language) {
        if (language.toLowerCase() == 'mermaid') {
          return _MermaidBlockView(
            code: code.trimRight(),
            highlightTheme: highlightTheme,
          );
        }
        return _CodeBlockView(
          code: code.trimRight(),
          language: language,
          theme: highlightTheme,
          lineNumbers: prefs?.codeLineNumbers ?? true,
          foldEnabled: prefs?.codeFoldEnabled ?? true,
          foldThreshold: prefs?.codeFoldThreshold ?? 30,
          forceExpand: _forceExpand,
        );
      },
    );
  }

  /// 链接打不开时的轻提示（挂在当前 Scaffold 上，忽略已挂起的路由）。
  void _showLinkHint(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// 链接点击：外部链接浏览器打开；#锚点页内跳转；
  /// 相对路径链接解析为仓库内文件（笔记进阅读页，其余进代码查看器）。
  /// mailto:/tel: 走系统处理；打不开时给出提示而不是静默不动。
  Future<void> _onLinkTap(String href) async {
    final url = href.trim();
    if (url.isEmpty) return;
    final scheme = url.indexOf('://');
    final isExternal = url.startsWith('http://') || url.startsWith('https://');
    final isSystemScheme = !isExternal &&
        scheme > 0 &&
        const ['mailto', 'tel', 'sms'].contains(
          url.substring(0, scheme).toLowerCase(),
        );
    if (isExternal || isSystemScheme) {
      final uri = Uri.parse(url);
      try {
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          _showLinkHint('当前设备没有能打开此链接的应用');
        }
      } on Object {
        _showLinkHint('打开链接失败');
      }
      return;
    }
    final hash = url.indexOf('#');
    final pathPart = hash < 0 ? url : url.substring(0, hash);
    final anchor = hash < 0 ? null : url.substring(hash + 1);
    if (pathPart.isEmpty) {
      final idx = _headingIndexForAnchor(anchor!);
      if (idx >= 0) _jumpToHeadingTop(idx);
      return;
    }
    // 链接里的 %20 等转义解码成真实文件名；「未编码中文 + %20」混合
    // 是真实仓库常态（docsify），Uri.decodeComponent 会直接抛异常，
    // 这里用宽容解码，畸形 % 也不会崩
    final decoded = decodeUriPathLenient(pathPart);
    final target = _resolveLocalPath(decoded);
    // 前缀比较必须带分隔符：`/repo2` 也 startsWith `/repo`，
    // ../../repo2/x 这类链接会绕过仓库边界。
    final rootPrefix =
        widget.repoRoot.endsWith(Platform.pathSeparator)
            ? widget.repoRoot
            : '${widget.repoRoot}${Platform.pathSeparator}';
    if (target == null ||
        (target != widget.repoRoot && !target.startsWith(rootPrefix))) {
      return;
    }
    if (Directory(target).existsSync()) {
      // 目录链接：优先打开目录内 index.md / README.md，否则进目录浏览页
      for (final entry in const ['index.md', 'README.md']) {
        final f = File('$target${Platform.pathSeparator}$entry');
        if (f.existsSync()) {
          _openLocalFile(f.path);
          return;
        }
      }
      final sub = target
          .substring(widget.repoRoot.length + 1)
          .replaceAll('\\', '/');
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              RepoPage(repoDir: Directory(widget.repoRoot), subPath: sub),
        ),
      );
      return;
    }
    if (File(target).existsSync()) {
      _openLocalFile(target);
    }
  }

  /// 解析链接目标为仓库内绝对路径：
  /// `note/`、`./note` 相对当前笔记目录；`/note` 相对仓库根；
  /// 支持 `../` 回退与尾部 `/`（目录）。
  String? _resolveLocalPath(String link) {
    final base = link.startsWith('/') ? widget.repoRoot : _noteDir;
    final parts = base.split(Platform.pathSeparator).toList();
    for (final seg in link.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (parts.length > 1) parts.removeLast();
        continue;
      }
      parts.add(seg);
    }
    return parts.join(Platform.pathSeparator);
  }

  /// 打开标签页并预选本文的标签（与首页标签页同一聚合口径：仓库 + 本地镜像）。
  Future<void> _openTagFilter() async {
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
          builder: (_) => TagPage(roots: roots, initialTags: _tags),
        ),
      ),
    );
  }

  /// 打开仓库内文件：统一走 [openNoteFile] 分流（笔记 → 阅读页，
  /// 图片 → 图库，其余 → 代码查看器），并顺带清除更新标记、记录最近打开。
  void _openLocalFile(String path) {
    final stat = File(path).statSync();
    final note = NoteFile(
      relativePath: path.substring(widget.repoRoot.length + 1),
      absolutePath: path,
      modified: stat.modified,
      sizeBytes: stat.size,
    );
    unawaited(openNoteFile(context, repoRoot: widget.repoRoot, note: note));
  }

  /// GitHub 风格标题锚点匹配：小写、去特殊字符、空格转连字符（保留 CJK）。
  int _headingIndexForAnchor(String anchor) {
    final a = anchor.toLowerCase();
    for (var i = 0; i < _toc.length; i++) {
      if (slugifyHeading(_toc[i].text) == a) return i;
    }
    return -1;
  }

  /// 跳到第 [index] 个标题并让标题贴住视口顶部（TOC / #锚点共用）。
  ///
  /// 目标标题已构建时直接 ensureVisible（alignment 0 把首行对齐视口上沿）；
  /// 懒渲染下目标通常还没构建，先交给 scroll_to_index 按标题锚点滚过去，
  /// 落地后再对齐一次。
  void _jumpToHeadingTop(int index) {
    if (index < 0 || index >= _headingKeys.length) return;
    final ctx = _headingKeys[index].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        alignment: 0,
      );
      return;
    }
    if (!_scrollController.hasClients) return;
    final slot = _headingSlots[index];
    if (slot == null) return;    unawaited(
      _scrollController
          .scrollToIndex(slot, preferPosition: AutoScrollPosition.begin)
          .then((_) {
            if (!mounted) return;
            final built = _headingKeys[index].currentContext;
            if (built == null || !built.mounted) return;
            Scrollable.ensureVisible(
              built,
              duration: Duration.zero,
              alignment: 0,
            );
          }),
    );
  }

  // ---- 段落级书签 ----

  /// 本文的书签（按创建时间倒序，来自 [_bookmarks]）。
  List<Bookmark> get _noteBookmarks => [
    for (final b in _bookmarks)
      if (b.relativePath == widget.note.relativePath) b,
  ];

  /// 在当前阅读位置加一条书签：标题取所在章节（无标题用文件名），
  /// 位置存全篇滚动比例。
  void _addBookmark() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final max = position.maxScrollExtent;
    if (max <= 0) return;
    final heading = _lastHeadingIndex >= 0 && _lastHeadingIndex < _toc.length
        ? _lastHeadingIndex
        : null;
    final bookmark = Bookmark(
      relativePath: widget.note.relativePath,
      fraction: (_scrollController.offset / max).clamp(0.0, 1.0),
      title: heading != null
          ? _toc[heading].text
          : (_title ?? widget.note.fileName),
      headingIndex: heading,
      createdAt: DateTime.now(),
    );
    RepoMeta.addBookmark(widget.repoRoot, bookmark);
    setState(() => _bookmarks = RepoMeta.readBookmarks(widget.repoRoot));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已加书签：${bookmark.title}'),
          duration: const Duration(seconds: 2),
          persist: false,
          action: SnackBarAction(label: '查看', onPressed: _showBookmarksSheet),
        ),
      );
  }

  /// 本文书签列表：点一条跳过去，右侧删除。
  void _showBookmarksSheet() {
    var list = _noteBookmarks;
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('本文还没有书签：菜单「在此处加书签」可以记下当前位置'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final bookmark in list)
                ListTile(
                  leading: const Icon(Icons.bookmark_outline),
                  title: Text(
                    bookmark.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${(bookmark.fraction * 100).round()}% · '
                    '${_formatBookmarkTime(bookmark.createdAt)}',
                  ),
                  trailing: IconButton(
                    tooltip: '删除书签',
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () {
                      RepoMeta.removeBookmark(widget.repoRoot, bookmark);
                      final fresh = RepoMeta.readBookmarks(widget.repoRoot);
                      setSheetState(() {
                        list = [
                          for (final b in fresh)
                            if (b.relativePath == widget.note.relativePath) b,
                        ];
                      });
                      setState(() => _bookmarks = fresh);
                      if (list.isEmpty && sheetContext.mounted) {
                        Navigator.pop(sheetContext);
                      }
                    },
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _jumpToFraction(bookmark.fraction);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 按全篇比例跳转（书签与 initialFraction 共用）。
  void _jumpToFraction(double fraction) {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    if (max <= 0) return;
    _scrollController.animateTo(
      (fraction.clamp(0.0, 1.0) * max),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  /// 懒渲染下首帧的 maxScrollExtent 可能还没算好：等几帧再跳。
  void _jumpToFractionWhenReady(double fraction, [int attempt = 0]) {
    if (!mounted) return;
    if (!_scrollController.hasClients ||
        _scrollController.position.maxScrollExtent <= 0) {
      if (attempt < 8) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _jumpToFractionWhenReady(fraction, attempt + 1),
        );
      }
      return;
    }
    _jumpToFraction(fraction);
  }

  static String _formatBookmarkTime(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  }

  // ---- 文内查找（文内查找） ----

  void _toggleFind() {
    if (_findOpen) {
      _closeFind();
      return;
    }
    setState(() => _findOpen = true);
  }

  void _closeFind() {
    setState(() {
      _findOpen = false;
      _findQuery = '';
      _findMatches = const [];
      _findIndex = -1;
    });
    _findController.clear();
  }

  void _toggleFindShortcut() {
    if (_showRaw) {
      _codeController.toggleFind();
    } else {
      _toggleFind();
    }
  }

  void _closeFindShortcut() {
    if (_showRaw) {
      if (_codeController.findOpen) _codeController.closeFind();
    } else if (_findOpen) {
      _closeFind();
    }
  }

  /// 键盘翻页也属于用户主动滚动，需让进度按正常节奏落盘。
  void _markKeyboardScroll() {
    _userScrollActive = true;
    _keyboardScrollTimer?.cancel();
    _keyboardScrollTimer = Timer(const Duration(milliseconds: 500), () {
      _userScrollActive = false;
    });
  }

  void _keyboardPage(double direction) {
    if (isTextInputFocused) return;
    if (_showRaw) {
      _codeController.scrollByPage(direction);
      return;
    }
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final target =
        (position.pixels + direction * position.viewportDimension * 0.9).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
    _markKeyboardScroll();
    _scrollController.jumpTo(target);
  }

  void _keyboardTop() {
    if (isTextInputFocused) return;
    if (_showRaw) {
      _codeController.scrollToTop();
      return;
    }
    if (!_scrollController.hasClients) return;
    _markKeyboardScroll();
    _scrollController.jumpTo(_scrollController.position.minScrollExtent);
  }

  void _keyboardBottom() {
    if (isTextInputFocused) return;
    if (_showRaw) {
      _codeController.scrollToBottom();
      return;
    }
    if (!_scrollController.hasClients) return;
    _markKeyboardScroll();
    _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
  }

  void _onFindChanged(String value) {
    final q = value.trim();
    final source = _bodySource ?? '';
    final matches = q.isEmpty
        ? const <TextMatch>[]
        : findTextMatches(source, q);
    setState(() {
      _findQuery = q;
      _findMatches = matches;
      _findIndex = matches.isEmpty ? -1 : 0;
    });
    if (matches.isNotEmpty) _jumpToMatch(0);
  }

  void _findNext() {
    if (_findMatches.isEmpty) return;
    _jumpToMatch((_findIndex + 1) % _findMatches.length);
  }

  void _findPrev() {
    if (_findMatches.isEmpty) return;
    _jumpToMatch((_findIndex - 1 + _findMatches.length) % _findMatches.length);
  }

  /// 跳到第 [index] 处命中：把命中行号在章节行区间内插值成正文列表的
  /// 块槽位，直接 `scrollToIndex` 到目标块（同一章节的多个命中会落到
  /// 不同块，"下一处"不再停在标题上）。无标题文档按全文行号比例映射
  /// 到块索引；槽位估算是平均行高的近似，落点在命中块附近，正文里的
  /// 高亮（textGenerator）负责精确定位。懒渲染下目标块未构建时，
  /// scroll_to_index 会迭代校正估算位置。
  void _jumpToMatch(int index) {
    if (index < 0 || index >= _findMatches.length) return;
    final match = _findMatches[index];
    setState(() => _findIndex = index);
    if (_bodyBlockCount == 0 || !_scrollController.hasClients) return;
    var heading = -1;
    for (var i = 0; i < _toc.length; i++) {
      if (_toc[i].line <= match.line) {
        heading = i;
      } else {
        break;
      }
    }
    int slotStart;
    int slotEnd;
    if (heading >= 0 && heading < _toc.length) {
      // 有标题：以本章节起始标题的槽位为锚，下一标题（或正文末尾）
      // 的槽位为界，按行号比例插值
      final slot = _headingSlots[heading];
      if (slot == null) return _jumpByFraction(match);
      slotStart = slot;
      final next = _headingSlots[heading + 1];
      slotEnd = next ?? _bodyBlockCount;
    } else {
      // 无标题：全文行号比例映射到块索引
      final total = _toc.isEmpty ? 0 : (_toc.last.line + 1);
      final p = total > 0 ? match.line / total : 0.0;
      slotStart = 0;
      slotEnd = _bodyBlockCount;
      final target =
          (slotStart + p * (slotEnd - slotStart)).floor().clamp(0, slotEnd - 1);
      unawaited(
        _scrollController.scrollToIndex(
          target,
          preferPosition: AutoScrollPosition.begin,
        ),
      );
      return;
    }
    // 章节终点：下一标题的起始行；最后一个章节延伸到文末
    final endLine = heading + 1 < _toc.length
        ? _toc[heading + 1].line
        : (_toc.last.line + 1);
    final spanLines = endLine - _toc[heading].line;
    final p = spanLines > 0
        ? ((match.line - _toc[heading].line) / spanLines).clamp(0.0, 1.0)
        : 0.0;
    if (slotEnd <= slotStart) {
      return _jumpToHeadingTop(heading);
    }
    final target = (slotStart + p * (slotEnd - slotStart))
        .floor()
        .clamp(slotStart, slotEnd - 1);
    unawaited(
      _scrollController.scrollToIndex(
        target,
        preferPosition: AutoScrollPosition.begin,
      ),
    );
  }

  /// 兜底：拿不到标题槽位时退回旧的估算滚动（字符比例）。
  void _jumpByFraction(TextMatch match) {
    final total = _bodySource?.length ?? 0;
    if (total == 0 || !_scrollController.hasClients) return;
    final fraction = (match.offset / total).clamp(0.0, 1.0);
    _scrollController.animateTo(
      fraction * _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  /// 查找条：输入框 + 命中计数 + 上一处/下一处 + 当前命中所在行预览。
  Widget _buildFindBar(ThemeData theme) {
    final hasMatches = _findMatches.isNotEmpty;
    final label = _findQuery.isEmpty
        ? ''
        : hasMatches
        ? '${_findIndex + 1}/${_findMatches.length}'
        : '无匹配';
    final current = _findIndex >= 0 && _findIndex < _findMatches.length
        ? _findMatches[_findIndex].lineText
        : '';
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _findController,
                    // 从搜索结果带词进来时不自动弹键盘：用户是来读的，
                    // 需要改词再点一下输入框即可
                    autofocus: _findQuery.isEmpty,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '在本文中查找',
                    ),
                    onChanged: _onFindChanged,
                    onSubmitted: (_) => _findNext(),
                  ),
                ),
                Text(label, style: theme.textTheme.labelSmall),
                IconButton(
                  tooltip: '上一处',
                  icon: const Icon(Icons.keyboard_arrow_up, size: 22),
                  onPressed: hasMatches ? _findPrev : null,
                ),
                IconButton(
                  tooltip: '下一处',
                  icon: const Icon(Icons.keyboard_arrow_down, size: 22),
                  onPressed: hasMatches ? _findNext : null,
                ),
                IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: _closeFind,
                ),
              ],
            ),
            if (current.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 4),
                child: Text(
                  current,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 过滤后的目录条目（原始索引）：大小写不敏感包含匹配，空过滤词 =
  /// 全部条目。只影响显示，跳转仍用原始索引（_headingSlots 按原始顺序）。
  List<int> _filteredTocIndices() {
    final q = _tocFilter.trim().toLowerCase();
    if (q.isEmpty) {
      return [for (var i = 0; i < _toc.length; i++) i];
    }
    return [
      for (var i = 0; i < _toc.length; i++)
        if (_toc[i].text.toLowerCase().contains(q)) i,
    ];
  }

  /// 章节自动编号（issue #13）：按标题层级维护计数器，返回形如
  /// `2.1.3` 的层级编号。计数沿祖先路径进行：更深层级首次出现时从
  /// 1 重新计，更浅层级出现时重置更深层级；中间缺失的层级按 1 处理
  ///（如 h1 直接跳 h3）。
  String _tocNumber(int index) {
    final counts = <int, int>{};
    for (var i = 0; i <= index; i++) {
      final level = _toc[i].level;
      counts[level] = (counts[level] ?? 0) + 1;
      counts.removeWhere((k, _) => k > level);
    }
    final base = _toc.isEmpty ? 1 : _toc.map((e) => e.level).reduce(math.min);
    final target = _toc[index].level;
    return [
      for (var l = base; l <= target; l++) counts[l] ?? 1,
    ].join('.');
  }

  void _showTocSheet() {
    if (_toc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本文没有标题'), duration: Duration(seconds: 1)),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final indices = _filteredTocIndices();
            final numbering = _effectiveTocNumbering;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          // 独立控制器：关闭弹层即销毁，重开时回到未过滤状态
                          controller: _tocFilterController,
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _tocFilter.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () {
                                      setSheetState(() => _tocFilter = '');
                                      _tocFilterController.clear();
                                    },
                                  ),
                            hintText: '筛选章节',
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (v) =>
                              setSheetState(() => _tocFilter = v),
                        ),
                      ),
                      // 单页覆盖：只改本文的编号显示，不动全局设置
                      IconButton(
                        tooltip: numbering ? '关闭本文目录编号' : '开启本文目录编号',
                        icon: Icon(
                          numbering
                              ? Icons.format_list_numbered
                              : Icons.format_list_bulleted,
                          size: 22,
                        ),
                        onPressed: () => _toggleTocNumbering(
                          onChanged: () => setSheetState(() {}),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _currentSection,
                    builder: (context, current, _) {
                      final theme = Theme.of(context);
                      if (indices.isEmpty) {
                        return const Center(child: Text('无匹配章节'));
                      }
                      return ListView.builder(
                        itemCount: indices.length,
                        itemBuilder: (context, position) {
                          final i = indices[position];
                          final entry = _toc[i];
                          final isCurrent = i == current;
                          return ListTile(
                            dense: true,
                            selected: isCurrent,
                            selectedTileColor: theme
                                .colorScheme.primary
                                .withAlpha(isCurrent ? 24 : 0),
                            contentPadding: EdgeInsets.only(
                              left: 16.0 * entry.level,
                            ),
                            title: Text.rich(
                              TextSpan(
                                children: [
                                  if (numbering)
                                    TextSpan(
                                      text: '${_tocNumber(i)}  ',
                                      style: TextStyle(
                                        color: theme
                                            .colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  TextSpan(text: entry.text),
                                ],
                              ),
                              style: TextStyle(
                                fontSize: 15 - (entry.level - 2) * 0.5,
                                fontWeight:
                                    entry.level <= 2 || isCurrent
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                color: isCurrent
                                    ? theme.colorScheme.primary
                                    : null,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _jumpToHeadingTop(i);
                            },
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showFontSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('字号')),
            RadioGroup<int>(
              groupValue: _fontIndex,
              onChanged: (v) {
                setState(() {});
                unawaited(AppPrefs.instance?.setReadingFontIndex(v!));
                Navigator.pop(context);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _fontSizes.length; i++)
                    RadioListTile<int>(
                      value: i,
                      title: Text(_fontSizes[i].toStringAsFixed(0)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Raw 模式：把原始 Markdown 当代码看，与代码查看器共用 [CodeView]
  /// （语法高亮、行号、查找、大纲、换行与按行选区完全一致）。
  Widget _buildRawView() {
    return CodeView(
      content: _rawSource ?? '',
      language: _rawLanguage,
      outline: _rawOutline,
      controller: _codeController,
    );
  }

  /// markdown 文件所在目录，相对图片的解析基准。
  String get _noteDir => File(widget.note.absolutePath).parent.path;

  /// 正文图片：统一加载（本地/网络），点击进入图片阅读器。
  Widget _buildImage(String url) {
    // markdown 包对链接目的地址做百分号编码（CommonMark 规范），中文
    // 文件名到达此处已是编码串；图库列表/Hero 标签/本地解析都用原始
    // 路径，入口统一解码对齐。
    final src = decodeMarkdownUrl(url.trim());
    final index = _imageUrls.indexOf(src);
    // 按屏宽限制解码尺寸：截图/照片按原图解码动辄几十 MB，长文多图时
    // 会明显抖动甚至 OOM；图库仍按原图（可放大看细节）
    final rawWidth =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round();
    final decodeWidth = rawWidth < 320
        ? 320
        : (rawWidth > 2048 ? 2048 : rawWidth);
    return GestureDetector(
      onTap: () => _openGallery(index < 0 ? 0 : index),
      onLongPress: () => showImageActions(context, src: src, baseDir: _noteDir),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          // 浅色垫底：透明 PNG/SVG 图表按白底设计，深色主题下不可读
          child: Hero(
            tag: 'img-$src',
            child: buildRepoImage(
              src,
              baseDir: _noteDir,
              backdrop: true,
              maxWidth: decodeWidth,
            ),
          ),
        ),
      ),
    );
  }

  void _openGallery(int index) {
    if (_imageUrls.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ImageGalleryPage(
          sources: _imageUrls,
          baseDir: _noteDir,
          initialIndex: index,
        ),
      ),
    );
  }
}

/// 文本节点查找高亮：查找词非空时把节点文本按命中切开，命中段加底色。
/// 大小写不敏感，与 findTextMatches 保持一致；无命中/无查找词时退化为
/// 普通 TextNode（样式合并行为与包内 TextNode 相同）。
class _FindHighlightNode extends SpanNode {
  _FindHighlightNode(
    this.text, {
    required this.query,
    required this.highlightColor,
    TextStyle? style,
  }) : baseStyle = style;

  final String text;
  final String query;
  final Color highlightColor;

  /// 自身样式（通常为 config.p.textStyle），build 时与父级样式合并；
  /// 不能叫 style——那是 SpanNode 的字段。
  final TextStyle? baseStyle;

  @override
  InlineSpan build() {
    final style = baseStyle?.merge(parentStyle);
    final q = query.trim().toLowerCase();
    if (q.isEmpty || !text.toLowerCase().contains(q)) {
      return TextSpan(text: text, style: style);
    }
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final i = lower.indexOf(q, start);
      if (i < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start)));
        }
        break;
      }
      if (i > start) {
        spans.add(TextSpan(text: text.substring(start, i)));
      }
      spans.add(
        TextSpan(
          text: text.substring(i, i + q.length),
          style: TextStyle(backgroundColor: highlightColor),
        ),
      );
      start = i + q.length;
    }
    return TextSpan(children: spans, style: style);
  }
}

/// 引用块卡片化：浅背景 + 圆角 + 主题色左条（混合风格）。
class _CardBlockquoteNode extends ElementNode {
  _CardBlockquoteNode(
    this.visitor, {
    required this.backgroundColor,
    required this.barColor,
  });

  final WidgetVisitor visitor;
  final Color backgroundColor;
  final Color barColor;

  @override
  InlineSpan build() {
    return WidgetSpan(
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: barColor, width: 3)),
        ),
        child: ProxyRichText(
          childrenSpan,
          richTextBuilder: visitor.richTextBuilder,
        ),
      ),
    );
  }

  @override
  TextStyle? get style =>
      TextStyle(color: parentStyle?.color).merge(parentStyle);
}

/// H1/H2/H3：取消包内默认底部分隔线，层级纯靠字号字重区分。
class _H1Config extends H1Config {
  const _H1Config({required super.style});

  @override
  HeadingDivider? get divider => null;
}

class _H2Config extends H2Config {
  const _H2Config({required super.style});

  @override
  HeadingDivider? get divider => null;
}

class _H3Config extends H3Config {
  const _H3Config({required super.style});

  @override
  HeadingDivider? get divider => null;
}

/// 标题标记：给 markdown_widget 生成的标题挂 GlobalKey，
/// 供“当前章节”定位使用（不影响 AutoScrollTag 的锚点跳转）。
class _HeadingMarker extends StatefulWidget {
  const _HeadingMarker({super.key, required this.child});

  final Widget child;

  @override
  State<_HeadingMarker> createState() => _HeadingMarkerState();
}

class _HeadingMarkerState extends State<_HeadingMarker> {
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

/// 文末导航：同目录内切换上一篇/下一篇。
/// 阅读页副浮动钮：36×36 白底描边小圆钮（规范 3：TOC 主钮下方的
/// 回到顶部/跳到文末）。深浅色成对：底白/深卡，描边 #E5E2D8/#3A382F。
class _ReaderFabSmall extends StatelessWidget {
  const _ReaderFabSmall({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final border = dark ? const Color(0xFF3A382F) : const Color(0xFFE5E2D8);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: dark ? const Color(0xFF2A2924) : Colors.white,
        shape: CircleBorder(side: BorderSide(color: border, width: 1.2)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 20)),
        ),
      ),
    );
  }
}

class _PrevNextNav extends StatelessWidget {
  const _PrevNextNav({
    required this.siblings,
    this.labels,
    required this.index,
    required this.onOpen,
  });

  final List<NoteFile> siblings;
  final List<String>? labels;
  final int index;
  final ValueChanged<NoteFile> onOpen;

  String _label(int i) {
    final custom = labels;
    if (custom != null && i >= 0 && i < custom.length) return custom[i];
    return siblings[i].fileName;
  }

  @override
  Widget build(BuildContext context) {
    final prev = index > 0 ? siblings[index - 1] : null;
    final next = index < siblings.length - 1 ? siblings[index + 1] : null;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: prev == null ? null : () => onOpen(prev),
            icon: const Icon(Icons.chevron_left),
            label: Text(
              prev == null ? '已是第一篇' : _label(index - 1),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: next == null ? null : () => onOpen(next),
            icon: const Icon(Icons.chevron_right),
            label: Text(
              next == null ? '已是最后一篇' : _label(index + 1),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}

/// 代码块视图：约束自适应。
/// markdown_widget 把 builder 结果包进 WidgetSpan；正常块级语境下宽度
/// 有界，但代码块若再被包进横向滚动容器（或表格等嵌套语境）就会以
/// 无界宽度布局——Row+Expanded、Column(stretch)、width:double.infinity
/// 在该路径下全部崩溃（C6 案例文件黑屏的根因）。
/// 因此：横滚区里只放收缩安全的 HighlightView；行号列、语言标签、
/// 复制按钮、折叠开关都在有界外层叠加；LayoutBuilder 兜底真无界语境
/// （退化为纯高亮文本）。
class _CodeBlockView extends StatefulWidget {
  const _CodeBlockView({
    required this.code,
    required this.language,
    required this.theme,
    required this.lineNumbers,
    required this.foldEnabled,
    required this.foldThreshold,
    required this.forceExpand,
  });

  final String code;
  final String language;
  final Map<String, TextStyle> theme;
  final bool lineNumbers;
  final bool foldEnabled;
  final int foldThreshold;

  /// 导出长图期间的强制展开信号（宿主页持有）
  final ValueListenable<bool> forceExpand;

  @override
  State<_CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends State<_CodeBlockView> {
  bool _expanded = false;

  TextStyle get _codeStyle =>
      currentCodeFontStyle().copyWith(fontSize: 13, height: 1.5);

  // highlight 包无 TSX/JSX 语法（未知语言静默回退纯文本），
  // 解析时映射到最近似语法；标签仍显示原语言名
  static const _langAlias = {'tsx': 'typescript', 'jsx': 'javascript'};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parseLang = _langAlias[widget.language] ?? widget.language;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 真无界语境（表格内嵌等）：退化为纯高亮文本，收缩布局不崩
        if (!constraints.maxWidth.isFinite) {
          return HighlightView(
            widget.code,
            language: parseLang,
            theme: widget.theme,
            padding: const EdgeInsets.only(
              top: 28,
              left: 12,
              right: 12,
              bottom: 4,
            ),
            textStyle: _codeStyle,
          );
        }
        final lines = widget.code.split('\n');
        final total = lines.length;
        final foldable = widget.foldEnabled && total > widget.foldThreshold;
        final label = widget.language.isNotEmpty ? widget.language : 'text';
        // 代码区背景 = 高亮主题 root 背景（github #f8f8f8 / atomOneDark #282c34）。
        // 行号列必须用同一颜色：页面 surface 色与之不同，会在左侧形成竖条，
        // 和右上语言标签行拼成"7"形色差
        final codeBg =
            widget.theme['root']?.backgroundColor ?? theme.colorScheme.surface;
        // 强制展开信号（导出长图）与用户点按共用一次重建；折叠判定放
        // 监听内部，信号翻转即重建出展开后的完整内容
        return ValueListenableBuilder<bool>(
          valueListenable: widget.forceExpand,
          builder: (context, forceExpand, _) {
            final expanded = _expanded || forceExpand;
            final folded = foldable && !expanded;
            final visibleCode = folded
                ? lines.take(widget.foldThreshold).join('\n')
                : widget.code;
            final gutterLines = folded ? widget.foldThreshold : total;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  children: [
                    // 横滚区只放 HighlightView：无界宽度下收缩安全
                    HScrollbar(
                      bottomPadding: 6,
                      child: HighlightView(
                        visibleCode,
                        language: parseLang,
                        theme: widget.theme,
                        padding: EdgeInsets.only(
                          top: 28,
                          left: widget.lineNumbers ? 52 : 12,
                          right: 12,
                          bottom: 4,
                        ),
                        textStyle: _codeStyle,
                      ),
                    ),
                    // 语言标签：固定不随代码横滚
                    Positioned(
                      top: 4,
                      left: 12,
                      child: Text(
                        label,
                        style: currentCodeFontStyle().copyWith(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    // 行号列：固定不随代码横滚，与代码行同字号同行高对齐
                    if (widget.lineNumbers)
                      Positioned(
                        top: 28,
                        left: 0,
                        width: 44,
                        bottom: 4,
                        child: Container(
                          alignment: Alignment.topRight,
                          padding: const EdgeInsets.only(right: 8),
                          // 不透明底色且与代码区同色：横滚时代码会滚到行号列
                          // 下方，透明或异色 gutter 会让代码透出、并形成"7"形色差
                          color: codeBg,
                          // 滚动容器裁剪：吸收缩放语境下与代码行的取整差，
                          // 否则 Column 比外层高 1px 就报 overflow
                          child: SingleChildScrollView(
                            physics: const NeverScrollableScrollPhysics(),
                            child: _LineNumberColumn(
                              lineCount: gutterLines,
                              color: theme.colorScheme.onSurfaceVariant
                                  .withAlpha(110),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: CopyButton(code: widget.code),
                    ),
                  ],
                ),
                if (foldable)
                  InkWell(
                    onTap: () => setState(() => _expanded = !_expanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            expanded
                                ? Icons.keyboard_arrow_up
                                : Icons.keyboard_arrow_down,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            expanded ? '收起' : '展开全部 $total 行',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// 行号列：与代码同字号同行高，保证每行行号与代码行对齐。
class _LineNumberColumn extends StatelessWidget {
  const _LineNumberColumn({required this.lineCount, required this.color});

  final int lineCount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = currentCodeFontStyle().copyWith(
      fontSize: 13,
      height: 1.5,
      color: color,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 1; i <= lineCount; i++)
          Text('$i', style: style, overflow: TextOverflow.clip),
      ],
    );
  }
}

/// ```mermaid 围栏块：mermaid_flutter 原生渲染（纯 Dart 自绘，无 WebView）。
/// 外观对齐代码块：左上语言标签 + 右上复制源码按钮；超宽图 FittedBox
/// 缩放到屏宽；点按进全屏 MermaidView（pan/zoom/复位），长按导出图片。
/// 解析失败由 errorBuilder 回退为高亮源码（最坏情况 = 原代码块展示）。
class _MermaidBlockView extends StatefulWidget {
  const _MermaidBlockView({required this.code, required this.highlightTheme});

  final String code;
  final Map<String, TextStyle> highlightTheme;

  @override
  State<_MermaidBlockView> createState() => _MermaidBlockViewState();
}

class _MermaidBlockViewState extends State<_MermaidBlockView> {
  final _captureKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mermaidTheme = MaterialMermaidTheme.fromTheme(theme);
    final codeStyle = currentCodeFontStyle().copyWith(
      fontSize: 13,
      height: 1.5,
    );
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: 24,
            left: 12,
            right: 12,
            bottom: 8,
          ),
          // 正文是 SingleChildScrollView（非懒加载），滚动帧会重记录整页
          // 绘制命令；图表是几百条 Path/Text 的手绘场景，不加边界缓存时
          // 每个滚动帧都重跑 paint，明显卡顿。RepaintBoundary 让引擎把
          // 绘制结果缓存为图层，滚动只做合成偏移。
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topLeft,
            // 边界放在缩放内层：导出时按图表原始尺寸抓图，而不是缩小后
            // 的屏幕宽度，长图存下来仍然清晰。
            child: RepaintBoundary(
              key: _captureKey,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openMermaidFullscreen(context, widget.code),
                onLongPress: () => _showMermaidExport(context, _captureKey),
                child: ColoredBox(
                  // 图表本身透明；导出到相册/聊天软件时需要纸面底色
                  color: theme.colorScheme.surface,
                  child: MermaidDiagram(
                    source: widget.code,
                    theme: mermaidTheme,
                    errorBuilder: (context, error) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '图表解析失败：$error',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                          const SizedBox(height: 4),
                          HighlightView(
                            widget.code,
                            language: 'mermaid',
                            theme: widget.highlightTheme,
                            textStyle: codeStyle,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 4,
          left: 12,
          child: Text(
            'mermaid',
            style: currentCodeFontStyle().copyWith(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Positioned(top: 0, right: 0, child: CopyButton(code: widget.code)),
      ],
    );
  }
}

/// mermaid 图表的保存/分享菜单。抓图在用户选好动作后才做，避免每次
/// 长按都渲染一遍 PNG。
Future<void> _showMermaidExport(
  BuildContext context,
  GlobalKey captureKey,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('保存到相册'),
            onTap: () => Navigator.pop(sheet, 'save'),
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text('分享图片'),
            onTap: () => Navigator.pop(sheet, 'share'),
          ),
        ],
      ),
    ),
  );
  if (action == null) return;

  final bytes = await captureRepaintBoundaryPng(captureKey);
  if (bytes == null) {
    messenger?.showSnackBar(const SnackBar(content: Text('图表导出失败，请稍后重试')));
    return;
  }
  final name = 'mermaid-${DateTime.now().millisecondsSinceEpoch}';
  if (action == 'save') {
    final outcome = await saveImageBytesToGallery(bytes, name: name);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(switch (outcome) {
          GallerySaveOutcome.saved => '已保存到相册「PullRead」',
          GallerySaveOutcome.denied => '未获得相册权限，保存失败',
          GallerySaveOutcome.unsupported => '该图片格式无法存入相册，请使用分享',
          GallerySaveOutcome.failed => '保存失败，请稍后重试',
        }),
        action: outcome == GallerySaveOutcome.denied
            ? SnackBarAction(
                label: '去设置',
                onPressed: () => AppSettings.openAppSettings(),
              )
            : null,
      ),
    );
    return;
  }
  try {
    await shareImageBytes(bytes, name: name, extension: '.png');
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('分享失败：$e')));
  }
}

/// mermaid 全屏查看：MermaidView 自带 pan/zoom/复位/全屏对话框。
void _openMermaidFullscreen(BuildContext context, String code) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => _MermaidFullscreenPage(code: code)),
  );
}

class _MermaidFullscreenPage extends StatefulWidget {
  const _MermaidFullscreenPage({required this.code});

  final String code;

  @override
  State<_MermaidFullscreenPage> createState() => _MermaidFullscreenPageState();
}

class _MermaidFullscreenPageState extends State<_MermaidFullscreenPage> {
  final _captureKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('图表'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: '保存或分享',
            onPressed: () => _showMermaidExport(context, _captureKey),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: RepaintBoundary(
            key: _captureKey,
            child: ColoredBox(
              color: theme.colorScheme.surface,
              child: MermaidView(
                source: widget.code,
                theme: MaterialMermaidTheme.fromTheme(theme),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 按表独立的表格节点：复制包内 TableNode.build 的组装逻辑，但列宽档位
/// 与宽度外壳由宿主按表决定——换行档固定 2 倍屏宽 + FlexColumnWidth 均
/// 分列宽（单元格强制换行），平铺档固有列宽 + 横向滚动（v0.1.0 行为）。
/// 依赖 markdown_widget 内部类（THeadNode/TBodyNode），升级包时需同步。
class _PerTableNode extends ElementNode {
  _PerTableNode(
    this._mdConfig, {
    required this.index,
    required this.wraps,
    required this.onOverflow,
    required this.onToggle,
  });

  final MarkdownConfig _mdConfig;
  final int index;
  final bool Function() wraps;
  final ValueChanged<double> onOverflow;
  final VoidCallback onToggle;

  @override
  InlineSpan build() {
    // 与包内 TableNode.build 一致：表头行 + 表体行组装
    final rows = <TableRow>[];
    var cellCount = 0;
    for (final child in children) {
      if (child is THeadNode) {
        cellCount = child.cellCount;
        rows.addAll(child.rows);
      } else if (child is TBodyNode) {
        rows.addAll(child.buildRows(cellCount));
      }
    }
    final table = Table(
      columnWidths: _mdConfig.table.columnWidths,
      defaultColumnWidth: wraps()
          ? const FlexColumnWidth(1)
          : const IntrinsicColumnWidth(),
      textBaseline: _mdConfig.table.textBaseline,
      border:
          _mdConfig.table.border ??
          TableBorder.all(
            color:
                parentStyle?.color ??
                _mdConfig.p.textStyle.color ??
                Colors.grey,
          ),
      defaultVerticalAlignment:
          _mdConfig.table.defaultVerticalAlignment ??
          TableCellVerticalAlignment.middle,
      children: rows,
    );
    return WidgetSpan(
      child: _MarkdownTableHost(
        wraps: wraps(),
        onOverflow: onOverflow,
        onToggle: onToggle,
        child: table,
      ),
    );
  }

  @override
  TextStyle? get style => parentStyle;
}

/// 单个表格的宽度外壳与右上角档位切换按钮（无状态，状态在宿主页的
/// _tableWrapOverrides；点击回调触发宿主 setState 重建）。
class _MarkdownTableHost extends StatelessWidget {
  const _MarkdownTableHost({
    required this.wraps,
    required this.onOverflow,
    required this.onToggle,
    required this.child,
  });

  final bool wraps;
  final ValueChanged<double> onOverflow;
  final VoidCallback onToggle;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = dark ? const Color(0xFF3A382F) : const Color(0xFFE5E2D8);
    final core = wraps
        ? LayoutBuilder(
            builder: (context, constraints) => HScrollbar(
              bottomPadding: 6,
              child: SizedBox(width: constraints.maxWidth * 2, child: child),
            ),
          )
        : HScrollbar(bottomPadding: 6, onOverflow: onOverflow, child: child);
    return Stack(
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF232220) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cardBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: core,
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: wraps ? '该表切换为平铺（不换行）' : '该表切换为换行（限两倍屏宽）',
            icon: const Icon(Icons.swap_horiz),
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onToggle,
          ),
        ),
      ],
    );
  }
}

/// GFM 折叠块（&lt;details&gt;/&lt;summary&gt;）节点：标题可点击展开/收起，
/// 内容按块级子节点递归渲染（内部代码块/表格/列表仍按正常样式显示）。
/// 展开状态在 _DetailsBlockHost 的 State 中（稳定 ValueKey 保持元素身份，
/// 文档重建不重置）；初始值由 open 属性或「折叠块默认展开」设置决定。
class _DetailsNode extends ElementNode {
  _DetailsNode(
    this._element, {
    required this.index,
    required this.initiallyExpanded,
    required this.forceExpand,
  });

  final m.Element _element;
  final int index;
  final bool initiallyExpanded;

  /// 导出长图期间的强制展开信号（宿主页持有）
  final ValueListenable<bool> forceExpand;

  /// summary 按 HTML 规范必须是第一个子元素。
  bool get _hasSummary =>
      _element.children?.any((c) => c is m.Element && c.tag == 'summary') ??
      false;

  String get _summaryText {
    for (final c in _element.children ?? const <m.Node>[]) {
      if (c is m.Element && c.tag == 'summary') {
        return c.textContent;
      }
    }
    return '';
  }

  @override
  InlineSpan build() {
    // 子节点顺序与元素子元素一致：有 summary 时跳过首节点（已渲染进标题）
    final content = _hasSummary ? children.skip(1).toList() : List.of(children);
    return WidgetSpan(
      child: _DetailsBlockHost(
        key: ValueKey('details-$index'),
        summary: _summaryText,
        initiallyExpanded: initiallyExpanded,
        forceExpand: forceExpand,
        contentNodes: content,
      ),
    );
  }

  @override
  TextStyle? get style => parentStyle;
}

/// 折叠块外壳（有状态组件：展开状态在自身 State，稳定 ValueKey 保证
/// 元素身份，点击只重建本组件）。
class _DetailsBlockHost extends StatefulWidget {
  const _DetailsBlockHost({
    super.key,
    required this.summary,
    required this.initiallyExpanded,
    required this.forceExpand,
    required this.contentNodes,
  });

  final String summary;
  final bool initiallyExpanded;

  /// 导出长图期间的强制展开信号（宿主页持有）
  final ValueListenable<bool> forceExpand;
  final List<SpanNode> contentNodes;

  @override
  State<_DetailsBlockHost> createState() => _DetailsBlockHostState();
}

class _DetailsBlockHostState extends State<_DetailsBlockHost> {
  late bool _expanded = widget.initiallyExpanded;

  // 导出长图强制展开：信号翻转即整体重建（还原由宿主复位信号触发）；
  // 展示状态 = 用户展开或强制展开期间
  bool get _shown => _expanded || widget.forceExpand.value;

  @override
  void initState() {
    super.initState();
    widget.forceExpand.addListener(_refreshOnForceExpand);
  }

  void _refreshOnForceExpand() => setState(() {});

  @override
  void dispose() {
    widget.forceExpand.removeListener(_refreshOnForceExpand);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(70),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    _shown ? Icons.expand_more : Icons.chevron_right,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.summary.isEmpty ? '（折叠内容）' : widget.summary,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_shown)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.contentNodes.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    RichText(
                      text: widget.contentNodes[i].build(),
                      textScaler: MediaQuery.textScalerOf(context),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
