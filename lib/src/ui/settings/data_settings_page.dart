import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../backup/meta_backup.dart';
import '../../diagnostics/app_log.dart';
import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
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
  DateTime? _lastBackupAt;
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
    DateTime? lastBackup;
    if (docsRoot.isNotEmpty) {
      try {
        lastAuto = MetaBackup.lastAutoBackupAt(docsRoot);
        lastBackup = MetaBackup.latestBackupAt(docsRoot);
      } on Object {
        lastAuto = null;
        lastBackup = null;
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
      _lastBackupAt = lastBackup;
      _recentsCount = counts.recents;
      _starsCount = counts.stars;
      _pendingCount = pendingCount;
      _conflictCount = conflictCount;
    });
  }

  Future<void> _openPending() async {
    final strings = context.s;
    List<(LocalFolder, PendingEdit)> items;
    try {
      items = await LocalFolderService.allPending();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings('settings.data.pendingReadFailed'))),
      );
      return;
    }
    if (!mounted) return;
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings('settings.data.noPending'))),
      );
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
    final strings = context.s;
    final count = _recentsCount ?? 0;
    final ok = await confirmDestructiveAction(
      context,
      title: strings('settings.data.clearRecentsTitle'),
      message: strings(
        'settings.data.clearRecentsBody',
        args: {'count': count},
      ),
    );
    if (!ok || !mounted) return;
    await Isolate.run(() {
      for (final root in roots) {
        RepoMeta.clearRecents(root);
      }
    });
    await _loadCounts();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings('settings.data.clearRecentsDone'))),
    );
  }

  Future<void> _clearStars() async {
    final roots = [
      _reposRoot,
      _localRoot,
    ].where((root) => root.isNotEmpty).toList();
    if (roots.isEmpty) return;
    final strings = context.s;
    final count = _starsCount ?? 0;
    final ok = await confirmDestructiveAction(
      context,
      title: strings('settings.data.clearStarsTitle'),
      message: strings('settings.data.clearStarsBody', args: {'count': count}),
    );
    if (!ok || !mounted) return;
    await Isolate.run(() {
      for (final root in roots) {
        RepoMeta.clearAllStars(root);
      }
    });
    await _loadCounts();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings('settings.data.clearStarsDone'))),
    );
  }

  Future<void> _setAutoBackup(bool enabled) async {
    final strings = context.s;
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
        _snack(
          strings(
            'settings.data.autoBackupDone',
            args: {'count': result.metaFileCount},
          ),
        );
      }
    } on Object catch (e) {
      AppLog.instance.warn('backup', 'automatic backup failed', details: '$e');
    }
    if (mounted) await _loadCounts();
  }

  Future<void> _exportBackup() async {
    if (_busy) return;
    final strings = context.strings;
    if (_docsRoot.isEmpty) {
      _snack(strings('settings.data.docsDirMissing'));
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await MetaBackup.exportToFile(
        docsRoot: _docsRoot,
        strings: strings,
      );
      if (!mounted) return;
      setState(() => _lastBackupAt = result.createdAt);
      _snack(
        strings(
          'settings.data.exported',
          args: {
            'fileName': result.fileName,
            'count': result.metaFileCount,
            'size': formatBytes(result.sizeBytes),
          },
        ),
      );
      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(result.path, mimeType: 'application/zip')],
            subject: strings(
              'settings.data.shareSubject',
              args: {'fileName': result.fileName},
            ),
            text: strings(
              'settings.data.shareText',
              args: {'count': result.metaFileCount},
            ),
          ),
        );
      } on Object catch (e) {
        AppLog.instance.warn('backup', 'sharing backup failed', details: '$e');
        if (mounted) {
          _snack(strings('settings.data.shareFailed', args: {'error': e}));
        }
      }
    } on Object catch (e, st) {
      AppLog.instance.error(
        'backup',
        'exporting backup failed',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        _snack(strings('settings.data.exportFailed', args: {'error': e}));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    if (_busy) return;
    final strings = context.strings;
    if (_docsRoot.isEmpty) {
      _snack(strings('settings.data.docsDirMissing'));
      return;
    }
    XFile? picked;
    try {
      picked = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: strings('settings.data.importFileType'),
            extensions: const ['zip'],
          ),
        ],
        confirmButtonText: strings('settings.data.pickBackup'),
      );
    } on Object catch (e) {
      if (mounted) {
        _snack(strings('settings.data.pickerFailed', args: {'error': e}));
      }
      return;
    }
    if (picked == null || !mounted) return;
    final Uint8List bytes;
    try {
      final length = await picked.length();
      if (length > MetaBackup.maxArchiveBytes) {
        if (mounted) _snack(strings('settings.data.tooLarge'));
        return;
      }
      bytes = await picked.readAsBytes();
    } on Object catch (e) {
      if (mounted) {
        _snack(strings('settings.data.readFailed', args: {'error': e}));
      }
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.s('settings.data.importTitle')),
        content: Text(dialogContext.s('settings.data.importBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.s('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.s('settings.data.importContinue')),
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
        strings: strings,
      );
      await _loadCounts();
      if (!mounted) return;
      _snack(
        strings(
          'settings.data.imported',
          args: {
            'metaCount': result.metaFileCount,
            'settingsCount': result.settingsCount,
          },
        ),
      );
    } on BackupException catch (e) {
      AppLog.instance.warn(
        'backup',
        'importing backup failed',
        details: e.message,
      );
      if (mounted) {
        _snack(
          strings('settings.data.importFailed', args: {'message': e.message}),
        );
      }
    } on Object catch (e, st) {
      AppLog.instance.error(
        'backup',
        'importing backup failed unexpectedly',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        _snack(strings('settings.data.importError', args: {'error': e}));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showBackupGuide() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final strings = dialogContext.strings;
        Widget step(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Icon(
                  Icons.circle,
                  size: 6,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(text)),
            ],
          ),
        );
        return AlertDialog(
          title: Text(strings('settings.data.backupGuideTitle')),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                step(strings('settings.data.backupGuideStep1')),
                step(strings('settings.data.backupGuideStep2')),
                step(strings('settings.data.backupGuideStep3')),
                step(strings('settings.data.backupGuideStep4')),
                const SizedBox(height: 4),
                Text(
                  strings('settings.data.backupGuideIncluded'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Text(
                  strings('settings.data.backupGuideExcluded'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(strings('common.close')),
            ),
          ],
        );
      },
    );
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _clearSearchHistory() async {
    final strings = context.s;
    final count = _prefs.searchHistory.length;
    final ok = await confirmDestructiveAction(
      context,
      title: strings('settings.data.clearSearchTitle'),
      message: strings('settings.data.clearSearchBody', args: {'count': count}),
    );
    if (!ok) return;
    await _prefs.clearSearchHistory();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings('settings.data.clearSearchDone'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    return AnimatedBuilder(
      animation: Listenable.merge([_prefs, AppLog.instance]),
      builder: (context, _) {
        final pending = _pendingCount;
        final recents = _recentsCount;
        final stars = _starsCount;
        final searchCount = _prefs.searchHistory.length;
        return SettingsSubpage(
          title: strings('settings.data.title'),
          focus: widget.focus,
          children: [
            SettingsSection(
              title: strings('settings.data.storageSection'),
              children: [
                SettingsNavTile(
                  anchor: 'storage',
                  icon: Icons.storage_outlined,
                  title: strings('settings.data.storageTile.title'),
                  subtitle: strings('settings.data.storageTile.subtitle'),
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
                  title: strings('settings.data.pendingTile.title'),
                  subtitle: switch (pending) {
                    null => strings('settings.data.pendingTile.checking'),
                    0 => strings('settings.data.pendingTile.none'),
                    _ when _conflictCount > 0 => strings(
                      'settings.data.pendingTile.conflicts',
                      args: {'conflicts': _conflictCount, 'count': pending},
                    ),
                    _ => strings(
                      'settings.data.pendingTile.files',
                      args: {'count': pending},
                    ),
                  },
                  value: pending == null
                      ? null
                      : strings(
                          'settings.data.pendingTile.value',
                          args: {'count': pending},
                        ),
                  onTap: _openPending,
                ),
                SettingsNavTile(
                  anchor: 'diagnostics',
                  icon: Icons.bug_report_outlined,
                  title: strings('settings.data.diagnosticsTile.title'),
                  subtitle: strings('settings.data.diagnosticsTile.subtitle'),
                  value: strings(
                    'settings.data.diagnosticsTile.value',
                    args: {'count': AppLog.instance.count},
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DiagnosticsPage(),
                    ),
                  ),
                ),
                SettingsNavTile(
                  anchor: 'clearSearchHistory',
                  icon: Icons.search_off_outlined,
                  title: strings('settings.data.clearSearchTile.title'),
                  subtitle: searchCount == 0
                      ? strings('settings.data.clearSearchTile.empty')
                      : strings(
                          'settings.data.clearSearchTile.historyCount',
                          args: {'count': searchCount},
                        ),
                  value: searchCount == 0
                      ? null
                      : strings(
                          'settings.data.clearSearchTile.value',
                          args: {'count': searchCount},
                        ),
                  enabled: searchCount > 0,
                  onTap: _clearSearchHistory,
                ),
              ],
            ),
            SettingsSection(
              title: strings('settings.data.backupSection'),
              help: strings('settings.data.backupHelp'),
              children: [
                SettingsNavTile(
                  anchor: 'backupGuide',
                  icon: Icons.devices_outlined,
                  title: strings('settings.data.backupGuideTitle'),
                  subtitle: strings('settings.data.backupGuideSubtitle'),
                  onTap: _showBackupGuide,
                ),
                SettingsNavTile(
                  anchor: 'exportBackup',
                  icon: Icons.upload_file_outlined,
                  title: strings('settings.data.exportTitle'),
                  subtitle: _lastBackupAt == null
                      ? strings('settings.data.exportSubtitle')
                      : strings(
                          'settings.data.exportSubtitleLast',
                          args: {'time': _formatBackupTime(_lastBackupAt!)},
                        ),
                  enabled: !_busy,
                  onTap: _exportBackup,
                ),
                SettingsNavTile(
                  anchor: 'importBackup',
                  icon: Icons.download_outlined,
                  title: strings('settings.data.importTitle'),
                  subtitle: strings('settings.data.importSubtitle'),
                  enabled: !_busy,
                  onTap: _importBackup,
                ),
                SettingsSwitchTile(
                  anchor: 'autoBackup',
                  icon: Icons.backup_outlined,
                  title: strings('settings.data.autoBackupTitle'),
                  subtitle: _prefs.autoBackupEnabled
                      ? (_lastAutoBackupAt == null
                            ? strings('settings.data.autoBackupOn')
                            : strings(
                                'settings.data.autoBackupLast',
                                args: {
                                  'time': _formatBackupTime(_lastAutoBackupAt!),
                                },
                              ))
                      : strings('settings.data.autoBackupOff'),
                  value: _prefs.autoBackupEnabled,
                  onChanged: _busy ? (_) {} : _setAutoBackup,
                ),
              ],
            ),
            SettingsSection(
              title: strings('settings.data.dangerSection'),
              children: [
                SettingsNavTile(
                  anchor: 'clearRecents',
                  icon: Icons.history_toggle_off,
                  title: strings('settings.data.clearRecentsTitle'),
                  subtitle: recents == null
                      ? strings('settings.data.clearRecentsChecking')
                      : recents == 0
                      ? strings('settings.data.clearRecentsEmpty')
                      : strings(
                          'settings.data.clearRecentsCount',
                          args: {'count': recents},
                        ),
                  destructive: true,
                  enabled: recents != null && recents > 0,
                  onTap: _clearRecents,
                ),
                SettingsNavTile(
                  anchor: 'clearStars',
                  icon: Icons.star_outline,
                  title: strings('settings.data.clearStarsTitle'),
                  subtitle: stars == null
                      ? strings('settings.data.clearRecentsChecking')
                      : stars == 0
                      ? strings('settings.data.clearStarsEmpty')
                      : strings(
                          'settings.data.clearStarsCount',
                          args: {'count': stars},
                        ),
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
    final strings = context.s;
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
      (0, 0) => strings('settings.data.pendingDialog.resultNone'),
      (_, 0) => strings(
        'settings.data.pendingDialog.resultDone',
        args: {'ok': ok},
      ),
      (0, _) => strings(
        'settings.data.pendingDialog.resultFailed',
        args: {'failed': failed},
      ),
      _ => strings(
        'settings.data.pendingDialog.resultPartial',
        args: {'ok': ok, 'failed': failed},
      ),
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    return AlertDialog(
      title: Text(strings('settings.data.pendingDialog.title')),
      content: SizedBox(
        width: double.maxFinite,
        child: _items.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(strings('settings.data.pendingDialog.allDone')),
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
                          ? strings(
                              'settings.data.pendingDialog.conflict',
                              args: {'folder': folder.name},
                            )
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
          child: Text(strings('common.close')),
        ),
        TextButton(
          onPressed: _busy || _items.isEmpty
              ? null
              : () => _retry(force: false),
          child: Text(strings('settings.data.pendingDialog.retry')),
        ),
        FilledButton(
          onPressed: _busy || _items.isEmpty ? null : () => _retry(force: true),
          child: Text(strings('settings.data.pendingDialog.overwrite')),
        ),
      ],
    );
  }
}
