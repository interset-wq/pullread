import 'dart:io';

import 'package:flutter/material.dart';

import '../../books/user_books.dart';
import '../../i18n/app_strings.dart';
import '../home_feed.dart';
import '../reader/book_reader_page.dart';
import 'book_create_from_tree_page.dart';
import 'book_editor_page.dart';

/// 电子书 tab：列出各来源的用户书单，进入阅读或编辑，并可新建。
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
    final books = <(Directory, UserBook)>[
      for (final source in widget.sources)
        for (final book in UserBookStore.read(source.path)) (source, book),
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: Text(context.s('books.title'))),
      floatingActionButton: widget.sources.isEmpty
          ? null
          : FloatingActionButton(
              // 与仓库 tab 的 + 同色：绿底纸色图标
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
            : books.isEmpty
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
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                itemCount: books.length,
                itemBuilder: (context, i) {
                  final (source, book) = books[i];
                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      leading: const Icon(Icons.menu_book_outlined),
                      title: Text(
                        book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${book.chapters.length == 1 ? context.s('books.chapterCountOne') : context.s('books.chapterCount', args: {'count': book.chapters.length})} · '
                        '${source.path.split(RegExp(r'[\\/]')).last}',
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
                },
              ),
      ),
    );
  }

  Future<void> _create() async {
    // 与仓库页 ⋮「创建电子书」共用同一条目录树流程；多来源时先选来源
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
