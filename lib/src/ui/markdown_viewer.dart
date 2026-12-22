import 'dart:io';

import 'package:flutter/material.dart';

import '../notes/note_scanner.dart';
import '../theme/app_prefs.dart';
import 'reader/reader_pane.dart';
import 'reader/web_reader_page.dart';

/// 笔记阅读页：Markdown 渲染 + 代码高亮 + 相对路径图片。
/// 移动端优先：舒适边距、字号调节、顶栏菜单。
///
/// 页面壳同时是渲染引擎的路由点：默认走 [WebReaderPage]（离线 WebView
/// 前端），设置里切到原生或当前场景不支持网页渲染时回退 [ReaderPane]。
class MarkdownViewerPage extends StatelessWidget {
  const MarkdownViewerPage({
    required this.note,
    required this.repoRoot,
    this.initialFindQuery,
    this.initialFraction,
    this.initialAnnotationId,
    this.forceNative = false,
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

  /// 强制原生渲染：网页渲染页里的「原生渲染」入口用它对比两套渲染器。
  /// 不受设置项影响。
  final bool forceNative;

  /// 当前场景是否适合网页渲染：设置选中网页、非 notebook
  /// （图片走内存 store），且平台有 WebView 实现。
  bool get _useWebReader {
    if (forceNative) return false;
    if (!note.isMarkdown) return false;
    if (note.absolutePath.toLowerCase().endsWith('.ipynb')) return false;
    if (AppPrefs.instance?.readerEngine != AppPrefs.kReaderEngineWeb) {
      return false;
    }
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
