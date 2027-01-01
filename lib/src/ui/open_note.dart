import 'package:material_ui/material_ui.dart';

import '../git/repo_meta.dart';
import '../notes/note_scanner.dart';
import 'artifact_viewer_page.dart';
import 'code_viewer.dart';
import 'image_gallery.dart';
import 'markdown_viewer.dart';
import 'standalone_preview_page.dart';

/// Builds the viewer widget for [note] without pushing a route.
///
/// Used by wide-screen master-detail layouts.
Widget buildNoteViewer({
  required String repoRoot,
  required NoteFile note,
  String? findQuery,
  double? initialFraction,
  String? initialAnnotationId,
  Key? key,
}) {
  if (note.isMarkdown) {
    return MarkdownViewerPage(
      key: key,
      note: note,
      repoRoot: repoRoot,
      initialFindQuery: findQuery,
      initialFraction: initialFraction,
      initialAnnotationId: initialAnnotationId,
    );
  }
  if (note.isStandalonePreview) {
    return StandalonePreviewPage(key: key, note: note, repoRoot: repoRoot);
  }
  if (note.isImage) {
    return ImageGalleryPage(
      key: key,
      sources: [note.absolutePath],
      baseDir: repoRoot,
    );
  }
  if (note.isBinaryArtifact) {
    return ArtifactViewerPage(key: key, note: note);
  }
  return CodeViewerPage(
    key: key,
    path: note.absolutePath,
    fileName: note.fileName + note.extension,
  );
}

/// 打开仓库/本地镜像里的一个文件：阅读页 / 图库 / 二进制资产 / 代码查看。
///
/// 打开即清除该文件的「新增/更新」标记并记录最近打开。返回的 Future 在
/// 目标页面退出后完成，调用方可据此刷新自己的列表。
Future<void> openNoteFile(
  BuildContext context, {
  required String repoRoot,
  required NoteFile note,
  String? findQuery,
  double? initialFraction,
  String? initialAnnotationId,
}) {
  RepoMeta.touchLastOpened(repoRoot, note.relativePath);
  RepoMeta.clearRecentChange(repoRoot, note.relativePath);
  if (note.isMarkdown) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MarkdownViewerPage(
          note: note,
          repoRoot: repoRoot,
          initialFindQuery: findQuery,
          initialFraction: initialFraction,
          initialAnnotationId: initialAnnotationId,
        ),
      ),
    );
  }
  if (note.isStandalonePreview) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => StandalonePreviewPage(note: note, repoRoot: repoRoot),
      ),
    );
  }
  if (note.isImage) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            ImageGalleryPage(sources: [note.absolutePath], baseDir: repoRoot),
      ),
    );
  }
  if (note.isBinaryArtifact) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => ArtifactViewerPage(note: note)),
    );
  }
  return Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => CodeViewerPage(
        path: note.absolutePath,
        fileName: note.fileName + note.extension,
      ),
    ),
  );
}
