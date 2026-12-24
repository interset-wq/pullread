import 'dart:io';

import 'package:flutter/material.dart';

import '../notes/note_scanner.dart';
import 'reader/reader_pane.dart';
import 'reader/web_reader_page.dart';

/// 笔记阅读页：Markdown 渲染 + 代码高亮 + 相对路径图片。
/// 移动端优先：舒适边距、字号调节、顶栏菜单。
///
/// 页面壳同时是渲染引擎的路由点：默认走 [WebReaderPage]（离线 WebView
/// 前端）。非移动端测试宿主没有 WebView 实现时暂留 [ReaderPane] 回退，
/// 该回退不提供设置入口，随原生渲染器删除一并移除。
class MarkdownViewerPage extends StatelessWidget {
  const MarkdownViewerPage({
    required this.note,
    required this.repoRoot,
    this.initialFindQuery,
    this.initialFraction,
    this.initialAnnotationId,
    super.key,
  });

  final NoteFile note;
  final String repoRoot;

  /// 从正文搜索结果进入时携带的检索词：加载完成后自动打开查找条并
  /// 定位到第一处命中（否则用户得自己再滚到命中位置）。
  final String? initialFindQuery;

  /// 从书签进入时携带的全篇滚动比例（0~1）：加载后直接落到该位置，
  /// 优先级低于 [initialFindQuery]。与续读恢复互斥。
  final double? initialFraction;

  /// 从全局批注页进入时携带的批注 id：WebView 渲染并定位高亮。
  final String? initialAnnotationId;

  /// 当前场景是否使用网页渲染：移动端始终使用离线 WebView 前端（含
  /// `.ipynb`）；仅非移动端测试宿主暂走原生回退。
  bool get _useWebReader {
    if (!note.isMarkdown) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  @override
  Widget build(BuildContext context) {
    if (_useWebReader) {
      return WebReaderPage(
        note: note,
        repoRoot: repoRoot,
        initialFindQuery: initialFindQuery,
        initialFraction: initialFraction,
        initialAnnotationId: initialAnnotationId,
      );
    }
    return ReaderPane(
      note: note,
      repoRoot: repoRoot,
      initialFindQuery: initialFindQuery,
      initialFraction: initialFraction,
    );
  }
}
