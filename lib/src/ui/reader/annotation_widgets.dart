import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../annotations/annotation.dart';
import '../../annotations/annotation_store.dart';
import '../../i18n/app_strings.dart';
import 'adaptive_sheet.dart';
import 'annotation_export_sheet.dart';

Color annotationSwatch(AnnotationColor color) => switch (color) {
  AnnotationColor.yellow => const Color(0xFFFFD54F),
  AnnotationColor.green => const Color(0xFF66BB6A),
  AnnotationColor.blue => const Color(0xFF42A5F5),
  AnnotationColor.pink => const Color(0xFFF48FB1),
};

String annotationColorLabel(AnnotationColor color, AppStrings strings) =>
    switch (color) {
      AnnotationColor.yellow => strings('annotation.color.yellow'),
      AnnotationColor.green => strings('annotation.color.green'),
      AnnotationColor.blue => strings('annotation.color.blue'),
      AnnotationColor.pink => strings('annotation.color.pink'),
    };

String annotationTimeLabel(DateTime time) {
  final now = DateTime.now();
  final sameDay =
      time.year == now.year && time.month == now.month && time.day == now.day;
  String two(int v) => v.toString().padLeft(2, '0');
  if (sameDay) return '${two(time.hour)}:${two(time.minute)}';
  return '${time.year}-${two(time.month)}-${two(time.day)}';
}

/// 批注编辑结果：笔记文本 + 颜色。
typedef AnnotationEditResult = ({String note, AnnotationColor color});

/// 新批注 / 编辑批注面板：引文预览、笔记输入与颜色选择。
Future<AnnotationEditResult?> showAnnotationEditorSheet(
  BuildContext context, {
  required String quote,
  String initialNote = '',
  AnnotationColor initialColor = AnnotationColor.yellow,
  String? title,
}) {
  final resolvedTitle = title ?? context.strings('reader.addAnnotation');
  return showAdaptiveReaderSheet<AnnotationEditResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AnnotationEditorSheet(
      quote: quote,
      initialNote: initialNote,
      initialColor: initialColor,
      title: resolvedTitle,
    ),
  );
}

class _AnnotationEditorSheet extends StatefulWidget {
  const _AnnotationEditorSheet({
    required this.quote,
    required this.initialNote,
    required this.initialColor,
    required this.title,
  });

  final String quote;
  final String initialNote;
  final AnnotationColor initialColor;
  final String title;

  @override
  State<_AnnotationEditorSheet> createState() => _AnnotationEditorSheetState();
}

class _AnnotationEditorSheetState extends State<_AnnotationEditorSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialNote,
  );
  late AnnotationColor _color = widget.initialColor;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
              border: Border(
                left: BorderSide(color: annotationSwatch(_color), width: 3),
              ),
            ),
            child: Text(
              widget.quote,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: strings('annotation.noteLabel'),
              hintText: strings('annotation.noteHint'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                strings('annotation.color'),
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(width: 10),
              for (final color in AnnotationColor.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Semantics(
                    label: strings(
                      'annotation.highlightColorLabel',
                      args: {'color': annotationColorLabel(color, strings)},
                    ),
                    selected: _color == color,
                    button: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _color = color),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: annotationSwatch(color),
                          border: Border.all(
                            color: _color == color
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.outlineVariant,
                            width: _color == color ? 2.5 : 1,
                          ),
                        ),
                        child: _color == color
                            ? Icon(
                                Icons.check,
                                size: 18,
                                color: theme.colorScheme.onSurface,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(strings('common.cancel')),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => Navigator.pop<AnnotationEditResult>(context, (
                  note: _controller.text.trim(),
                  color: _color,
                )),
                child: Text(strings('common.save')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum AnnotationDetailAction { copy, edit, delete }

/// 点击正文高亮后的详情面板：展示引文/笔记并提供复制、编辑、删除。
Future<AnnotationDetailAction?> showAnnotationDetailSheet(
  BuildContext context, {
  required Annotation annotation,
}) {
  return showAdaptiveReaderSheet<AnnotationDetailAction>(
    context: context,
    showDragHandle: true,
    maxWidth: 480,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final strings = sheetContext.strings;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: annotationSwatch(annotation.color),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings(
                        'annotation.detailTitle',
                        args: {
                          'color': annotationColorLabel(
                            annotation.color,
                            strings,
                          ),
                        },
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    annotationTimeLabel(annotation.createdAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (annotation.heading != null &&
                  annotation.heading!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  annotation.heading!,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  annotation.quote,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                ),
              ),
              if (annotation.note.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                SelectableText(
                  annotation.note.trim(),
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(
                      sheetContext,
                      AnnotationDetailAction.copy,
                    ),
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: Text(strings('common.copy')),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(
                      sheetContext,
                      AnnotationDetailAction.edit,
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(strings('reader.edit')),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => Navigator.pop(
                      sheetContext,
                      AnnotationDetailAction.delete,
                    ),
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                    label: Text(
                      strings('common.delete'),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 本文批注列表：定位、编辑、删除、导出。列表操作同步更新 [onChanged]。
Future<void> showNoteAnnotationsSheet(
  BuildContext context, {
  required String repoRoot,
  required String noteRelativePath,
  required ValueChanged<Annotation> onGo,
  VoidCallback? onChanged,
}) async {
  var list = AnnotationStore.readForPath(repoRoot, noteRelativePath);
  await showAdaptiveReaderSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final theme = Theme.of(sheetContext);
          final strings = sheetContext.strings;
          void refresh() {
            list = AnnotationStore.readForPath(repoRoot, noteRelativePath);
            setSheetState(() {});
            onChanged?.call();
          }

          Future<void> edit(Annotation annotation) async {
            final result = await showAnnotationEditorSheet(
              sheetContext,
              quote: annotation.quote,
              initialNote: annotation.note,
              initialColor: annotation.color,
              title: strings('reader.editAnnotation'),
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
                title: Text(strings('reader.deleteAnnotationTitle')),
                content: Text(strings('reader.deleteAnnotationBody')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(strings('common.cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(strings('common.delete')),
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
                            strings(
                              'annotation.noteSheetTitle',
                              args: {'count': list.length},
                            ),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: strings('reader.exportAnnotations'),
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
                                strings('reader.annotationEmptyHint'),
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
                                      tooltip: strings('reader.editAnnotation'),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 20,
                                      ),
                                      onPressed: () => edit(annotation),
                                    ),
                                    IconButton(
                                      tooltip: strings(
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

enum TranslateAction { copy, browser }

/// 翻译钩子：展示摘录，用户选择复制或交给浏览器翻译。
Future<TranslateAction?> showTranslateSelectionSheet(
  BuildContext context, {
  required String quote,
}) {
  return showAdaptiveReaderSheet<TranslateAction>(
    context: context,
    showDragHandle: true,
    maxWidth: 480,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final strings = sheetContext.strings;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings('translate.title'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  quote,
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: quote));
                  if (sheetContext.mounted) {
                    Navigator.pop(sheetContext, TranslateAction.copy);
                  }
                },
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: Text(strings('translate.copyExcerpt')),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, TranslateAction.browser),
                icon: const Icon(Icons.translate, size: 18),
                label: Text(strings('translate.openBrowser')),
              ),
            ],
          ),
        ),
      );
    },
  );
}
