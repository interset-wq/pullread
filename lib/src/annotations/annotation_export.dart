import 'dart:convert';

import '../i18n/app_strings.dart';
import 'annotation.dart';
import 'annotation_store.dart';

/// 批注导出：Markdown（便于贴进笔记/分享）与带 schema 版本的 JSON（备份）。
String annotationExportMarkdown(
  Iterable<Annotation> annotations, {
  String? title,
  DateTime? exportedAt,
  AppStrings strings = AppStrings.en,
}) {
  final list = annotations.toList();
  final heading = (title == null || title.trim().isEmpty)
      ? strings('annotationExport.docTitle')
      : strings('annotationExport.docTitleWith', args: {'title': title.trim()});
  final when = _formatDate(exportedAt ?? DateTime.now());
  final exportedLine = list.length == 1
      ? strings('annotationExport.exportedLineOne', args: {'when': when})
      : strings(
          'annotationExport.exportedLine',
          args: {'when': when, 'count': list.length},
        );
  final buffer = StringBuffer()
    ..writeln('# $heading')
    ..writeln()
    ..writeln(exportedLine);

  String? currentPath;
  for (final annotation in list) {
    if (annotation.relativePath != currentPath) {
      currentPath = annotation.relativePath;
      buffer
        ..writeln()
        ..writeln('## `$currentPath`');
    }
    buffer.writeln();
    if (annotation.heading != null && annotation.heading!.isNotEmpty) {
      buffer.writeln('### ${annotation.heading}');
      buffer.writeln();
    }
    final quoteLines = annotation.quote
        .split('\n')
        .map((line) => '> $line')
        .join('\n');
    buffer
      ..writeln(quoteLines)
      ..writeln();
    if (annotation.note.trim().isNotEmpty) {
      buffer
        ..writeln(
          strings(
            'annotationExport.notePrefix',
            args: {'note': annotation.note.trim()},
          ),
        )
        ..writeln();
    }
    buffer.writeln(
      '— ${_colorLabel(annotation.color, strings)} · '
      '${_formatDate(annotation.createdAt)}',
    );
  }
  return '${buffer.toString().trimRight()}\n';
}

/// 导出 JSON：包含 schema 版本与导出时间，条目字段与本地存储一致。
String annotationExportJson(
  Iterable<Annotation> annotations, {
  String? source,
  DateTime? exportedAt,
}) {
  final payload = <String, Object?>{
    'version': AnnotationStore.schemaVersion,
    'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
    if (source != null && source.isNotEmpty) 'source': source,
    'annotations': [for (final a in annotations) a.toJson()],
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

String _colorLabel(AnnotationColor color, AppStrings strings) =>
    switch (color) {
      AnnotationColor.yellow => strings('annotationExport.highlight.yellow'),
      AnnotationColor.green => strings('annotationExport.highlight.green'),
      AnnotationColor.blue => strings('annotationExport.highlight.blue'),
      AnnotationColor.pink => strings('annotationExport.highlight.pink'),
    };

String _formatDate(DateTime time) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}
