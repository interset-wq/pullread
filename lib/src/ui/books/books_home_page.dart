import 'dart:io';

import 'package:flutter/material.dart';

import '../../books/book.dart';
import '../../books/book_index.dart';
import '../../books/book_shelf.dart';
import '../../books/user_books.dart';
import '../../i18n/app_strings.dart';
import '../home_feed.dart';
import '../reader/book_reader_page.dart';
import 'book_candidate_card.dart';
import 'book_create_from_tree_page.dart';
import 'book_editor_page.dart';

/// Bookshelf tab: lists user books and auto-detected book candidates from
/// every repository and local mirror, with one-tap add and creation flows.
class BooksHomePage extends StatefulWidget {
  const BooksHomePage({required this.sources, super.key});

  final List<Directory> sources;

  @override
  State<BooksHomePage> createState() => _BooksHomePageState();
}

class _BooksHomePageState extends State<BooksHomePage> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final userEntries = <(Directory, ShelfEntry)>[];
    final detectedEntries = <(Directory, ShelfEntry)>[];
    for (final source in widget.sources) {
      for (final entry in BookShelf.entriesFor(source.path)) {
        final item = (source, entry);
        if (entry.isUser) {
          userEntries.add(item);
        } else {
          detectedEntries.add(item);
        }
      }
    }
    final empty = userEntries.isEmpty && detectedEntries.isEmpty;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: Text(context.s('books.title'))),
      floatingActionButton: widget.sources.isEmpty
          ? null
          : FloatingActionButton(
              // Same green/paper accent as the repository tab's + button.
              backgroundColor: HomeTokens.of(context).green,
              foregroundColor: HomeTokens.of(context).paper,
              onPressed: () => _create(),
              tooltip: context.s('books.createTooltip'),
              child: const Icon(Icons.add),
            ),
      body: SafeArea(
        bottom: false,
        child: widget.sources.isEmpty
            ? Center(child: Text(context.s('books.noSources')))
            : empty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 44,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(context.s('books.emptyTitle')),
                    const SizedBox(height: 4),
                    Text(
                      context.s('books.emptyHint'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  children: [
                    if (userEntries.isNotEmpty) ...[
                      if (detectedEntries.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                          child: Text(
                            context.s('books.onShelf'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      for (final (source, entry) in userEntries)
                        _userBookCard(source, entry),
                    ],
                    if (detectedEntries.isNotEmpty) ...[
                      if (userEntries.isNotEmpty) const SizedBox(height: 14),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                        child: Text(
                          context.s('books.detectedSection'),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                        child: Text(
                          context.s('books.detectedHint'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      for (final (source, entry) in detectedEntries)
                        BookCandidateCard(
                          book: entry.detected!,
                          repoRoot: source.path,
                          repoName: source.path.split(RegExp(r'[\\/]')).last,
                          openLabelKey: 'books.openBook',
                          onTap: () => _openDetected(source, entry.detected!),
                          onAdd: () => _addDetected(source, entry.detected!),
                        ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _userBookCard(Directory source, ShelfEntry entry) {
    final book = entry.userBook!;
    final chapterLabel = entry.chapterCount == 1
        ? context.s('books.chapterCountOne')
        : context.s('books.chapterCount', args: {'count': entry.chapterCount});
    final sourceName = source.path.split(RegExp(r'[\\/]')).last;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: const Icon(Icons.menu_book_outlined),
        title: Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '$chapterLabel · $sourceName',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          tooltip: context.s('books.editTooltip'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => _edit(source, book),
        ),
        onTap: () => _open(source, book),
      ),
    );
  }

  Future<void> _refresh() async {
    for (final source in widget.sources) {
      await BookIndex.refresh(source.path);
    }
    if (mounted) setState(() {});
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
    if (mounted) setState(() {});
  }

  Future<void> _addDetected(Directory source, BookRoot candidate) async {
    final added = BookShelf.addDetected(source.path, candidate);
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
    setState(() {});
  }

  Future<void> _openDetected(Directory source, BookRoot candidate) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            BookReaderPage(repoRoot: source.path, rootPath: candidate.path),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _open(Directory source, UserBook book) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            BookReaderPage(repoRoot: source.path, rootPath: book.rootPath),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _edit(Directory source, UserBook book) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BookEditorPage(
          sources: widget.sources,
          initialSource: source,
          book: book,
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}
