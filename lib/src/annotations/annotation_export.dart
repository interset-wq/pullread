import 'dart:convert';

import 'annotation.dart';
import 'annotation_store.dart';

/// 批注导出：Markdown（便于贴进笔记/分享）与带 schema 版本的 JSON（备份）。
String annotationExportMarkdown(
  Iterable<Annotation> annotations, {
  String? title,
  DateTime? exportedAt,
}) {
  final list = annotations.toList();
  final heading = (title == null || title.trim().isEmpty)
      ? 'PullRead 批注'
      : 'PullRead 批注 · ${title.trim()}';
  final when = _formatDate(exportedAt ?? DateTime.now());
  final buffer = StringBuffer()
    ..writeln('# $heading')
    ..writeln()
    ..writeln('_导出于 $when · ${list.length} 条批注_');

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
        ..writeln('**批注：** ${annotation.note.trim()}')
        ..writeln();
    }
    buffer.writeln(
      '— ${_colorLabel(annotation.color)} · '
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

String _colorLabel(AnnotationColor color) => switch (color) {
  AnnotationColor.yellow => '黄色高亮',
  AnnotationColor.green => '绿色高亮',
  AnnotationColor.blue => '蓝色高亮',
  AnnotationColor.pink => '粉色高亮',
};

String _formatDate(DateTime time) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}
