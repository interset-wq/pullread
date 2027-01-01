import 'package:material_ui/material_ui.dart';

import '../../books/book_shelf.dart';
import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import '../home_feed.dart';
import 'book_cover.dart';

String _statusLabel(BuildContext context, BookReadingStatus status) =>
    switch (status) {
      BookReadingStatus.reading => context.s('books.statusReading'),
      BookReadingStatus.unread => context.s('books.statusUnread'),
      BookReadingStatus.finished => context.s('books.statusFinished'),
    };

Color _statusColor(HomeTokens tokens, BookReadingStatus status) =>
    switch (status) {
      BookReadingStatus.reading => tokens.green,
      BookReadingStatus.unread => tokens.meta,
      BookReadingStatus.finished => tokens.pin,
    };

String _formatOrBook(BuildContext context, ShelfBook book) =>
    book.format?.label ?? context.s('books.formatBook');

/// Top hero card that resumes the most recently read book in one tap.
class ShelfHeroCard extends StatelessWidget {
  const ShelfHeroCard({required this.book, required this.onTap, super.key});

  final ShelfBook book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = HomeTokens.of(context);
    final percent = (book.progress * 100).round().clamp(0, 100);
    final chapter = book.lastReadChapterTitle;
    final semantic = [
      context.s('books.continueHeroTitle'),
      book.title,
      if (chapter != null)
        context.s('books.lastRead', args: {'title': chapter}),
      context.s('books.progressPercent', args: {'percent': percent}),
    ].join(', ');
    return Semantics(
      button: true,
      label: semantic,
      child: Card(
        margin: EdgeInsets.zero,
        color: tokens.card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BookCover(
                  title: book.title,
                  repoRoot: book.repoRoot,
                  coverPath: book.coverPath,
                  author: book.author,
                  width: 84,
                  height: 112,
                  borderRadius: 8,
                  showShadow: false,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.s('books.continueHeroTitle').toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: tokens.green,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (chapter != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          context.s('books.lastRead', args: {'title': chapter}),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.meta,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: book.progress,
                          minHeight: 5,
                          backgroundColor: tokens.segment,
                          color: tokens.green,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            context.s(
                              'books.progressPercent',
                              args: {'percent': percent},
                            ),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.meta,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _formatOrBook(context, book),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.meta,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.play_arrow_rounded,
                            size: 18,
                            color: tokens.green,
                          ),
                          const SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              context.s('books.continueReading'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.green,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact horizontal recent-reading card that resumes a chapter on tap.
class ShelfRecentCard extends StatelessWidget {
  const ShelfRecentCard({required this.book, required this.onTap, super.key});

  final ShelfBook book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final percent = (book.progress * 100).round().clamp(0, 100);
    return SizedBox(
      width: 224,
      child: Semantics(
        button: true,
        label: '${book.title}, ${_statusLabel(context, book.status)}',
        child: Card(
          margin: EdgeInsets.zero,
          color: tokens.card,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: tokens.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BookCover(
                    title: book.title,
                    repoRoot: book.repoRoot,
                    coverPath: book.coverPath,
                    author: book.author,
                    width: 48,
                    height: 64,
                    borderRadius: 8,
                    showShadow: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          context.s(
                            'books.progressPercent',
                            args: {'percent': percent},
                          ),
                          style: TextStyle(fontSize: 11, color: tokens.meta),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: book.progress,
                            minHeight: 4,
                            backgroundColor: tokens.segment,
                            color: tokens.green,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shelf grid card with cover, status badge, pinned marker and progress bar.
class ShelfBookGridCard extends StatelessWidget {
  const ShelfBookGridCard({
    required this.book,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });

  final ShelfBook book;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final status = book.status;
    final percent = (book.progress * 100).round().clamp(0, 100);
    final label = [
      book.title,
      _statusLabel(context, status),
      if (book.pinned) context.s('books.pinnedBadge'),
      context.s('books.progressPercent', args: {'percent': percent}),
    ].join(', ');
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 3 / 4,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  BookCover(
                    title: book.title,
                    repoRoot: book.repoRoot,
                    coverPath: book.coverPath,
                    author: book.author,
                    borderRadius: 8,
                    showShadow: false,
                  ),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: _CoverBadge(
                      text: _statusLabel(context, status),
                      color: _statusColor(tokens, status),
                    ),
                  ),
                  if (book.pinned)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Semantics(
                        label: context.s('books.pinnedBadge'),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(120),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.push_pin,
                            size: 12,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  if (book.progress > 0 || status != BookReadingStatus.unread)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SizedBox(
                        height: 4,
                        child: LinearProgressIndicator(
                          value: book.progress,
                          minHeight: 4,
                          backgroundColor: Colors.black.withAlpha(70),
                          color: tokens.green,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              book.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.22,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              book.author.isNotEmpty ? book.author : book.repoName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: tokens.meta),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lazy responsive grid sliver of shelf book cards.
class ShelfBookGridSliver extends StatelessWidget {
  const ShelfBookGridSliver({
    required this.books,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });

  final List<ShelfBook> books;
  final ValueChanged<ShelfBook> onTap;
  final ValueChanged<ShelfBook> onLongPress;

  static int _columnsFor(double width) {
    if (width < 280) return 2;
    if (width < 600) return 3;
    if (width < 900) return 4;
    if (width < 1200) return 5;
    if (width < 1500) return 6;
    return 7;
  }

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final columns = _columnsFor(width);
          const spacing = 12.0;
          final cardWidth = (width - spacing * (columns - 1)) / columns;
          final scaler = MediaQuery.textScalerOf(context);
          final textBlock =
              scaler.scale(12.5) * 1.22 * 2 + scaler.scale(10.5) * 1.35 + 12;
          final extent = cardWidth * 4 / 3 + textBlock;
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: 16,
              mainAxisExtent: extent,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final book = books[index];
              return ShelfBookGridCard(
                book: book,
                onTap: () => onTap(book),
                onLongPress: () => onLongPress(book),
              );
            }, childCount: books.length),
          );
        },
      ),
    );
  }
}

class _CoverBadge extends StatelessWidget {
  const _CoverBadge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 88),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(130),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                height: 1.15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
