import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../backup/meta_backup.dart';
import '../../diagnostics/app_log.dart';
import '../../git/repo_meta.dart';
import '../../local/local_folder_service.dart';
import '../../local/mirror_state.dart';
import '../../theme/app_prefs.dart';
import '../../utils/dir_size.dart';
import '../storage_page.dart';
import 'diagnostics_page.dart';
import 'settings_components.dart';

class DataSettingsPage extends StatefulWidget {
  const DataSettingsPage({required this.prefs, this.focus, super.key});

  final AppPrefs prefs;

  /// 从设置搜索进入时要滚动到的锚点 id。
  final String? focus;

  @override
  State<DataSettingsPage> createState() => _DataSettingsPageState();
}

class _DataSettingsPageState extends State<DataSettingsPage> {
  String _docsRoot = '';
  String _reposRoot = '';
  String _localRoot = '';
  DateTime? _lastAutoBackupAt;
  bool _busy = false;
  int? _recentsCount;
  int? _starsCount;
  int? _pendingCount;
  int _conflictCount = 0;

  AppPrefs get _prefs => widget.prefs;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    var docsRoot = '';
    var reposRoot = '';
    var localRoot = '';
    try {
      final docs = await getApplicationDocumentsDirectory();
      docsRoot = docs.path;
      reposRoot = '${docs.path}${Platform.pathSeparator}repos';
      localRoot = '${docs.path}${Platform.pathSeparator}local';
    } on Object {
      docsRoot = '';
      reposRoot = '';
      localRoot = '';
    }
    DateTime? lastAuto;
    if (docsRoot.isNotEmpty) {
      try {
        lastAuto = MetaBackup.lastAutoBackupAt(docsRoot);
      } on Object {
        lastAuto = null;
      }
    }
    var pendingCount = 0;
    var conflictCount = 0;
    try {
      final pending = await LocalFolderService.allPending();
      pendingCount = pending.length;
      conflictCount = pending.where((item) => item.$2.conflict).length;
    } on Object {
      pendingCount = 0;
      conflictCount = 0;
    }
    var counts = (recents: 0, stars: 0);
    if (reposRoot.isNotEmpty) {
      try {
        counts = await Isolate.run(
          () => _readHistoryCounts([reposRoot, localRoot]),
        );
      } on Object {
        counts = (recents: 0, stars: 0);
      }
    }
    if (!mounted) return;
    setState(() {
      _docsRoot = docsRoot;
      _reposRoot = reposRoot;
      _localRoot = localRoot;
      _lastAutoBackupAt = lastAuto;
      _recentsCount = counts.recents;
      _starsCount = counts.stars;
      _pendingCount = pendingCount;
      _conflictCount = conflictCount;
    });
  }

  Future<void> _openPending() async {
    List<(LocalFolder, PendingEdit)> items;
    try {
      items = await LocalFolderService.allPending();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('读取待写回记录失败')));
      return;
    }
    if (!mounted) return;
    if (items.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('没有待写回的修改')));
      await _loadCounts();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => _PendingDialog(items: items),
    );
    await _loadCounts();
  }

  Future<void> _clearRecents() async {
    final roots = [
      _reposRoot,
      _localRoot,
    ].where((root) => root.isNotEmpty).toList();
    if (roots.isEmpty) return;
    final count = _recentsCount ?? 0;
    final ok = await confirmDestructiveAction(
      context,
      title: '清空阅读历史',
      message: '将删除最近阅读 $count 条记录，此操作不可撤销。',
    );
    if (!ok || !mounted) return;
    await Isolate.run(() {
      for (final root in roots) {
        RepoMeta.clearRecents(root);
      }
    });
    await _loadCounts();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已清空阅读历史')));
  }

  Future<void> _clearStars() async {
    final roots = [
      _reposRoot,
      _localRoot,
    ].where((root) => root.isNotEmpty).toList();
    if (roots.isEmpty) return;
    final count = _starsCount ?? 0;
    final ok = await confirmDestructiveAction(
      context,
      title: '清空收藏',
      message: '将删除所有来源的 $count 篇收藏文章，此操作不可撤销。',
    );
    if (!ok || !mounted) return;
    await Isolate.run(() {
      for (final root in roots) {
        RepoMeta.clearAllStars(root);
      }
    });
    await _loadCounts();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已清空收藏')));
  }

  Future<void> _setAutoBackup(bool enabled) async {
    await _prefs.setAutoBackupEnabled(enabled);
    if (!enabled || _docsRoot.isEmpty || !mounted) {
      if (mounted) await _loadCounts();
      return;
    }
    try {
      final result = await MetaBackup.maybeRunAutoBackup(
        docsRoot: _docsRoot,
        prefs: _prefs,
      );
      if (result != null && mounted) {
        _snack('已生成本地自动备份（${result.metaFileCount} 个元数据文件）');
      }
    } on Object catch (e) {
      AppLog.instance.warn('backup', '自动备份失败', details: '$e');
    }
    if (mounted) await _loadCounts();
  }

  Future<void> _exportBackup() async {
    if (_busy) return;
    if (_docsRoot.isEmpty) {
      _snack('无法定位应用数据目录');
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await MetaBackup.exportToFile(docsRoot: _docsRoot);
      if (!mounted) return;
      _snack(
        '已导出备份：${result.fileName}'
        '（${result.metaFileCount} 个元数据文件，${formatBytes(result.sizeBytes)}）',
      );
      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(result.path, mimeType: 'application/zip')],
            subject: 'PullRead 备份 ${result.fileName}',
            text: 'PullRead 备份：${result.metaFileCount} 个元数据文件',
          ),
        );
      } on Object catch (e) {
        AppLog.instance.warn('backup', '分享备份失败', details: '$e');
        if (mounted) _snack('备份已保存，但调起分享失败：$e');
      }
    } on Object catch (e, st) {
      AppLog.instance.error('backup', '导出备份失败', error: e, stackTrace: st);
      if (mounted) _snack('导出备份失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    if (_busy) return;
    if (_docsRoot.isEmpty) {
      _snack('无法定位应用数据目录');
      return;
    }
    XFile? picked;
    try {
      picked = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'PullRead 备份 (*.zip)', extensions: ['zip']),
        ],
        confirmButtonText: '选择备份',
      );
    } on Object catch (e) {
      if (mounted) _snack('无法打开文件选择器：$e');
      return;
    }
    if (picked == null || !mounted) return;
    final Uint8List bytes;
    try {
      final length = await picked.length();
      if (length > MetaBackup.maxArchiveBytes) {
        if (mounted) _snack('备份文件过大（超过 64MB），已拒绝导入');
        return;
      }
      bytes = await picked.readAsBytes();
    } on Object catch (e) {
      if (mounted) _snack('读取备份文件失败：$e');
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('导入备份'),
        content: const Text(
          '将合并恢复备份中的阅读进度、书签、批注、收藏与设置：'
          '同名记录覆盖，本地其他记录保留。'
          '导入前会自动生成当前元数据的本地安全快照。是否继续？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('继续导入'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await MetaBackup.importBytes(
        docsRoot: _docsRoot,
        bytes: bytes,
        prefs: _prefs,
      );
      await _loadCounts();
      if (!mounted) return;
      _snack(
        '已导入 ${result.metaFileCount} 个元数据文件，'
        '应用 ${result.settingsCount} 项设置；导入前快照已保存',
      );
    } on BackupException catch (e) {
      AppLog.instance.warn('backup', '导入备份失败', details: e.message);
      if (mounted) _snack('导入备份失败：${e.message}');
    } on Object catch (e, st) {
      AppLog.instance.error('backup', '导入备份异常', error: e, stackTrace: st);
      if (mounted) _snack('导入备份失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _clearSearchHistory() async {
    final count = _prefs.searchHistory.length;
    final ok = await confirmDestructiveAction(
      context,
      title: '清空搜索历史',
      message: '将删除 $count 条搜索历史，此操作不可撤销。',
    );
    if (!ok) return;
    await _prefs.clearSearchHistory();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已清空搜索历史')));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_prefs, AppLog.instance]),
      builder: (context, _) {
        final pending = _pendingCount;
        final recents = _recentsCount;
        final stars = _starsCount;
        final searchCount = _prefs.searchHistory.length;
        return SettingsSubpage(
          title: '存储与数据',
          focus: widget.focus,
          children: [
            SettingsSection(
              title: '存储',
              children: [
                SettingsNavTile(
                  anchor: 'storage',
                  icon: Icons.storage_outlined,
                  title: '存储占用',
                  subtitle: '仓库、镜像、图片缓存与元数据',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const StoragePage(),
                    ),
                  ),
                ),
                SettingsNavTile(
                  anchor: 'pending',
                  icon: _conflictCount > 0
                      ? Icons.error_outline
                      : Icons.cloud_done_outlined,
                  title: '未写回的修改',
                  subtitle: switch (pending) {
                    null => '检查中…',
                    0 => '没有待写回的修改',
                    _ when _conflictCount > 0 =>
                      '$_conflictCount 个冲突，$pending 个文件待写回',
                    _ => '$pending 个文件待写回原文件夹',
                  },
                  value: pending == null ? null : '$pending 个',
                  onTap: _openPending,
                ),
                SettingsNavTile(
                  anchor: 'diagnostics',
                  icon: Icons.bug_report_outlined,
                  title: '诊断日志',
                  subtitle: '查看、复制或分享最近的运行与错误日志',
                  value: '${AppLog.instance.count} 条',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DiagnosticsPage(),
                    ),
                  ),
                ),
                SettingsNavTile(
                  anchor: 'clearSearchHistory',
                  icon: Icons.search_off_outlined,
                  title: '清空搜索历史',
                  subtitle: searchCount == 0 ? '暂无搜索历史' : '$searchCount 条搜索历史',
                  value: searchCount == 0 ? null : '$searchCount 条',
                  enabled: searchCount > 0,
                  onTap: _clearSearchHistory,
                ),
              ],
            ),
            SettingsSection(
              title: '备份与恢复',
              help:
                  '备份包只包含 .meta（阅读进度、书签、批注、收藏、索引、书单）'
                  '与白名单设置，不包含仓库正文和本地文件夹授权。',
              children: [
                SettingsNavTile(
                  anchor: 'exportBackup',
                  icon: Icons.upload_file_outlined,
                  title: '导出备份',
                  subtitle: '打包元数据与设置，保存为 .zip 并分享',
                  enabled: !_busy,
                  onTap: _exportBackup,
                ),
                SettingsNavTile(
                  anchor: 'importBackup',
                  icon: Icons.download_outlined,
                  title: '导入备份',
                  subtitle: '从 .zip 合并恢复；导入前自动快照当前数据',
                  enabled: !_busy,
                  onTap: _importBackup,
                ),
                SettingsSwitchTile(
                  anchor: 'autoBackup',
                  icon: Icons.backup_outlined,
                  title: '每周自动备份',
                  subtitle: _prefs.autoBackupEnabled
                      ? (_lastAutoBackupAt == null
                            ? '已开启，将在下次启动时生成首份备份'
                            : '上次 ${_formatBackupTime(_lastAutoBackupAt!)} · 本地保留 5 份')
                      : '关闭（开启后每周自动备份到本地）',
                  value: _prefs.autoBackupEnabled,
                  onChanged: _busy ? (_) {} : _setAutoBackup,
                ),
              ],
            ),
            SettingsSection(
              title: '危险操作',
              children: [
                SettingsNavTile(
                  anchor: 'clearRecents',
                  icon: Icons.history_toggle_off,
                  title: '清空阅读历史',
                  subtitle: recents == null
                      ? '检查中…'
                      : recents == 0
                      ? '暂无记录'
                      : '最近阅读 $recents 条',
                  destructive: true,
                  enabled: recents != null && recents > 0,
                  onTap: _clearRecents,
                ),
                SettingsNavTile(
                  anchor: 'clearStars',
                  icon: Icons.star_outline,
                  title: '清空收藏',
                  subtitle: stars == null
                      ? '检查中…'
                      : stars == 0
                      ? '暂无收藏'
                      : '收藏 $stars 篇',
                  destructive: true,
                  enabled: stars != null && stars > 0,
                  onTap: _clearStars,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

String _formatBackupTime(DateTime t) {
  final local = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

({int recents, int stars}) _readHistoryCounts(List<String> roots) {
  var recents = 0;
  var stars = 0;
  for (final root in roots) {
    if (root.isEmpty) continue;
    if (!Directory(root).existsSync()) continue;
    recents += RepoMeta.readRecents(root).length;
    // 收藏按来源根 `.meta/*.json` 统计，本地镜像与仓库一视同仁。
    stars += RepoMeta.countStars(root);
  }
  return (recents: recents, stars: stars);
}

class _PendingDialog extends StatefulWidget {
  const _PendingDialog({required this.items});

  final List<(LocalFolder, PendingEdit)> items;

  @override
  State<_PendingDialog> createState() => _PendingDialogState();
}

class _PendingDialogState extends State<_PendingDialog> {
  late List<(LocalFolder, PendingEdit)> _items = widget.items;
  bool _busy = false;

  Future<void> _retry({required bool force}) async {
    if (_busy) return;
    setState(() => _busy = true);
    var ok = 0;
    var failed = 0;
    final folders = <String, LocalFolder>{
      for (final item in _items) item.$1.name: item.$1,
    };
    for (final folder in folders.values) {
      final result = await LocalFolderService.retryPending(
        folder,
        force: force,
      );
      ok += result.$1;
      failed += result.$2;
    }
    final remaining = await LocalFolderService.allPending();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _items = remaining;
    });
    final message = switch ((ok, failed)) {
      (0, 0) => '没有可写回的文件',
      (_, 0) => '已写回 $ok 个文件',
      (0, _) => '写回失败（$failed 个）',
      _ => '写回成功 $ok 个，失败 $failed 个',
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('未写回的修改'),
      content: SizedBox(
        width: double.maxFinite,
        child: _items.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('全部已写回'),
              )
            : ListView.separated(
                shrinkWrap: true,
                itemCount: _items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final (folder, edit) = _items[index];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      edit.relativePath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      edit.conflict
                          ? '${folder.name} · 源文件已改动，直接写回会覆盖它'
                          : folder.name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: edit.conflict
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        TextButton(
          onPressed: _busy || _items.isEmpty
              ? null
              : () => _retry(force: false),
          child: const Text('重试写回'),
        ),
        FilledButton(
          onPressed: _busy || _items.isEmpty ? null : () => _retry(force: true),
          child: const Text('以镜像为准覆盖'),
        ),
      ],
    );
  }
}
