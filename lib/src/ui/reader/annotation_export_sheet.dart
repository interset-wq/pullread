import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../annotations/annotation.dart';
import '../../annotations/annotation_export.dart';

/// 批注导出面板：复制/分享 Markdown 或带 schema 版本的 JSON。
Future<void> showAnnotationExportSheet(
  BuildContext context, {
  required List<Annotation> annotations,
  String? title,
  String? source,
}) async {
  if (annotations.isEmpty) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('还没有可导出的批注')));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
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
          messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
        }
      }

      Future<void> copyText(String content, String done) async {
        final messenger = ScaffoldMessenger.of(sheetContext);
        Navigator.pop(sheetContext);
        await Clipboard.setData(ClipboardData(text: content));
        messenger.showSnackBar(SnackBar(content: Text(done)));
      }

      final markdown = annotationExportMarkdown(annotations, title: title);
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
                  '导出批注 · ${annotations.length} 条',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: const Text('复制为 Markdown'),
                subtitle: const Text('引用原文与笔记，适合贴进任何笔记软件'),
                onTap: () => copyText(markdown, '已复制批注 Markdown'),
              ),
              ListTile(
                leading: const Icon(Icons.data_object),
                title: const Text('复制为 JSON'),
                subtitle: const Text('保留锚点与颜色，适合备份或迁移'),
                onTap: () => copyText(json, '已复制批注 JSON'),
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('分享 Markdown 文件'),
                onTap: () => shareText(
                  content: markdown,
                  extension: '.md',
                  mime: 'text/markdown',
                  label: 'PullRead 批注',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: const Text('分享 JSON 备份'),
                onTap: () => shareText(
                  content: json,
                  extension: '.json',
                  mime: 'application/json',
                  label: 'PullRead 批注备份',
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
