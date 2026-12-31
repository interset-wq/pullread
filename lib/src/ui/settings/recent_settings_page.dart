import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../i18n/app_strings.dart';
import '../../local/local_folder_service.dart';
import '../../local/loose_file_service.dart';
import '../../git/repo_meta.dart';
import '../../notes/note_scanner.dart';
import '../home_feed.dart';
import '../open_note.dart';
import 'settings_components.dart';

/// 设置 → 最近阅读：跨 Git 仓库与本地文件夹汇总最近打开的文章。
///
/// 一次性读取各来源的 `recents.json` 并过滤已删除文件（只做目录列举与
/// 单文件 stat，不做递归扫描），不阻塞首页首屏。
class RecentSettingsPage extends StatefulWidget {
  const RecentSettingsPage({this.focus, super.key});

  /// 从设置搜索进入时要滚动到的锚点 id。
  final String? focus;

  @override
  State<RecentSettingsPage> createState() => _RecentSettingsPageState();
}

class _RecentSettingsPageState extends State<RecentSettingsPage> {
  List<HomeRecentEntry>? _entries;

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    var entries = <HomeRecentEntry>[];
    try {
      final docs = await getApplicationDocumentsDirectory();
      final reposRoot = Directory(p.join(docs.path, 'repos'));
      final repos = <Directory>[];
      if (reposRoot.existsSync()) {
        for (final entity in reposRoot.listSync(followLinks: false)) {
          if (entity is! Directory) continue;
          if (Directory(p.join(entity.path, '.git')).existsSync()) {
            repos.add(entity);
          }
        }
      }
      final locals = <Directory>[];
      for (final folder in await LocalFolderService.listFolders()) {
        try {
          locals.add(await LocalFolderService.mirrorDir(folder.name));
        } on Object {
          // 单个镜像不可用不影响其他来源
        }
      }
      try {
        locals.add(await openedFilesDir());
      } on Object {
        // Opened-files folder unavailable; keep the other sources.
      }
      entries = collectHomeRecentEntries(
        repos,
        locals,
        limit: RepoMeta.recentsCapacity,
      );
    } on Object {
      entries = const [];
    }
    if (!mounted) return;
    setState(() => _entries = entries);
  }

  Future<void> _open(HomeRecentEntry entry) async {
    final file = File(
      p.joinAll([entry.source.path, ...entry.relativePath.split('/')]),
    );
    if (!file.existsSync()) {
      await _loadEntries();
      return;
    }
    final stat = file.statSync();
    await openNoteFile(
      context,
      repoRoot: entry.source.path,
      note: NoteFile(
        relativePath: entry.relativePath,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
    if (mounted) await _loadEntries();
  }

  String _sourceLabel(BuildContext context, HomeRecentEntry entry) =>
      entry.isLocal
      ? context.s(
          'settings.recent.localSource',
          args: {
            'name': openedFilesDisplayName(entry.repoName, context.strings),
          },
        )
      : entry.repoName;

  String _subtitle(BuildContext context, HomeRecentEntry entry) {
    final dir = p.posix.dirname(entry.relativePath);
    final time = homeRecentTimeLabel(entry.at, context.strings);
    return [
      _sourceLabel(context, entry),
      if (dir != '.') dir,
      if (time.isNotEmpty) time,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final entries = _entries;
    final visible = entries ?? const <HomeRecentEntry>[];
    return SettingsSubpage(
      title: strings('settings.recent.title'),
      focus: widget.focus,
      children: [
        SettingsAnchor(
          id: 'recentsList',
          child: SettingsSection(
            title: strings('settings.recent.section'),
            help: strings(
              'settings.recent.help',
              args: {'capacity': RepoMeta.recentsCapacity},
            ),
            children: entries == null
                ? [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        strings('settings.recent.loading'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ]
                : visible.isEmpty
                ? [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        strings('settings.recent.empty'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ]
                : [
                    for (final entry in visible)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: SettingsIconTile(
                          icon: entry.isLocal
                              ? Icons.folder_open
                              : Icons.description_outlined,
                          size: 36,
                        ),
                        title: Text(
                          entry.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          _subtitle(context, entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => _open(entry),
                      ),
                  ],
          ),
        ),
      ],
    );
  }
}
