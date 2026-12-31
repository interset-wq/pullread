import 'package:material_ui/material_ui.dart';

import '../notes/note_scanner.dart';
import 'reader/web_reader_page.dart';

/// 笔记阅读页：路由到离线 WebView 阅读器（Markdown / `.ipynb`）。
///
/// 页面壳同时是渲染引擎的路由点：所有阅读场景统一走 [WebReaderPage]
/// （离线打包的 markdown-it + KaTeX + Mermaid 前端）。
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

  @override
  Widget build(BuildContext context) {
    return WebReaderPage(
      note: note,
      repoRoot: repoRoot,
      initialFindQuery: initialFindQuery,
      initialFraction: initialFraction,
      initialAnnotationId: initialAnnotationId,
    );
  }
}
