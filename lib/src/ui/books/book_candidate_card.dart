import 'package:flutter/material.dart';

import '../../books/book.dart';
import '../../i18n/app_strings.dart';
import '../repo_image.dart';

/// Compact card for a detected book candidate on the repository page and
/// bookshelf discovery section.
class BookCandidateCard extends StatelessWidget {
  const BookCandidateCard({
    required this.book,
    required this.repoRoot,
    required this.repoName,
    required this.onTap,
    this.onAdd,
    this.openLabelKey = 'books.startReading',
    this.showRepo = true,
    super.key,
  });

  final BookRoot book;
  final String repoRoot;
  final String repoName;
  final VoidCallback onTap;

  /// Null when the book is already on the shelf.
  final VoidCallback? onAdd;
  final String openLabelKey;
  final bool showRepo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final format = book.format?.label ?? context.s('books.source.inferred');
    final chapters = book.chapterCount == 1
        ? context.s('books.chapterCountOne')
        : context.s('books.chapterCount', args: {'count': book.chapterCount});
    final meta = [
      format,
      chapters,
      if (showRepo) context.s('books.fromRepo', args: {'name': repoName}),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _BookCover(book: book, repoRoot: repoRoot, theme: theme),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (book.author.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            book.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (book.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            book.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  if (onAdd != null)
                    FilledButton.tonalIcon(
                      onPressed: onAdd,
                      icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                      label: Text(context.s('books.addToShelf')),
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 17,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          context.s('books.onShelf'),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: onTap,
                    child: Text(context.s(openLabelKey)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small cover thumbnail: uses the shipped cover image when present, otherwise
/// a deterministic title-based gradient placeholder.
class _BookCover extends StatelessWidget {
  const _BookCover({
    required this.book,
    required this.repoRoot,
    required this.theme,
  });

  final BookRoot book;
  final String repoRoot;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final coverPath = book.coverPath;
    final Widget child;
    if (coverPath != null) {
      child = buildRepoImage(
        coverPath,
        baseDir: repoRoot,
        fit: BoxFit.cover,
        maxWidth: 160,
      );
    } else {
      final title = book.title.trim();
      final seed = title.runes.fold<int>(
        0,
        (acc, rune) => (acc * 31 + rune) & 0x7fffffff,
      );
      final color = HSLColor.fromAHSL(
        1,
        (seed % 360).toDouble(),
        0.35,
        theme.brightness == Brightness.dark ? 0.35 : 0.6,
      ).toColor();
      final initial = title.isEmpty
          ? '?'
          : String.fromCharCode(title.runes.first).toUpperCase();
      child = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color, Color.lerp(color, Colors.black, 0.25)!],
          ),
        ),
        child: Center(
          child: Text(
            initial,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(width: 42, height: 56, child: child),
    );
  }
}
