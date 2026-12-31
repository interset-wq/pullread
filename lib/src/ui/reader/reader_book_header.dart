import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';

/// Persistent book reader header: book title, current chapter, chapter
/// position (`x/y`) and overall percentage read.
class ReaderBookHeader extends StatelessWidget {
  const ReaderBookHeader({
    required this.bookTitle,
    required this.chapterTitle,
    required this.currentIndex,
    required this.pageCount,
    required this.overallProgress,
    super.key,
  });

  final String bookTitle;
  final String chapterTitle;

  /// Zero-based current page index.
  final int currentIndex;
  final int pageCount;

  /// Overall book progress in `0..1`.
  final double overallProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safeTotal = pageCount < 1 ? 1 : pageCount;
    final current = (currentIndex < 0 ? 0 : currentIndex).clamp(
      0,
      safeTotal - 1,
    );
    final percent = (overallProgress.clamp(0.0, 1.0) * 100).round();
    final book = bookTitle.trim();
    final chapter = chapterTitle.trim();
    final semantics = context.s(
      'reader.bookHeaderSemantics',
      args: {
        'book': book,
        'chapter': chapter,
        'current': current + 1,
        'total': safeTotal,
        'percent': percent,
      },
    );
    return Semantics(
      label: semantics,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            book.isEmpty ? chapter : book,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            [
              if (chapter.isNotEmpty) chapter,
              '${current + 1}/$safeTotal',
              '$percent%',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
