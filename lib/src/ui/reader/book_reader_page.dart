import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../books/book.dart';
import '../../books/book_index.dart';
import '../../books/book_outline.dart';
import '../../books/book_shelf.dart';
import '../../books/book_site.dart';
import '../../books/user_books.dart';
import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import '../../notes/note_index.dart';
import '../../notes/note_scanner.dart';
import '../books/book_editor_page.dart';
import '../home_feed.dart';
import '../../theme/app_prefs.dart';
import 'book_pages_page.dart';

/// 电子书书库入口：书级目录、书根切换与继续阅读。
///
/// 点开章节后整本书作为 Pages 多页站点在 WebView 中打开（见
/// [BookPagesPage]），章节切换、书目录与全书搜索都在站内完成；本页
/// 只负责选书、选章与书级进度。
class BookReaderPage extends StatefulWidget {
  const BookReaderPage({
    required this.repoRoot,
    this.rootPath = '',
    this.files,
    super.key,
  });

  final String repoRoot;

  /// 当前书根（相对仓库根，'' = 仓库根）。
  final String rootPath;

  /// 仓库页已经扫描好的文件列表；为空时本页自行读缓存/后台扫描。
  final List<NoteFile>? files;

  @override
  State<BookReaderPage> createState() => _BookReaderPageState();
}

class _BookReaderPageState extends State<BookReaderPage> {
  late String _rootPath = BookOutlineReader.normalizeRoot(widget.rootPath);
  List<NoteFile>? _files;
  BookOutline? _outline;
  List<BookRoot> _roots = const [];
  bool _loading = true;

  /// 目录编号开关：每本书独立记忆，未设置时跟随全局 `AppPrefs.tocNumbering`。
  bool _numbering = false;

  /// 当前大纲里实际不存在的文件；只在加载/重扫/切根时算一次，
  /// 避免每行 build 都做同步 IO。打开章节时仍会再校验一次。
  Set<String> _missingPaths = const {};
  bool _rescanning = false;
  bool _loadStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadStarted) {
      _loadStarted = true;
      _load();
    }
  }

  Future<void> _load() async {
    final strings = context.strings;
    // 书单切换器先用 .meta 缓存即时显示（若文件扫描较慢，用户已能看到候选）
    if (_roots.isEmpty) {
      final cached = BookOutlineReader.readCachedRoots(widget.repoRoot);
      if (cached.isNotEmpty && mounted) {
        setState(() => _roots = cached);
      }
    }
    setState(() => _loading = true);
    var files = widget.files;
    if (files == null) {
      files = NoteIndexCache.read(widget.repoRoot);
      if (files == null) {
        try {
          files = await scanNotesInBackground(widget.repoRoot);
          await NoteIndexCache.write(widget.repoRoot, files);
        } on Object {
          files = const [];
        }
      } else {
        // 缓存命中也后台重扫校正（stale-while-revalidate）：pull 之后
        // 新增的章节靠缓存永远看不到，重扫完成后刷新书目录
        unawaited(_rescanInBackground());
      }
    }
    BookIndex.refreshFromFiles(widget.repoRoot, files);
    if (!mounted) return;
    final state = _resolve(files, _rootPath, strings);
    BookOutlineReader.cacheRoots(widget.repoRoot, state.roots);
    if (!mounted) return;
    setState(() {
      _files = files;
      _outline = state.outline;
      _roots = state.roots;
      _numbering = _numberingFor(_rootPath);
      _missingPaths = _missingFor(state.outline);
      _loading = false;
    });
  }

  bool _numberingFor(String rootPath) =>
      RepoMeta.readBookNumbering(widget.repoRoot, rootPath) ??
      AppPrefs.instance?.tocNumbering ??
      true;

  /// 后台重扫并刷新书目录；失败保持现状，不影响已渲染内容。
  Future<void> _rescanInBackground() async {
    if (_rescanning) return;
    _rescanning = true;
    try {
      final files = await scanNotesInBackground(widget.repoRoot);
      await NoteIndexCache.write(widget.repoRoot, files);
      BookIndex.refreshFromFiles(widget.repoRoot, files);
      if (!mounted) return;
      final state = _resolve(files, _rootPath, context.strings);
      BookOutlineReader.cacheRoots(widget.repoRoot, state.roots);
      if (!mounted) return;
      setState(() {
        _files = files;
        _outline = state.outline;
        _roots = state.roots;
        _missingPaths = _missingFor(state.outline);
      });
    } on Object {
      // 重扫失败保持现状
    } finally {
      _rescanning = false;
    }
  }

  /// 把当前大纲物化为可编辑的用户书单：user 来源直接取对应书单，
  /// 其他来源（manifest / SUMMARY / sidebar / 推断）一次性复制成新书单。
  UserBook _materializeUserBook(BookOutline outline) {
    if (outline.source == BookOutlineSource.user) {
      for (final book in UserBookStore.read(widget.repoRoot)) {
        if (book.rootPath == outline.rootPath) return book;
      }
    }
    return UserBook(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: outline.title,
      rootPath: outline.rootPath,
      description: outline.description,
      chapters: [
        for (final chapter in outline.chapters)
          UserChapter(
            path: chapter.path,
            title: chapter.title,
            depth: chapter.depth,
            content: chapter.content,
          ),
      ],
    );
  }

  /// 应用一次目录编辑并保存：物化用户书单 → [edit] 变换 → 写回 → 刷新。
  /// sidebar 文件随保存自动重新生成。
  Future<void> _applyOutlineEdit(void Function(List<UserChapter>) edit) async {
    final outline = _outline;
    if (outline == null) return;
    final book = _materializeUserBook(outline);
    edit(book.chapters);
    if (book.chapters.isEmpty) return;
    final books = [...UserBookStore.read(widget.repoRoot)];
    books.removeWhere((b) => b.id == book.id);
    books.add(book);
    if (!UserBookStore.save(widget.repoRoot, books)) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.s('books.saveFailed'))));
      }
      return;
    }
    await _load();
  }

  /// Adds the current detected outline to the bookshelf in one tap.
  Future<void> _addOutlineToShelf(BookOutline outline) async {
    final added = BookShelf.addOutline(widget.repoRoot, outline);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (added == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(context.s('books.saveFailed'))),
      );
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          context.s('books.addedToShelf', args: {'title': added.title}),
        ),
      ),
    );
    await _load();
  }

  /// Materializes the current outline as a user book and strips chapters whose
  /// files no longer exist in the repository.
  Future<void> _removeMissing() async {
    final outline = _outline;
    if (outline == null || _missingPaths.isEmpty) return;
    final book = _materializeUserBook(outline);
    book.chapters.removeWhere(
      (chapter) => _missingPaths.contains(chapter.path),
    );
    if (book.chapters.isEmpty) return;
    final books = [...UserBookStore.read(widget.repoRoot)];
    books.removeWhere((b) => b.id == book.id);
    books.add(book);
    if (!UserBookStore.save(widget.repoRoot, books)) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.s('books.saveFailed'))));
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.s('books.missingRemoved'))),
      );
    }
    await _load();
  }

  bool _isOnShelf(BookOutline outline) {
    final root = BookOutlineReader.normalizeRoot(outline.rootPath);
    return UserBookStore.read(widget.repoRoot)
        .any((book) => BookOutlineReader.normalizeRoot(book.rootPath) == root);
  }

  /// 打开目录编辑器：预填当前大纲，返回后刷新。
  Future<void> _openOutlineEditor() async {
    final outline = _outline;
    if (outline == null) return;
    final book = _materializeUserBook(outline);
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BookEditorPage(
          sources: [Directory(widget.repoRoot)],
          initialSource: Directory(widget.repoRoot),
          book: book,
        ),
      ),
    );
    await _load();
  }

  /// 滑动手势的背景：动作图标 + 文案贴在滑动方向一侧。
  Widget _swipeBackground(
    HomeTokens tokens,
    IconData icon,
    String label,
    Color color,
    Alignment alignment,
  ) {
    final isLeft = alignment == Alignment.centerLeft;
    return Container(
      color: color.withAlpha(28),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: alignment,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLeft) Icon(icon, size: 20, color: color),
          if (isLeft) const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          if (!isLeft) const SizedBox(width: 6),
          if (!isLeft) Icon(icon, size: 20, color: color),
        ],
      ),
    );
  }

  /// 长按拖动排序：把 [oldIndex] 章节移到 [newIndex]。
  /// onReorderItem 的 newIndex 已为移除项自动校正，无需手动减一。
  void _reorderChapter(int oldIndex, int newIndex) {
    _applyOutlineEdit((chapters) {
      final chapter = chapters.removeAt(oldIndex);
      chapters.insert(newIndex, chapter);
    });
  }

  /// 删除章节前二次确认，防误删。
  Future<void> _confirmRemoveAt(int index) async {
    final outline = _outline;
    if (outline == null) return;
    final chapter = outline.chapters[index];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.s('books.deleteChapterTitle')),
        content: Text(
          context.s('books.deleteChapterBody', args: {'title': chapter.title}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.s('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.s('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      _applyOutlineEdit((chapters) => chapters.removeAt(index));
    }
  }

  /// 目录行的行内编辑：上移/下移/升级/降级/删除。
  void _editChapterAt(int index, String action) {
    _applyOutlineEdit((chapters) {
      switch (action) {
        case 'up':
          if (index > 0) {
            final chapter = chapters.removeAt(index);
            chapters.insert(index - 1, chapter);
          }
        case 'down':
          if (index < chapters.length - 1) {
            final chapter = chapters.removeAt(index);
            chapters.insert(index + 1, chapter);
          }
        case 'promote':
          final chapter = chapters[index];
          chapters[index] = chapter.copyWith(
            depth: (chapter.depth - 1).clamp(0, 8),
          );
        case 'demote':
          final chapter = chapters[index];
          chapters[index] = chapter.copyWith(depth: chapter.depth + 1);
        case 'remove':
          unawaited(_confirmRemoveAt(index));
      }
    });
  }

  ({BookOutline? outline, List<BookRoot> roots}) _resolve(
    List<NoteFile> files,
    String rootPath,
    AppStrings strings,
  ) {
    final outline = BookOutlineReader.read(
      widget.repoRoot,
      rootPath,
      files,
      strings: strings,
    );
    var roots = BookOutlineReader.discover(widget.repoRoot, files);
    if (outline != null &&
        !roots.any((root) => root.path == outline.rootPath)) {
      roots = [
        BookRoot(
          path: outline.rootPath,
          title: outline.title,
          source: outline.source,
          chapterCount: outline.chapters.length,
          format: outline.format,
          author: outline.author,
          description: outline.description,
          coverPath: outline.coverPath,
        ),
        ...roots,
      ];
    }
    return (outline: outline, roots: roots);
  }

  void _switchRoot(String path) {
    final files = _files;
    if (files == null) return;
    final state = _resolve(files, path, context.strings);
    setState(() {
      _rootPath = path;
      _outline = state.outline;
      _roots = state.roots;
      // 编号是每本书的设置；切根后必须换成新根的偏好，否则切换
      // 按钮会显示旧书状态并把旧值写进新书。
      _numbering = _numberingFor(path);
      _missingPaths = _missingFor(state.outline);
    });
  }

  Set<String> _missingFor(BookOutline? outline) {
    if (outline == null) return const {};
    final sep = Platform.pathSeparator;
    return {
      for (final chapter in outline.chapters)
        if (!chapter.isGenerated &&
            !File('${widget.repoRoot}$sep${chapter.path.replaceAll('/', sep)}')
                .existsSync())
          chapter.path,
    };
  }

  Future<void> _openChapter(BookOutline outline, int index) async {
    if (index < 0 || index >= outline.chapters.length) return;
    final chapter = outline.chapters[index];
    final sep = Platform.pathSeparator;
    final chapterFile = File(
      '${widget.repoRoot}$sep${chapter.path.replaceAll('/', sep)}',
    );
    if (!chapter.isGenerated && !chapterFile.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.s('books.chapterNotFound', args: {'path': chapter.path}),
          ),
        ),
      );
      // 缓存可能过期（pull 删文件等），后台重扫刷新书单来源
      unawaited(_rescanInBackground());
      return;
    }
    RepoMeta.saveBookProgress(
      widget.repoRoot,
      outline.rootPath,
      chapter.path,
      fraction: outline.chapters.isEmpty ? 0 : index / outline.chapters.length,
    );
    final site = BookSite.fromOutline(
      outline: outline,
      homePath: _homePathFor(outline),
      numbering: _numbering,
      initialPath: chapter.path,
      strings: context.strings,
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BookPagesPage(repoRoot: widget.repoRoot, site: site),
      ),
    );
    if (mounted) {
      setState(() => _missingPaths = _missingFor(_outline));
    }
  }

  String? _homePathFor(BookOutline outline) {
    final files = _files ?? const <NoteFile>[];
    return BookSite.findHomePath(
      outline.rootPath,
      files.map((file) => file.relativePath),
    );
  }

  /// 「从第一章」跳过书根首页（README），从第一个正文章节开始。
  int _firstChapterIndex(BookOutline outline) {
    final homePath = _homePathFor(outline);
    for (var i = 0; i < outline.chapters.length; i++) {
      if (outline.chapters[i].path != homePath) return i;
    }
    return 0;
  }

  int _continueIndex(BookOutline outline) {
    final saved = RepoMeta.readBookProgress(widget.repoRoot, outline.rootPath);
    final index = saved == null ? -1 : outline.indexOfPath(saved);
    if (index < 0) return 0;
    if (!_missingPaths.contains(saved)) return index;
    // 上次读的文件被 pull 删掉时，从它之后的第一个可用章节继续，
    // 而不是把「继续阅读」指向一个必然打开失败的条目。
    for (var i = index + 1; i < outline.chapters.length; i++) {
      if (!_missingPaths.contains(outline.chapters[i].path)) return i;
    }
    return 0;
  }

  /// 切换目录编号：每本书独立记忆（rootPath 维度），不影响其他书。
  void _toggleNumbering() {
    setState(() {
      _numbering = !_numbering;
      RepoMeta.saveBookNumbering(widget.repoRoot, _rootPath, _numbering);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final outline = _outline;
    return Scaffold(
      backgroundColor: tokens.paper,
      appBar: AppBar(
        backgroundColor: tokens.paper,
        foregroundColor: tokens.title,
        scrolledUnderElevation: 3,
        title: Text(
          outline?.title ?? context.s('books.readerTitle'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: tokens.title,
          ),
        ),
        actions: [
          if (outline != null && outline.chapters.isNotEmpty)
            IconButton(
              tooltip: _numbering
                  ? context.s('books.disableNumbering')
                  : context.s('books.enableNumbering'),
              icon: Icon(
                _numbering
                    ? Icons.format_list_numbered
                    : Icons.format_list_bulleted,
                color: tokens.icon,
              ),
              onPressed: _toggleNumbering,
            ),
          if (_roots.length > 1)
            PopupMenuButton<String>(
              tooltip: context.s('books.switchRoot'),
              icon: Icon(Icons.library_books_outlined, color: tokens.icon),
              onSelected: _switchRoot,
              itemBuilder: (_) => [
                for (final root in _roots)
                  PopupMenuItem(
                    value: root.path,
                    child: Row(
                      children: [
                        Icon(
                          root.path == _rootPath
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 18,
                          color: root.path == _rootPath
                              ? tokens.green
                              : tokens.chevron,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            root.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          _chaptersLabel(context, root.chapterCount),
                          style: TextStyle(fontSize: 12, color: tokens.meta),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : outline == null || outline.isEmpty
          ? _emptyState(tokens)
          : _bookView(tokens, outline),
    );
  }

  Widget _bookView(HomeTokens tokens, BookOutline outline) {
    final current = _continueIndex(outline);
    final currentChapter = outline.chapters[current];
    final progressPath = RepoMeta.readBookProgress(
      widget.repoRoot,
      outline.rootPath,
    );
    final hasProgress =
        progressPath != null && outline.indexOfPath(progressPath) >= 0;
    final savedMissing = hasProgress && _missingPaths.contains(progressPath);
    final homePath = _homePathFor(outline);
    final numberByPath = <String, String>{};
    if (_numbering) {
      // 与 Pages 站点一致：首页占门面不出现在编号序列里。
      final numbered = [
        for (final chapter in outline.chapters)
          if (chapter.path != homePath) chapter,
      ];
      final numbers = computeChapterNumbers([
        for (final chapter in numbered) chapter.depth,
      ]);
      for (var i = 0; i < numbered.length && i < numbers.length; i++) {
        numberByPath[numbered[i].path] = numbers[i];
      }
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            if (_missingPaths.isNotEmpty) ...[
              _missingBanner(tokens),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: tokens.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: tokens.greenTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.menu_book_outlined,
                          color: tokens.green,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              outline.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: tokens.title,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                _sourceLabel(context, outline.source),
                                _chaptersLabel(
                                  context,
                                  outline.chapters.length,
                                ),
                                if (outline.author.isNotEmpty) outline.author,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.meta,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (outline.description.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      outline.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: tokens.meta),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    hasProgress
                        ? savedMissing
                              ? context.s(
                                  'books.resumeAfterMissing',
                                  args: {'title': currentChapter.title},
                                )
                              : context.s(
                                  'books.lastRead',
                                  args: {'title': currentChapter.title},
                                )
                        : context.s('books.startFromBeginning'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: tokens.secondary),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _openChapter(outline, current),
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.green,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 19),
                        label: Text(
                          context.s(
                            hasProgress
                                ? 'books.continueReading'
                                : 'books.startReading',
                          ),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () =>
                            _openChapter(outline, _firstChapterIndex(outline)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.secondary,
                          side: BorderSide(color: tokens.border),
                        ),
                        child: Text(context.s('books.fromFirstChapter')),
                      ),
                    ],
                  ),
                  if (outline.source != BookOutlineSource.user) ...[
                    const SizedBox(height: 10),
                    if (_isOnShelf(outline))
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 18,
                            color: tokens.green,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            context.s('books.onShelf'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.green,
                            ),
                          ),
                        ],
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: () => _addOutlineToShelf(outline),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.green,
                          side: BorderSide(color: tokens.green.withAlpha(90)),
                        ),
                        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                        label: Text(context.s('books.addToShelf')),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Row(
                children: [
                  Text(
                    context.s('books.toc'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: tokens.section,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _openOutlineEditor,
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: Text(context.s('books.editToc')),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      textStyle: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: tokens.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.border),
              ),
              child: ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                // 关闭默认拖拽柄：长按整行即可拖动排序
                buildDefaultDragHandles: false,
                // onReorderItem 的 newIndex 已按移除项自动调整
                onReorderItem: _reorderChapter,
                proxyDecorator: (child, index, animation) => AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) => Material(
                    color: Color.lerp(
                      tokens.card,
                      tokens.greenTint,
                      animation.value,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: child,
                  ),
                ),
                itemCount: outline.chapters.length,
                itemBuilder: (context, i) {
                  return KeyedSubtree(
                    key: ValueKey('toc-${outline.chapters[i].path}'),
                    child: _chapterRow(
                      tokens,
                      outline,
                      i,
                      progressPath,
                      outline.chapters[i].path == homePath
                          ? context.s('books.home')
                          : numberByPath[outline.chapters[i].path],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chapterRow(
    HomeTokens tokens,
    BookOutline outline,
    int index,
    String? progressPath,
    String? number,
  ) {
    final chapter = outline.chapters[index];
    final current = chapter.path == progressPath;
    // 缺失文件灰显标记：pull 删文件或缓存过期时用户一眼可辨，点击仍有提示
    final missing = _missingPaths.contains(chapter.path);
    return Dismissible(
      key: ValueKey('toc-row-${chapter.path}'),
      // 右滑降级、左滑升级（行都保留）；删除走 ⋮ 菜单
      background: _swipeBackground(
        tokens,
        Icons.format_indent_increase,
        context.s('books.demote'),
        tokens.green,
        Alignment.centerLeft,
      ),
      secondaryBackground: _swipeBackground(
        tokens,
        Icons.format_indent_decrease,
        context.s('books.promote'),
        tokens.green,
        Alignment.centerRight,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          _editChapterAt(index, 'demote');
        } else {
          _editChapterAt(index, 'promote');
        }
        return false;
      },
      child: InkWell(
        onTap: () => _openChapter(outline, index),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: EdgeInsets.fromLTRB(14 + chapter.depth * 16, 9, 12, 9),
          decoration: current
              ? BoxDecoration(
                  color: tokens.greenTint,
                  borderRadius: BorderRadius.circular(12),
                )
              : null,
          child: Row(
            children: [
              SizedBox(
                width: 38,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    number ?? '${index + 1}'.padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: 12,
                      color: current ? tokens.green : tokens.meta,
                      fontWeight: current ? FontWeight.w700 : FontWeight.w500,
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
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: current ? FontWeight.w600 : FontWeight.w400,
                    color: missing
                        ? tokens.meta
                        : current
                        ? tokens.green
                        : tokens.secondary,
                    decoration: missing ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (missing)
                Text(
                  context.s('books.fileMissing'),
                  style: TextStyle(fontSize: 11.5, color: tokens.meta),
                ),
              // ⋮ 行内编辑：调整顺序/层级、删除，保存即同步用户书单
              PopupMenuButton<String>(
                tooltip: context.s('books.editChapter'),
                icon: Icon(Icons.more_vert, size: 18, color: tokens.chevron),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onSelected: (value) => _editChapterAt(index, value),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'up',
                    child: Text(context.s('books.moveUp')),
                  ),
                  PopupMenuItem(
                    value: 'down',
                    child: Text(context.s('books.moveDown')),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'promote',
                    child: Text(context.s('books.promoteIndent')),
                  ),
                  PopupMenuItem(
                    value: 'demote',
                    child: Text(context.s('books.demoteIndent')),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'remove',
                    child: Text(context.s('common.delete')),
                  ),
                ],
              ),
              if (!missing)
                Icon(
                  current ? Icons.play_arrow_rounded : Icons.chevron_right,
                  size: 19,
                  color: current ? tokens.green : tokens.chevron,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _missingBanner(HomeTokens tokens) {
    final count = _missingPaths.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: tokens.meta),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  count == 1
                      ? context.s('books.missingBannerOne')
                      : context.s(
                          'books.missingBanner',
                          args: {'count': count},
                        ),
                  style: TextStyle(fontSize: 13, color: tokens.secondary),
                ),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              TextButton(
                onPressed: _rescanning
                    ? null
                    : () => unawaited(_rescanInBackground()),
                child: Text(context.s('books.refresh')),
              ),
              TextButton(
                onPressed: _removeMissing,
                child: Text(context.s('books.removeMissing')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyState(HomeTokens tokens) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: tokens.greenTint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                Icons.menu_book_outlined,
                color: tokens.green,
                size: 26,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              context.s('books.emptyReaderTitle'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: tokens.title,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              context.s('books.emptyReaderHint'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, height: 1.5, color: tokens.meta),
            ),
          ],
        ),
      ),
    );
  }

  static String _sourceLabel(BuildContext context, BookOutlineSource source) =>
      context.s(switch (source) {
        BookOutlineSource.user => 'books.source.user',
        BookOutlineSource.manifest => 'books.source.manifest',
        BookOutlineSource.summary => 'books.source.summary',
        BookOutlineSource.sidebar => 'books.source.sidebar',
        BookOutlineSource.inferred => 'books.source.inferred',
        BookOutlineSource.config => 'books.source.config',
      });

  static String _chaptersLabel(BuildContext context, int count) => count == 1
      ? context.s('books.chapterCountOne')
      : context.s('books.chapterCount', args: {'count': count});
}
