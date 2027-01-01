import 'package:material_ui/material_ui.dart';

import '../../annotations/annotation.dart';
import '../../annotations/annotation_store.dart';
import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import 'annotation_export_sheet.dart';
import 'adaptive_sheet.dart';
import 'annotation_widgets.dart';

/// Book-scoped bookmarks sheet: lists bookmarks across every chapter of the
/// current book and jumps back to the chosen chapter/location.
Future<void> showBookBookmarksSheet(
  BuildContext context, {
  required String repoRoot,
  required Set<String> chapterPaths,
  required Map<String, String> chapterTitles,
  required ValueChanged<Bookmark> onGo,
}) async {
  final strings = AppStrings.of(context);
  List<Bookmark> list = [
    for (final bookmark in RepoMeta.readBookmarks(repoRoot))
      if (chapterPaths.contains(bookmark.relativePath)) bookmark,
  ];
  if (list.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(strings.get('reader.noBookBookmarks')),
        duration: const Duration(seconds: 2),
      ),
    );
    return;
  }
  await showAdaptiveReaderSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.68,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
                  child: Text(
                    strings.get(
                      'reader.bookBookmarks',
                      args: {'count': list.length},
                    ),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final bookmark = list[index];
                      final chapter =
                          chapterTitles[bookmark.relativePath] ??
                          bookmark.relativePath.split('/').last;
                      return ListTile(
                        leading: const Icon(Icons.bookmark_outline),
                        title: Text(
                          bookmark.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (bookmark.excerpt != null &&
                                bookmark.excerpt!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  bookmark.excerpt!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            Text(
                              '$chapter · '
                              '${(bookmark.fraction * 100).round()}% · '
                              '${_formatTime(bookmark.createdAt)}',
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                        trailing: IconButton(
                          tooltip: strings.get('reader.deleteBookmark'),
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () {
                            RepoMeta.removeBookmark(repoRoot, bookmark);
                            final fresh = [
                              for (final item in RepoMeta.readBookmarks(
                                repoRoot,
                              ))
                                if (chapterPaths.contains(item.relativePath))
                                  item,
                            ];
                            setSheetState(() => list = fresh);
                            if (list.isEmpty && sheetContext.mounted) {
                              Navigator.pop(sheetContext);
                            }
                          },
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          onGo(bookmark);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Book-scoped annotations sheet: all highlights/notes in this book with
/// chapter labels, jump, edit, delete and export.
Future<void> showBookAnnotationsSheet(
  BuildContext context, {
  required String repoRoot,
  required Set<String> chapterPaths,
  required Map<String, String> chapterTitles,
  required ValueChanged<Annotation> onGo,
  VoidCallback? onChanged,
}) async {
  final strings = AppStrings.of(context);
  List<Annotation> current() => [
    for (final annotation in AnnotationStore.read(repoRoot))
      if (chapterPaths.contains(annotation.relativePath)) annotation,
  ];
  var list = current();
  await showAdaptiveReaderSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final theme = Theme.of(sheetContext);
          void refresh() {
            list = current();
            setSheetState(() {});
            onChanged?.call();
          }

          Future<void> edit(Annotation annotation) async {
            final result = await showAnnotationEditorSheet(
              sheetContext,
              quote: annotation.quote,
              initialNote: annotation.note,
              initialColor: annotation.color,
              title: strings.get('reader.editAnnotation'),
            );
            if (result == null) return;
            AnnotationStore.update(
              repoRoot,
              annotation.copyWith(
                note: result.note,
                color: result.color,
                updatedAt: DateTime.now(),
              ),
            );
            refresh();
          }

          Future<void> remove(Annotation annotation) async {
            final ok = await showDialog<bool>(
              context: sheetContext,
              builder: (dialogContext) => AlertDialog(
                title: Text(strings.get('reader.deleteAnnotationTitle')),
                content: Text(strings.get('reader.deleteAnnotationBody')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(strings.get('reader.cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(strings.get('reader.delete')),
                  ),
                ],
              ),
            );
            if (ok != true) return;
            AnnotationStore.remove(repoRoot, annotation.id);
            refresh();
          }

          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * 0.7,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.get(
                              'reader.bookAnnotationsTitle',
                              args: {'count': list.length},
                            ),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: strings.get('reader.exportAnnotations'),
                          icon: const Icon(Icons.ios_share_outlined),
                          onPressed: list.isEmpty
                              ? null
                              : () => showAnnotationExportSheet(
                                  sheetContext,
                                  annotations: list,
                                ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: list.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                strings.get('reader.annotationEmptyHint'),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            itemCount: list.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final annotation = list[index];
                              final chapter =
                                  chapterTitles[annotation.relativePath] ??
                                  annotation.relativePath.split('/').last;
                              return ListTile(
                                leading: Icon(
                                  Icons.format_quote,
                                  color: annotationSwatch(annotation.color),
                                ),
                                title: Text(
                                  annotation.quote,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (annotation.note.trim().isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          annotation.note.trim(),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        [
                                          chapter,
                                          if (annotation.heading != null &&
                                              annotation.heading!.isNotEmpty)
                                            annotation.heading!,
                                          annotationTimeLabel(
                                            annotation.createdAt,
                                          ),
                                        ].join(' · '),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: strings.get(
                                        'reader.editAnnotation',
                                      ),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 20,
                                      ),
                                      onPressed: () => edit(annotation),
                                    ),
                                    IconButton(
                                      tooltip: strings.get(
                                        'reader.deleteAnnotation',
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 20,
                                      ),
                                      onPressed: () => remove(annotation),
                                    ),
                                  ],
                                ),
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  onGo(annotation);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

String _formatTime(DateTime time) {
  final now = DateTime.now();
  final sameDay =
      time.year == now.year && time.month == now.month && time.day == now.day;
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  if (sameDay) return '$hh:$mm';
  return '${time.month}/${time.day} $hh:$mm';
}
