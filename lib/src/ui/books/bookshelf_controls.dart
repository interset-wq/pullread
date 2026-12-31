import 'package:material_ui/material_ui.dart';

import '../../books/book.dart';
import '../../books/book_shelf.dart';
import '../../i18n/app_strings.dart';
import '../home_feed.dart';

/// Stable filter key for a shelf book's format.
String shelfFormatKey(ShelfBook book) =>
    book.format?.name ?? BookFormat.inferred.name;

/// In-shelf search field.
class ShelfSearchField extends StatelessWidget {
  const ShelfSearchField({
    required this.controller,
    required this.query,
    required this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: tokens.border),
    );
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onChanged: (value) => onChanged(value.trim()),
      decoration: InputDecoration(
        hintText: context.s('books.shelfSearchHint'),
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: query.isEmpty
            ? null
            : IconButton(
                tooltip: context.s('books.clearSearch'),
                icon: const Icon(Icons.clear, size: 18),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        isDense: true,
        filled: true,
        fillColor: tokens.card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: tokens.green, width: 1.4),
        ),
      ),
    );
  }
}

/// Horizontal status/repository/format filter row with a pinned clear action.
class ShelfFilterBar extends StatelessWidget {
  const ShelfFilterBar({
    required this.shelf,
    required this.statusFilter,
    required this.repoFilter,
    required this.formatFilter,
    required this.hasActiveFilters,
    required this.onStatusChanged,
    required this.onRepoChanged,
    required this.onFormatChanged,
    required this.onClear,
    super.key,
  });

  final List<ShelfBook> shelf;
  final String statusFilter;
  final String repoFilter;
  final String formatFilter;
  final bool hasActiveFilters;
  final ValueChanged<String> onStatusChanged;
  final ValueChanged<String> onRepoChanged;
  final ValueChanged<String> onFormatChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final statusValue = switch (statusFilter) {
      'reading' => context.s('books.statusReading'),
      'unread' => context.s('books.statusUnread'),
      'finished' => context.s('books.statusFinished'),
      _ => context.s('books.filterAll'),
    };
    final repoName = repoFilter == 'all'
        ? context.s('books.filterAll')
        : shelf
              .firstWhere(
                (book) => book.repoRoot == repoFilter,
                orElse: () => shelf.first,
              )
              .repoName;
    final formats = <String, String>{};
    for (final book in shelf) {
      formats.putIfAbsent(
        shelfFormatKey(book),
        () => book.format?.label ?? context.s('books.formatBook'),
      );
    }
    final formatValue = formatFilter == 'all'
        ? context.s('books.filterAll')
        : formats[formatFilter] ?? context.s('books.filterAll');
    final repoOptions = <String, String>{'all': context.s('books.filterAll')};
    for (final book in shelf) {
      repoOptions.putIfAbsent(book.repoRoot, () => book.repoName);
    }
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterMenu(
                  label: context.s('books.filterStatus'),
                  valueLabel: statusValue,
                  value: statusFilter,
                  options: [
                    ('all', context.s('books.filterAll')),
                    ('reading', context.s('books.statusReading')),
                    ('unread', context.s('books.statusUnread')),
                    ('finished', context.s('books.statusFinished')),
                  ],
                  onSelected: onStatusChanged,
                  tokens: tokens,
                ),
                const SizedBox(width: 8),
                _FilterMenu(
                  label: context.s('books.filterRepo'),
                  valueLabel: repoName,
                  value: repoFilter,
                  options: repoOptions.entries
                      .map((entry) => (entry.key, entry.value))
                      .toList(),
                  onSelected: onRepoChanged,
                  tokens: tokens,
                ),
                const SizedBox(width: 8),
                _FilterMenu(
                  label: context.s('books.filterFormat'),
                  valueLabel: formatValue,
                  value: formatFilter,
                  options: [
                    ('all', context.s('books.filterAll')),
                    ...formats.entries.map((entry) => (entry.key, entry.value)),
                  ],
                  onSelected: onFormatChanged,
                  tokens: tokens,
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
        if (hasActiveFilters)
          IconButton(
            tooltip: context.s('books.clearFilters'),
            icon: const Icon(Icons.filter_alt_off_outlined, size: 20),
            color: tokens.green,
            onPressed: onClear,
          ),
      ],
    );
  }
}

class _FilterMenu extends StatelessWidget {
  const _FilterMenu({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.options,
    required this.onSelected,
    required this.tokens,
  });

  final String label;
  final String valueLabel;
  final String value;
  final List<(String, String)> options;
  final ValueChanged<String> onSelected;
  final HomeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: label,
      initialValue: value,
      onSelected: onSelected,
      itemBuilder: (menuContext) => [
        for (final option in options)
          PopupMenuItem<String>(
            value: option.$1,
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: option.$1 == value
                      ? Icon(
                          Icons.check,
                          size: 18,
                          color: Theme.of(menuContext).colorScheme.primary,
                        )
                      : null,
                ),
                Expanded(child: Text(option.$2)),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: tokens.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: value == 'all' ? tokens.border : tokens.green,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: Text(
                context.s(
                  'books.filterValue',
                  args: {'label': label, 'value': valueLabel},
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: value == 'all'
                      ? FontWeight.w400
                      : FontWeight.w600,
                  color: value == 'all' ? tokens.secondary : tokens.green,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down, size: 18, color: tokens.meta),
          ],
        ),
      ),
    );
  }
}

/// Shown when search/filter controls match no shelf books.
class ShelfNoMatchCard extends StatelessWidget {
  const ShelfNoMatchCard({required this.onClear, super.key});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded, size: 32, color: tokens.meta),
          const SizedBox(height: 8),
          Text(
            context.s('books.filterNoMatchTitle'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: tokens.title,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.s('books.filterNoMatchHint'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: tokens.meta),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: onClear,
            child: Text(context.s('books.clearFilters')),
          ),
        ],
      ),
    );
  }
}

/// Empty bookshelf state pointing users to creation and detected books.
class ShelfEmptyState extends StatelessWidget {
  const ShelfEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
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
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Error state with a retry action.
class ShelfErrorState extends StatelessWidget {
  const ShelfErrorState({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 40, color: tokens.meta),
            const SizedBox(height: 10),
            Text(context.s('books.loadFailed')),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(context.s('startup.retry')),
            ),
          ],
        ),
      ),
    );
  }
}
