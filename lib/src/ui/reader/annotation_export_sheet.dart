import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../annotations/annotation.dart';
import '../../annotations/annotation_export.dart';
import '../../i18n/app_strings.dart';
import 'adaptive_sheet.dart';

/// 批注导出面板：复制/分享 Markdown 或带 schema 版本的 JSON。
Future<void> showAnnotationExportSheet(
  BuildContext context, {
  required List<Annotation> annotations,
  String? title,
  String? source,
}) async {
  final strings = context.strings;
  if (annotations.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings('annotationExport.empty'))));
    return;
  }
  await showAdaptiveReaderSheet<void>(
    context: context,
    showDragHandle: true,
    maxWidth: 520,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      Future<void> shareText({
        required String content,
        required String extension,
        required String mime,
        required String label,
      }) async {
        final messenger = ScaffoldMessenger.of(sheetContext);
        Navigator.pop(sheetContext);
        try {
          final dir = await getTemporaryDirectory();
          final stamp = DateTime.now().millisecondsSinceEpoch;
          final file = File(
            '${dir.path}${Platform.pathSeparator}'
            'pullread-annotations-$stamp$extension',
          );
          await file.writeAsString(content, flush: true);
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(file.path, mimeType: mime)],
              subject: label,
              text: label,
            ),
          );
        } on Object catch (e) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                strings('annotationExport.failed', args: {'error': e}),
              ),
            ),
          );
        }
      }

      Future<void> copyText(String content, String done) async {
        final messenger = ScaffoldMessenger.of(sheetContext);
        Navigator.pop(sheetContext);
        await Clipboard.setData(ClipboardData(text: content));
        messenger.showSnackBar(SnackBar(content: Text(done)));
      }

      final markdown = annotationExportMarkdown(
        annotations,
        title: title,
        strings: strings,
      );
      final json = annotationExportJson(annotations, source: source);
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  strings(
                    'annotationExport.titleCount',
                    args: {'count': annotations.length},
                  ),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: Text(strings('annotationExport.copyMarkdown')),
                subtitle: Text(
                  strings('annotationExport.copyMarkdownSubtitle'),
                ),
                onTap: () => copyText(
                  markdown,
                  strings('annotationExport.markdownCopied'),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.data_object),
                title: Text(strings('annotationExport.copyJson')),
                subtitle: Text(strings('annotationExport.copyJsonSubtitle')),
                onTap: () =>
                    copyText(json, strings('annotationExport.jsonCopied')),
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(strings('annotationExport.shareMarkdown')),
                onTap: () => shareText(
                  content: markdown,
                  extension: '.md',
                  mime: 'text/markdown',
                  label: strings('annotationExport.shareMarkdownLabel'),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: Text(strings('annotationExport.shareJson')),
                onTap: () => shareText(
                  content: json,
                  extension: '.json',
                  mime: 'application/json',
                  label: strings('annotationExport.shareJsonLabel'),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}
