import 'package:material_ui/material_ui.dart';

import '../../books/book.dart';
import '../../i18n/app_strings.dart';
import 'book_cover.dart';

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
                  BookCover(
                    title: book.title,
                    repoRoot: repoRoot,
                    coverPath: book.coverPath,
                    author: book.author,
                    width: 42,
                    height: 56,
                    borderRadius: 8,
                    showShadow: false,
                  ),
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
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 4,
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
