import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../books/book_epub.dart';
import '../../books/book_index.dart';
import '../../books/book_outline.dart';
import '../../books/book_shelf.dart';
import '../../books/book_site.dart';
import '../../diagnostics/app_log.dart';
import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import '../../local/local_folder_service.dart';
import '../../notes/note_index.dart';
import '../../theme/app_prefs.dart';
import '../home_feed.dart';
import '../lumi_page.dart';
import '../pdf_export_task.dart';
import '../reader/book_pages_page.dart';
import '../reader/book_reader_page.dart';
import '../reader/local_reader_server.dart';
import '../reader/web_reader_labels.dart';
import 'book_candidate_card.dart';
import 'book_create_from_tree_page.dart';
import 'book_detail_sheet.dart';
import 'book_editor_page.dart';
import 'bookshelf_controls.dart';
import 'bookshelf_widgets.dart';

enum _ShelfSort { recent, title, added }

/// Bookshelf tab: mainstream shelf layout for user books with continue-reading
/// hero, recent row, responsive cover grid, search/filter/sort controls and a
/// discovery section for auto-detected book candidates.
class BooksHomePage extends StatefulWidget {
  const BooksHomePage({
    required this.sources,
    this.onOpenRepository,
    this.onOpenChapter,
    this.onEbookIndexWithLumi,
    super.key,
  });

  final List<Directory> sources;

  /// Optional cross-link used by book details to open the source repository.
  final Future<void> Function(Directory repo)? onOpenRepository;

  /// Optional hook that opens Lumi with a prepared ebook-index prompt.
  final Future<void> Function(Directory source)? onEbookIndexWithLumi;

  /// Optional hook that opens a chapter; defaults to pushing Pages mode.
  final Future<void> Function(
    String repoRoot,
    String rootPath,
    String chapterPath,
  )?
  onOpenChapter;

  @override
  State<BooksHomePage> createState() => _BooksHomePageState();
}

class _BooksHomePageState extends State<BooksHomePage>
    with WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  List<ShelfBook> _items = const [];
  String? _error;
  bool _refreshing = false;
  String _query = '';
  String _statusFilter = 'all';
  String _repoFilter = 'all';
  String _formatFilter = 'all';
  _ShelfSort _sort = _ShelfSort.recent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reloadFromDisk();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant BooksHomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameSources(oldWidget.sources, widget.sources)) {
      _reloadFromDisk();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _reloadFromDisk();
    }
  }

  static bool _sameSources(List<Directory> a, List<Directory> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].path != b[i].path) return false;
    }
    return true;
  }

  List<ShelfBook> _collect() {
    final out = <ShelfBook>[];
    for (final source in widget.sources) {
      out.addAll(BookShelf.shelfBooks(source.path));
    }
    return out;
  }

  void _reloadFromDisk() {
    try {
      final items = _collect();
      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _error = 'load');
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      for (final source in widget.sources) {
        await BookIndex.refresh(source.path);
      }
    } on Object {
      // Index refresh failures leave the shelf usable with cached data.
    }
    if (!mounted) return;
    try {
      final items = _collect();
      setState(() {
        _items = items;
        _error = null;
        _refreshing = false;
      });
    } on Object {
      setState(() {
        _error = 'load';
        _refreshing = false;
      });
    }
  }

  bool _matchesQuery(ShelfBook book) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    final haystack = [
      book.title,
      book.author,
      book.repoName,
      book.description,
      book.lastReadChapterTitle ?? '',
      book.format?.label ?? '',
    ].join(' ').toLowerCase();
    return haystack.contains(q);
  }

  bool _matchesRepo(ShelfBook book) =>
      _repoFilter == 'all' || book.repoRoot == _repoFilter;

  bool _matchesFormat(ShelfBook book) =>
      _formatFilter == 'all' || shelfFormatKey(book) == _formatFilter;

  List<ShelfBook> _filteredShelf(List<ShelfBook> shelf) {
    final status = switch (_statusFilter) {
      'reading' => BookReadingStatus.reading,
      'unread' => BookReadingStatus.unread,
      'finished' => BookReadingStatus.finished,
      _ => null,
    };
    return shelf.where((book) {
      if (!_matchesQuery(book)) return false;
      if (!_matchesRepo(book)) return false;
      if (!_matchesFormat(book)) return false;
      if (status != null && book.status != status) return false;
      return true;
    }).toList();
  }

  List<ShelfBook> _filteredDetected(List<ShelfBook> detected) {
    return detected.where((book) {
      if (!_matchesQuery(book)) return false;
      if (!_matchesRepo(book)) return false;
      if (!_matchesFormat(book)) return false;
      if (_statusFilter != 'all') {
        final status = switch (_statusFilter) {
          'reading' => BookReadingStatus.reading,
          'unread' => BookReadingStatus.unread,
          'finished' => BookReadingStatus.finished,
          _ => null,
        };
        if (status != null && book.status != status) return false;
      }
      return true;
    }).toList();
  }

  static int _compareRecent(ShelfBook a, ShelfBook b) {
    final ao = a.lastOpenedAt;
    final bo = b.lastOpenedAt;
    if (ao != null && bo != null) {
      final cmp = bo.compareTo(ao);
      if (cmp != 0) return cmp;
    } else if (ao != null) {
      return -1;
    } else if (bo != null) {
      return 1;
    }
    final aa = a.addedAt;
    final ba = b.addedAt;
    if (aa != null && ba != null) {
      final cmp = ba.compareTo(aa);
      if (cmp != 0) return cmp;
    }
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  List<ShelfBook> _sortedShelf(List<ShelfBook> shelf) {
    final out = [...shelf];
    out.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      switch (_sort) {
        case _ShelfSort.recent:
          return _compareRecent(a, b);
        case _ShelfSort.title:
          final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
          if (cmp != 0) return cmp;
          return _compareRecent(a, b);
        case _ShelfSort.added:
          final aa = a.addedAt;
          final ba = b.addedAt;
          if (aa != null && ba != null) {
            final cmp = ba.compareTo(aa);
            if (cmp != 0) return cmp;
          } else if (aa != null) {
            return -1;
          } else if (ba != null) {
            return 1;
          }
          return _compareRecent(a, b);
      }
    });
    return out;
  }

  bool get _hasActiveFilters =>
      _query.isNotEmpty ||
      _statusFilter != 'all' ||
      _repoFilter != 'all' ||
      _formatFilter != 'all';

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _statusFilter = 'all';
      _repoFilter = 'all';
      _formatFilter = 'all';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = HomeTokens.of(context);
    final shelf = _items.where((book) => book.isUser).toList();
    final detected = _items.where((book) => !book.isUser).toList();
    final filteredShelf = _sortedShelf(_filteredShelf(shelf));
    final filteredDetected = _filteredDetected(detected);
    final empty = _items.isEmpty;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(context.s('books.title')),
        actions: [
          if (widget.sources.isNotEmpty)
            IconButton(
              key: const ValueKey('books-ai-ebook'),
              tooltip: context.s('books.aiEbook'),
              icon: const Icon(Icons.auto_awesome_outlined),
              onPressed: _openEbookIndexWithLumi,
            ),
          if (shelf.isNotEmpty)
            PopupMenuButton<_ShelfSort>(
              tooltip: context.s('books.sort'),
              icon: const Icon(Icons.sort),
              initialValue: _sort,
              onSelected: (value) => setState(() => _sort = value),
              itemBuilder: (menuContext) => [
                _sortItem(
                  menuContext,
                  _ShelfSort.recent,
                  context.s('books.sortRecent'),
                ),
                _sortItem(
                  menuContext,
                  _ShelfSort.title,
                  context.s('books.sortTitle'),
                ),
                _sortItem(
                  menuContext,
                  _ShelfSort.added,
                  context.s('books.sortAdded'),
                ),
              ],
            ),
        ],
      ),
      floatingActionButton: widget.sources.isEmpty
          ? null
          : FloatingActionButton(
              // Same green/paper accent as the repository tab's + button.
              backgroundColor: tokens.green,
              foregroundColor: tokens.paper,
              onPressed: () => _create(),
              tooltip: context.s('books.createTooltip'),
              child: const Icon(Icons.add),
            ),
      body: SafeArea(
        bottom: false,
        child: widget.sources.isEmpty
            ? Center(child: Text(context.s('books.noSources')))
            : _buildBody(
                context,
                theme,
                tokens,
                shelf,
                detected,
                filteredShelf,
                filteredDetected,
                empty,
              ),
      ),
    );
  }

  PopupMenuItem<_ShelfSort> _sortItem(
    BuildContext menuContext,
    _ShelfSort value,
    String label,
  ) {
    final selected = _sort == value;
    return PopupMenuItem<_ShelfSort>(
      value: value,
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: selected
                ? Icon(
                    Icons.check,
                    size: 18,
                    color: Theme.of(menuContext).colorScheme.primary,
                  )
                : null,
          ),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    HomeTokens tokens,
    List<ShelfBook> shelf,
    List<ShelfBook> detected,
    List<ShelfBook> filteredShelf,
    List<ShelfBook> filteredDetected,
    bool empty,
  ) {
    if (_error != null) {
      return ShelfErrorState(onRetry: _reloadFromDisk);
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (_refreshing)
            const SliverToBoxAdapter(
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (empty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: ShelfEmptyState(),
            )
          else ...[
            if (shelf.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: ShelfSearchField(
                    controller: _searchController,
                    query: _query,
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
              ),
            if (shelf.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: ShelfFilterBar(
                    shelf: shelf,
                    statusFilter: _statusFilter,
                    repoFilter: _repoFilter,
                    formatFilter: _formatFilter,
                    hasActiveFilters: _hasActiveFilters,
                    onStatusChanged: (value) =>
                        setState(() => _statusFilter = value),
                    onRepoChanged: (value) =>
                        setState(() => _repoFilter = value),
                    onFormatChanged: (value) =>
                        setState(() => _formatFilter = value),
                    onClear: _clearFilters,
                  ),
                ),
              ),
            ..._shelfSlivers(context, theme, tokens, shelf, filteredShelf),
            if (!_hasActiveFilters && filteredDetected.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 2),
                  child: Text(
                    context.s('books.detectedSection'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                  child: Text(
                    context.s('books.detectedHint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: tokens.meta,
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverList.builder(
                  itemCount: filteredDetected.length,
                  itemBuilder: (context, index) {
                    final book = filteredDetected[index];
                    return BookCandidateCard(
                      book: book.entry.detected!,
                      repoRoot: book.repoRoot,
                      repoName: book.repoName,
                      openLabelKey: 'books.openBook',
                      onTap: () => _openDetected(book),
                      onAdd: () => _addDetected(book),
                    );
                  },
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ],
      ),
    );
  }

  List<Widget> _shelfSlivers(
    BuildContext context,
    ThemeData theme,
    HomeTokens tokens,
    List<ShelfBook> shelf,
    List<ShelfBook> filteredShelf,
  ) {
    if (shelf.isEmpty) return const [];
    final active = _hasActiveFilters;
    final recentCandidates = [...shelf]..sort(_compareRecent);
    ShelfBook? hero;
    if (!active) {
      for (final book in recentCandidates) {
        if (book.status == BookReadingStatus.reading ||
            book.lastReadChapterPath != null ||
            book.progress > 0) {
          hero = book;
          break;
        }
      }
    }
    final recent = !active
        ? recentCandidates
              .where(
                (book) =>
                    book.id != hero?.id &&
                    (book.lastOpenedAt != null ||
                        book.status == BookReadingStatus.reading ||
                        book.progress > 0),
              )
              .take(8)
              .toList()
        : const <ShelfBook>[];
    final featured = hero;
    return [
      if (!active && featured != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: ShelfHeroCard(
              book: featured,
              onTap: () => _openChapter(
                featured,
                chapterPath: featured.lastReadChapterPath,
              ),
            ),
          ),
        ),
      if (recent.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              context.s('books.recentSection'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: recent.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final book = recent[index];
                return ShelfRecentCard(
                  book: book,
                  onTap: () =>
                      _openChapter(book, chapterPath: book.lastReadChapterPath),
                );
              },
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
          child: Text(
            context.s(
              'books.shelfSection',
              args: {'count': filteredShelf.length},
            ),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      if (filteredShelf.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ShelfNoMatchCard(onClear: _clearFilters),
          ),
        )
      else
        ShelfBookGridSliver(
          books: filteredShelf,
          onTap: _openDetail,
          onLongPress: _togglePin,
        ),
    ];
  }

  Future<void> _openDetail(ShelfBook book) async {
    if (!book.isUser) return;
    final sheet = BookDetailSheet(
      book: book,
      onOpenChapter: (path) => _openChapter(book, chapterPath: path),
      onOpenContents: () => _openContents(book),
      onEdit: () => _edit(book),
      onChanged: _reloadFromDisk,
      onOpenRepository: widget.onOpenRepository == null
          ? null
          : () => _openRepository(book),
      onExportEpub: () => _exportEpub(book),
      onExportPdf: () => _exportPdf(book),
    );
    final width = MediaQuery.sizeOf(context).width;
    if (width < 720) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: sheet),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 760,
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.9,
            ),
            child: sheet,
          ),
        ),
      );
    }
    if (mounted) _reloadFromDisk();
  }

  Future<void> _togglePin(ShelfBook book) async {
    RepoMeta.toggleBookPinned(book.repoRoot, book.rootPath);
    _reloadFromDisk();
  }

  Future<void> _openEbookIndexWithLumi() async {
    Directory? source;
    if (widget.sources.length == 1) {
      source = widget.sources.first;
    } else if (widget.sources.length > 1) {
      source = await showDialog<Directory>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(context.s('books.selectRepo')),
          children: [
            for (final candidate in widget.sources)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, candidate),
                child: Text(
                  candidate.path.split(RegExp(r'[\\/]')).last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      );
    }
    if (!mounted || source == null) return;
    final callback = widget.onEbookIndexWithLumi;
    if (callback != null) {
      await callback(source);
      if (mounted) _reloadFromDisk();
      return;
    }
    final isLocal = LocalFolderService.isLocalMirror(source.path);
    final name = source.path.split(RegExp(r'[\\/]')).last;
    final draft = context.s(
      isLocal ? 'books.aiIndexPromptLocal' : 'books.aiIndexPromptRepo',
      args: {'name': name},
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => LumiPage(initialDraft: draft)),
    );
    if (mounted) _reloadFromDisk();
  }

  Future<void> _create() async {
    // Share the repository page's tree picker; choose a source when multiple exist.
    Directory? source;
    if (widget.sources.length == 1) {
      source = widget.sources.first;
    } else if (widget.sources.length > 1) {
      source = await showDialog<Directory>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(context.s('books.selectRepo')),
          children: [
            for (final candidate in widget.sources)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, candidate),
                child: Text(
                  candidate.path.split(RegExp(r'[\\/]')).last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      );
    }
    if (!mounted || source == null) return;
    final repo = source;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BookCreateFromTreePage(repoRoot: repo, files: const []),
      ),
    );
    if (mounted) _reloadFromDisk();
  }

  Future<void> _addDetected(ShelfBook book) async {
    final candidate = book.entry.detected!;
    final added = BookShelf.addDetected(book.repoRoot, candidate);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (added == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(context.s('books.addFailed'))),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            context.s('books.addedToShelf', args: {'title': added.title}),
          ),
        ),
      );
    }
    _reloadFromDisk();
  }

  Future<void> _openDetected(ShelfBook book) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            BookReaderPage(repoRoot: book.repoRoot, rootPath: book.rootPath),
      ),
    );
    if (mounted) _reloadFromDisk();
  }

  Future<void> _openContents(ShelfBook book) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            BookReaderPage(repoRoot: book.repoRoot, rootPath: book.rootPath),
      ),
    );
    if (mounted) _reloadFromDisk();
  }

  Future<void> _edit(ShelfBook book) async {
    final userBook = book.entry.userBook;
    if (userBook == null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BookEditorPage(
          sources: widget.sources,
          initialSource: Directory(book.repoRoot),
          book: userBook,
        ),
      ),
    );
    if (mounted) _reloadFromDisk();
  }

  Future<void> _openRepository(ShelfBook book) async {
    final callback = widget.onOpenRepository;
    if (callback == null) return;
    await callback(Directory(book.repoRoot));
    if (mounted) _reloadFromDisk();
  }

  Future<void> _exportEpub(ShelfBook book) async {
    final strings = context.strings;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final language = Localizations.localeOf(context).languageCode;
    final contentsLabel = strings('books.toc');
    final firstChapterLabel = strings('books.fromFirstChapter');
    try {
      var files = NoteIndexCache.read(book.repoRoot);
      if (files == null) {
        files = await scanNotesInBackground(book.repoRoot);
        await NoteIndexCache.write(book.repoRoot, files);
      }
      final outline = BookOutlineReader.read(
        book.repoRoot,
        book.rootPath,
        files,
        strings: strings,
      );
      if (outline == null || outline.chapters.isEmpty) {
        messenger?.showSnackBar(
          SnackBar(content: Text(strings('books.epubEmpty'))),
        );
        return;
      }
      final result = await BookEpubExporter.build(
        repoRoot: book.repoRoot,
        rootPath: book.rootPath,
        title: book.title,
        author: book.author.isNotEmpty ? book.author : outline.author,
        description: book.description.isNotEmpty
            ? book.description
            : outline.description,
        coverPath: book.coverPath ?? outline.coverPath,
        chapters: outline.chapters,
        language: language,
        contentsLabel: contentsLabel,
        firstChapterLabel: firstChapterLabel,
      );
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, result.fileName));
      await file.writeAsBytes(result.bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/epub+zip')],
          subject: strings(
            'books.epubShareSubject',
            args: {'title': book.title},
          ),
          text: strings(
            'books.epubShareText',
            args: {'count': result.chapterCount},
          ),
        ),
      );
    } on Object catch (e, st) {
      AppLog.instance.error(
        'books',
        'epub export failed',
        error: e,
        stackTrace: st,
      );
      messenger?.showSnackBar(
        SnackBar(
          content: Text(strings('books.epubFailed', args: {'error': e})),
        ),
      );
    }
  }

  Future<void> _exportPdf(ShelfBook book) async {
    final strings = context.strings;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final controller = PdfExportTaskController.instance;
    if (controller.isExporting) {
      messenger?.showSnackBar(SnackBar(content: Text(strings('pdf.busy'))));
      return;
    }
    LocalReaderServer? server;
    try {
      var files = NoteIndexCache.read(book.repoRoot);
      if (files == null) {
        files = await scanNotesInBackground(book.repoRoot);
        await NoteIndexCache.write(book.repoRoot, files);
      }
      final outline = BookOutlineReader.read(
        book.repoRoot,
        book.rootPath,
        files,
        strings: strings,
      );
      if (outline == null || outline.chapters.isEmpty) {
        messenger?.showSnackBar(SnackBar(content: Text(strings('pdf.empty'))));
        return;
      }
      final site = BookSite.fromOutline(
        outline: outline,
        homePath: BookSite.findHomePath(
          outline.rootPath,
          files.map((file) => file.relativePath),
        ),
        numbering:
            RepoMeta.readBookNumbering(book.repoRoot, outline.rootPath) ??
            AppPrefs.instance?.tocNumbering ??
            true,
        initialPath: outline.chapters.first.path,
        strings: strings,
      );
      server = await LocalReaderServer.startBook(
        repoRoot: book.repoRoot,
        site: site,
        obsidianCompat: AppPrefs.instance?.obsidianCompat ?? false,
        ui: webReaderUiLabels(strings),
        lang: webReaderLangTag(strings),
      );
      if (!mounted) {
        await server.close();
        return;
      }
      final exportServer = server;
      server = null;
      await launchBackgroundPdfExport(
        context: context,
        url: exportServer.printUri(book: true).toString(),
        title: book.title,
        shareSubject: strings('pdf.shareSubject', args: {'title': book.title}),
        shareText: strings(
          'pdf.bookShareText',
          args: {'count': outline.chapters.length},
        ),
        cleanup: exportServer.close,
      );
    } on Object catch (e, st) {
      await server?.close();
      AppLog.instance.error(
        'books',
        'pdf export failed',
        error: e,
        stackTrace: st,
      );
      messenger?.showSnackBar(
        SnackBar(content: Text(strings('pdf.failed', args: {'error': e}))),
      );
    }
  }

  /// Opens the book directly in Pages mode at [chapterPath] (or the saved
  /// chapter), restoring the chapter's exact scroll position and bookmarks.
  Future<void> _openChapter(ShelfBook book, {String? chapterPath}) async {
    final repoRoot = book.repoRoot;
    final rootPath = book.rootPath;
    final strings = context.strings;
    try {
      var files = NoteIndexCache.read(repoRoot);
      if (files == null) {
        files = await scanNotesInBackground(repoRoot);
        await NoteIndexCache.write(repoRoot, files);
      }
      final outline = BookOutlineReader.read(
        repoRoot,
        rootPath,
        files,
        strings: strings,
      );
      if (outline == null || outline.chapters.isEmpty) {
        if (mounted) await _openContents(book);
        return;
      }
      final sep = Platform.pathSeparator;
      final generated = {
        for (final chapter in outline.chapters)
          if (chapter.isGenerated) chapter.path,
      };
      bool exists(String path) =>
          generated.contains(path) ||
          File('$repoRoot$sep${path.replaceAll('/', sep)}').existsSync();
      var target = chapterPath ?? RepoMeta.readBookProgress(repoRoot, rootPath);
      if (target == null || outline.indexOfPath(target) < 0) {
        target = outline.chapters.first.path;
      }
      if (!exists(target)) {
        final from = outline.indexOfPath(target);
        String? next;
        for (var i = (from < 0 ? 0 : from); i < outline.chapters.length; i++) {
          final candidate = outline.chapters[i];
          if (exists(candidate.path)) {
            next = candidate.path;
            break;
          }
        }
        for (var i = 0; next == null && i < from; i++) {
          final candidate = outline.chapters[i];
          if (exists(candidate.path)) next = candidate.path;
        }
        target = next;
      }
      if (target == null) {
        if (mounted) await _openContents(book);
        return;
      }
      final index = outline.indexOfPath(target);
      final fraction = outline.chapters.isEmpty
          ? 0.0
          : (index < 0 ? 0 : index) / outline.chapters.length;
      RepoMeta.saveBookProgress(
        repoRoot,
        outline.rootPath,
        target,
        fraction: fraction,
      );
      final opener = widget.onOpenChapter;
      if (opener != null) {
        await opener(repoRoot, outline.rootPath, target);
        if (mounted) _reloadFromDisk();
        return;
      }
      final numbering =
          RepoMeta.readBookNumbering(repoRoot, outline.rootPath) ??
          AppPrefs.instance?.tocNumbering ??
          true;
      final homePath = BookSite.findHomePath(
        outline.rootPath,
        files.map((file) => file.relativePath),
      );
      final site = BookSite.fromOutline(
        outline: outline,
        homePath: homePath,
        numbering: numbering,
        initialPath: target,
        strings: strings,
      );
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => BookPagesPage(repoRoot: repoRoot, site: site),
        ),
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.s('books.openBookFailed'))),
        );
      }
    }
    if (mounted) _reloadFromDisk();
  }
}
