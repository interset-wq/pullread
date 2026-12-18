part of 'home_page.dart';

enum _HomeTab { repos, locals }

/// 「继续阅读」候选：最近阅读条目 + 进度信息。
class _ContinueTarget {
  const _ContinueTarget({
    required this.entry,
    required this.fraction,
    this.headingIndex,
    this.remainingMinutes,
  });

  final HomeRecentEntry entry;
  final double fraction;
  final int? headingIndex;
  final int? remainingMinutes;
}

/// 仓库内热门目录（来自 note_index 的真实扫描计数）。
class _HotDirectory {
  const _HotDirectory({
    required this.name,
    required this.count,
    required this.recentFile,
  });

  final String name;
  final int count;
  final String recentFile;
}

/// 跨来源文件列表页（收藏）。
class _FileListPage extends StatelessWidget {
  const _FileListPage({
    required this.title,
    required this.emptyText,
    required this.entries,
    required this.onOpen,
  });

  final String title;
  final String emptyText;
  final List<HomeRecentEntry> entries;
  final void Function(HomeRecentEntry entry) onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    return Scaffold(
      backgroundColor: tokens.paper,
      appBar: AppBar(
        backgroundColor: tokens.paper,
        surfaceTintColor: Colors.transparent,
        // 与主 header 一致：滚动后 3dp 阴影，明确浮在内容之上
        scrolledUnderElevation: 3,
        elevation: 0,
        iconTheme: IconThemeData(color: tokens.icon),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: tokens.title,
          ),
        ),
      ),
      body: entries.isEmpty
          ? Center(
              child: Text(
                emptyText,
                style: TextStyle(fontSize: 13.5, color: tokens.meta),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                return HomeRecentRow(
                  title: entry.fileName,
                  repo: entry.isLocal
                      ? '本地 · ${entry.repoName}'
                      : entry.repoName,
                  onTap: () => onOpen(entry),
                );
              },
            ),
    );
  }
}
