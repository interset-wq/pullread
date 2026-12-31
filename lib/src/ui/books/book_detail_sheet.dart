import 'package:material_ui/material_ui.dart';

import '../../books/book_shelf.dart';
import '../../books/user_books.dart';
import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import '../home_feed.dart';
import 'book_cover.dart';

/// Book detail sheet: cover, metadata, chapter progress and shelf actions.
class BookDetailSheet extends StatefulWidget {
  const BookDetailSheet({
    required this.book,
    required this.onOpenChapter,
    required this.onOpenContents,
    required this.onEdit,
    required this.onChanged,
    this.onOpenRepository,
    this.onExportEpub,
    this.onExportPdf,
    super.key,
  });

  final ShelfBook book;

  /// Opens the book at [chapterPath], or resumes when null.
  final Future<void> Function(String? chapterPath) onOpenChapter;
  final Future<void> Function() onOpenContents;
  final Future<void> Function() onEdit;

  /// Called after pinned/status metadata changes; reloads the shelf.
  final VoidCallback onChanged;
  final Future<void> Function()? onOpenRepository;
  final Future<void> Function()? onExportEpub;
  final Future<void> Function()? onExportPdf;

  @override
  State<BookDetailSheet> createState() => _BookDetailSheetState();
}

class _BookDetailSheetState extends State<BookDetailSheet> {
  late BookReadingStatus _status = widget.book.status;
  late double _progress = widget.book.progress;
  late bool _pinned = widget.book.pinned;

  ShelfBook get _book => widget.book;
  String get _repoRoot => _book.repoRoot;
  String get _rootPath => _book.rootPath;

  void _setStatus(BookReadingStatus status) {
    RepoMeta.setBookStatus(_repoRoot, _rootPath, status);
    final meta = RepoMeta.readBookShelfMeta(_repoRoot, _rootPath);
    setState(() {
      _status = status;
      _pinned = meta.pinned;
      _progress = status == BookReadingStatus.finished
          ? 1.0
          : status == BookReadingStatus.unread
          ? 0.0
          : _book.progress;
    });
    widget.onChanged();
  }

  void _togglePin() {
    final pinned = RepoMeta.toggleBookPinned(_repoRoot, _rootPath);
    setState(() => _pinned = pinned);
    widget.onChanged();
  }

  Future<void> _closeThen(Future<void> Function() action) async {
    Navigator.of(context).pop();
    await action();
  }

  Future<void> _removeFromShelf() async {
    final title = _book.title;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.s('books.removeFromShelfTitle')),
        content: Text(
          context.s('books.removeFromShelfBody', args: {'title': title}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.s('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.s('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final userBook = _book.entry.userBook;
    if (userBook == null) return;
    final books = [...UserBookStore.read(_repoRoot)]
      ..removeWhere((book) => book.id == userBook.id);
    if (!UserBookStore.save(_repoRoot, books)) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(context.s('books.saveFailed'))));
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = context.s('books.removedFromShelf', args: {'title': title});
    Navigator.of(context).pop();
    widget.onChanged();
    messenger?.showSnackBar(
      SnackBar(duration: const Duration(seconds: 2), content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = HomeTokens.of(context);
    final formatLabel = _book.format?.label ?? context.s('books.formatBook');
    final chaptersLabel = _book.chapterCount == 1
        ? context.s('books.chapterCountOne')
        : context.s('books.chapterCount', args: {'count': _book.chapterCount});
    final chapters = _book.entry.userBook?.chapters ?? const <UserChapter>[];
    final fractions = _book.chapterFractions;
    final percent = (_progress * 100).round().clamp(0, 100);
    final statusLabel = switch (_status) {
      BookReadingStatus.reading => context.s('books.statusReading'),
      BookReadingStatus.unread => context.s('books.statusUnread'),
      BookReadingStatus.finished => context.s('books.statusFinished'),
    };
    final continueLabel = _status == BookReadingStatus.unread
        ? context.s('books.startReading')
        : context.s('books.continueReading');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.s('books.detailTitle'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: _pinned
                    ? context.s('books.unpinTooltip')
                    : context.s('books.pinTooltip'),
                icon: Icon(
                  _pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  semanticLabel: _pinned
                      ? context.s('books.unpinTooltip')
                      : context.s('books.pinTooltip'),
                ),
                onPressed: _togglePin,
              ),
              IconButton(
                tooltip: context.s('common.cancel'),
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BookCover(
                    title: _book.title,
                    repoRoot: _repoRoot,
                    coverPath: _book.coverPath,
                    author: _book.author,
                    width: 92,
                    height: 123,
                    borderRadius: 8,
                    showShadow: false,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _book.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                        if (_book.author.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            _book.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.meta,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          '$formatLabel · $chaptersLabel',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.meta,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.greenTint,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                statusLabel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.green,
                                ),
                              ),
                            ),
                            if (_pinned) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.segment,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  context.s('books.pinnedBadge'),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.secondary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_book.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _book.description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.secondary,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: _progress,
                        minHeight: 6,
                        backgroundColor: tokens.segment,
                        color: tokens.green,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    context.s(
                      'books.progressPercent',
                      args: {'percent': percent},
                    ),
                    style: TextStyle(fontSize: 12, color: tokens.meta),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () =>
                        _closeThen(() => widget.onOpenChapter(null)),
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.green,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(continueLabel),
                  ),
                  OutlinedButton(
                    onPressed: chapters.isEmpty
                        ? null
                        : () => _closeThen(
                            () => widget.onOpenChapter(chapters.first.path),
                          ),
                    child: Text(context.s('books.fromFirstChapter')),
                  ),
                  OutlinedButton(
                    onPressed: () => _closeThen(widget.onOpenContents),
                    child: Text(context.s('books.openContents')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  if (_status != BookReadingStatus.finished)
                    TextButton.icon(
                      onPressed: () => _setStatus(BookReadingStatus.finished),
                      icon: const Icon(Icons.done_all_rounded, size: 17),
                      label: Text(context.s('books.markFinished')),
                    )
                  else
                    TextButton.icon(
                      onPressed: () => _setStatus(BookReadingStatus.reading),
                      icon: const Icon(Icons.menu_book_outlined, size: 17),
                      label: Text(context.s('books.markReading')),
                    ),
                  if (_status == BookReadingStatus.unread)
                    TextButton.icon(
                      onPressed: () => _setStatus(BookReadingStatus.reading),
                      icon: const Icon(Icons.play_arrow_outlined, size: 17),
                      label: Text(context.s('books.markReading')),
                    )
                  else if (_status != BookReadingStatus.unread)
                    TextButton.icon(
                      onPressed: () => _setStatus(BookReadingStatus.unread),
                      icon: const Icon(Icons.remove_done_outlined, size: 17),
                      label: Text(context.s('books.markUnread')),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                context.s('books.detailChapters'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: tokens.section,
                ),
              ),
              const SizedBox(height: 6),
              if (chapters.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    context.s('books.noChapters'),
                    style: TextStyle(color: tokens.meta),
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: tokens.border),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < chapters.length; i++)
                        _chapterRow(
                          context,
                          tokens,
                          chapters[i],
                          fractions[chapters[i].path] ?? 0,
                          showDivider: i < chapters.length - 1,
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.folder_outlined, color: tokens.icon),
                title: Text(context.s('books.sourceRepo')),
                subtitle: Text(
                  _book.repoName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: widget.onOpenRepository == null
                    ? null
                    : TextButton(
                        onPressed: () => _closeThen(widget.onOpenRepository!),
                        child: Text(context.s('books.openRepository')),
                      ),
              ),
              if (widget.onExportEpub != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.file_download_outlined,
                    color: tokens.icon,
                  ),
                  title: Text(context.s('books.exportEpub')),
                  subtitle: Text(context.s('books.exportEpubSubtitle')),
                  onTap: () => _closeThen(widget.onExportEpub!),
                ),
              if (widget.onExportPdf != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.picture_as_pdf_outlined,
                    color: tokens.icon,
                  ),
                  title: Text(context.s('books.exportPdf')),
                  subtitle: Text(context.s('books.exportPdfSubtitle')),
                  onTap: () => _closeThen(widget.onExportPdf!),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.edit_outlined, color: tokens.icon),
                title: Text(context.s('books.editToc')),
                onTap: () => _closeThen(widget.onEdit),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.delete_outline, color: tokens.red),
                title: Text(
                  context.s('books.removeFromShelf'),
                  style: TextStyle(color: tokens.red),
                ),
                onTap: _removeFromShelf,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chapterRow(
    BuildContext context,
    HomeTokens tokens,
    UserChapter chapter,
    double fraction, {
    required bool showDivider,
  }) {
    final percent = (fraction.clamp(0.0, 1.0) * 100).round();
    return Column(
      children: [
        InkWell(
          onTap: () => _closeThen(() => widget.onOpenChapter(chapter.path)),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12 + chapter.depth * 12.0, 10, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        chapter.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.3,
                          color: tokens.secondary,
                        ),
                      ),
                      if (fraction > 0) ...[
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: fraction.clamp(0.0, 1.0),
                            minHeight: 3,
                            backgroundColor: tokens.segment,
                            color: tokens.green,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  percent > 0 ? '$percent%' : '',
                  style: TextStyle(fontSize: 11.5, color: tokens.meta),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 18, color: tokens.chevron),
              ],
            ),
          ),
        ),
        if (showDivider) Divider(height: 1, indent: 12, color: tokens.divider),
      ],
    );
  }
}
