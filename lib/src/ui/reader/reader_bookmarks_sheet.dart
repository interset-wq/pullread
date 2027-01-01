import 'package:material_ui/material_ui.dart';

import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import 'adaptive_sheet.dart';

/// 构造并持久化一条文章书签；引擎各自负责提示与列表刷新。
///
/// [fraction] 为全篇滚动比例（自动夹取到 0..1）；标题优先取当前所在
/// 章节标题 [headingText]，否则回退到 [fallbackTitle]（通常为文件名）。
Bookmark createNoteBookmark({
  required String repoRoot,
  required String relativePath,
  required double fraction,
  required String fallbackTitle,
  String? headingText,
  int? headingIndex,
  String? excerpt,
}) {
  final bookmark = Bookmark(
    relativePath: relativePath,
    fraction: fraction.clamp(0.0, 1.0),
    title: headingText ?? fallbackTitle,
    headingIndex: headingIndex,
    excerpt: excerpt == null || excerpt.trim().isEmpty ? null : excerpt.trim(),
    createdAt: DateTime.now(),
  );
  RepoMeta.addBookmark(repoRoot, bookmark);
  return bookmark;
}

/// 文章书签列表表单：两套渲染引擎（WebView / 原生）共用的书签入口。
///
/// 删除书签实时写回 [RepoMeta] 并原地刷新列表，删空后自动收起；
/// 点选书签通过 [onGo] 回调交给引擎各自执行跳转。
Future<void> showNoteBookmarksSheet(
  BuildContext context, {
  required String repoRoot,
  required String noteRelativePath,
  required ValueChanged<Bookmark> onGo,
}) async {
  List<Bookmark> list = [
    for (final b in RepoMeta.readBookmarks(repoRoot))
      if (b.relativePath == noteRelativePath) b,
  ];
  if (list.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('reader.noBookmarksHint')),
        duration: const Duration(seconds: 2),
      ),
    );
    return;
  }
  await showAdaptiveReaderSheet<void>(
    context: context,
    showDragHandle: true,
    maxWidth: 520,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final bookmark in list)
              ListTile(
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
                      '${(bookmark.fraction * 100).round()}% · '
                      '${_formatBookmarkTime(bookmark.createdAt)}',
                    ),
                  ],
                ),
                trailing: IconButton(
                  tooltip: context.s('reader.deleteBookmark'),
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () {
                    RepoMeta.removeBookmark(repoRoot, bookmark);
                    final fresh = [
                      for (final b in RepoMeta.readBookmarks(repoRoot))
                        if (b.relativePath == noteRelativePath) b,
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
              ),
          ],
        ),
      ),
    ),
  );
}

/// 书签创建时间的展示格式（今天显示时分，跨天显示日期）。
String _formatBookmarkTime(DateTime time) {
  final now = DateTime.now();
  final sameDay =
      time.year == now.year && time.month == now.month && time.day == now.day;
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  if (sameDay) return '$hh:$mm';
  return '${time.month}/${time.day} $hh:$mm';
}
