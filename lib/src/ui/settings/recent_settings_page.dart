import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../local/local_folder_service.dart';
import '../../notes/note_scanner.dart';
import '../../theme/app_prefs.dart';
import '../home_feed.dart';
import '../open_note.dart';
import 'settings_components.dart';

/// 设置 → 最近阅读：跨 Git 仓库与本地文件夹汇总最近打开的文章。
///
/// 一次性读取各来源的 `recents.json` 并过滤已删除文件（只做目录列举与
/// 单文件 stat，不做递归扫描），不阻塞首页首屏。
class RecentSettingsPage extends StatefulWidget {
  const RecentSettingsPage({required this.prefs, this.focus, super.key});

  final AppPrefs prefs;

  /// 从设置搜索进入时要滚动到的锚点 id。
  final String? focus;

  @override
  State<RecentSettingsPage> createState() => _RecentSettingsPageState();
}

class _RecentSettingsPageState extends State<RecentSettingsPage> {
  static const int _loadLimit = 50;

  List<HomeRecentEntry>? _entries;
  late double _limit;

  AppPrefs get _prefs => widget.prefs;

  @override
  void initState() {
    super.initState();
    _limit = _prefs.recentsLimit.toDouble();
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
      entries = collectHomeRecentEntries(repos, locals, limit: _loadLimit);
    } on Object {
      entries = const [];
    }
    if (!mounted) return;
    setState(() => _entries = entries);
  }

  Future<void> _reset() async {
    await _prefs.setRecentsLimit(5);
    if (!mounted) return;
    setState(() => _limit = 5);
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

  String _sourceLabel(HomeRecentEntry entry) =>
      entry.isLocal ? '本地 · ${entry.repoName}' : entry.repoName;

  String _subtitle(HomeRecentEntry entry) {
    final dir = p.posix.dirname(entry.relativePath);
    final time = homeRecentTimeLabel(entry.at);
    return [
      _sourceLabel(entry),
      if (dir != '.') dir,
      if (time.isNotEmpty) time,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _prefs,
      builder: (context, _) {
        final entries = _entries;
        final visible = entries == null
            ? const <HomeRecentEntry>[]
            : entries.take(_limit.round()).toList();
        return SettingsSubpage(
          title: '最近阅读',
          focus: widget.focus,
          onReset: _reset,
          children: [
            SettingsSection(
              title: '显示',
              children: [
                SettingsSliderTile(
                  anchor: 'recentsLimit',
                  icon: Icons.history,
                  title: '最近阅读条数',
                  subtitle: '最近阅读页最多显示',
                  valueLabel: '${_limit.round()} 条',
                  value: _limit,
                  min: 1,
                  max: 20,
                  divisions: 19,
                  onChanged: (v) => setState(() => _limit = v),
                  onChangeEnd: (v) =>
                      unawaited(_prefs.setRecentsLimit(v.round())),
                ),
              ],
            ),
            SettingsSection(
              title: '最近打开',
              help: '跨 Git 仓库与本地文件夹按最近打开时间汇总；已删除或改名的文件会自动忽略。',
              children: entries == null
                  ? [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          '正在读取…',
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
                          '还没有阅读记录',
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
                            _subtitle(entry),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right, size: 20),
                          onTap: () => _open(entry),
                        ),
                    ],
            ),
          ],
        );
      },
    );
  }
}
