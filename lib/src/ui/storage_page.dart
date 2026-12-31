import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';
import '../utils/dir_size.dart';

/// 存储占用页：展示应用数据各目录的磁盘占用，提供安全范围内的单项清理。
///
/// 四类目录都在应用文档目录下：
/// - `repos/`  克隆的 git 仓库（删除请在首页管理，这里只读展示）
/// - `local/`  本地文件夹镜像（删除请解除授权，这里只读展示）
/// - `imgcache/` 远程图片磁盘缓存（可整体清理，会重新下载）
/// - `repos/.meta/`、`local/.meta/`  来源根元数据（阅读进度/收藏/索引等；清理阅读历史/收藏另有入口）
class StoragePage extends StatefulWidget {
  const StoragePage({super.key});

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  String _reposRoot = '';
  String _localRoot = '';
  bool _loading = true;
  int _reposBytes = 0;
  int _localBytes = 0;
  int _imgCacheBytes = 0;
  int _metaBytes = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final docs = await getApplicationDocumentsDirectory();
    final sep = Platform.pathSeparator;
    final reposRoot = '${docs.path}${sep}repos';
    final localRoot = '${docs.path}${sep}local';
    final imgRoot = '${docs.path}${sep}imgcache';
    final metaRoots = ['$reposRoot$sep.meta', '$localRoot$sep.meta'];
    final sizes = await Future.wait([
      dirSizeInBackground(reposRoot),
      dirSizeInBackground(localRoot),
      dirSizeInBackground(imgRoot),
      dirSizeInBackground(metaRoots[0]),
      dirSizeInBackground(metaRoots[1]),
    ]);
    if (!mounted) return;
    setState(() {
      _reposRoot = reposRoot;
      _localRoot = localRoot;
      // `.meta` 位于 repos/local 根目录内，单独统计元数据时从内容体积里扣掉，
      // 避免总占用重复计算。
      final reposContent = sizes[0] - sizes[3];
      final localContent = sizes[1] - sizes[4];
      _reposBytes = reposContent < 0 ? 0 : reposContent;
      _localBytes = localContent < 0 ? 0 : localContent;
      _imgCacheBytes = sizes[2];
      _metaBytes = sizes[3] + sizes[4];
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    return Scaffold(
      appBar: AppBar(title: Text(strings('storage.title'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _row(
                  theme,
                  icon: Icons.book_outlined,
                  title: strings('storage.repos.title'),
                  subtitle: strings('storage.repos.subtitle'),
                  bytes: _reposBytes,
                ),
                _row(
                  theme,
                  icon: Icons.folder_copy_outlined,
                  title: strings('storage.local.title'),
                  subtitle: strings('storage.local.subtitle'),
                  bytes: _localBytes,
                ),
                _row(
                  theme,
                  icon: Icons.image_outlined,
                  title: strings('storage.images.title'),
                  subtitle: strings('storage.images.subtitle'),
                  bytes: _imgCacheBytes,
                  action: _imgCacheBytes > 0 ? strings('storage.clear') : null,
                  onAction: _clearImageCache,
                ),
                _row(
                  theme,
                  icon: Icons.dataset_outlined,
                  title: strings('storage.metadata.title'),
                  subtitle: strings('storage.metadata.subtitle'),
                  bytes: _metaBytes,
                  action: strings('storage.clearHistory'),
                  onAction: () => _clearHistory(context),
                ),
                const SizedBox(height: 8),
                Text(
                  strings(
                    'storage.total',
                    args: {
                      'size': formatBytes(
                        _reposBytes + _localBytes + _imgCacheBytes + _metaBytes,
                      ),
                    },
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _row(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String subtitle,
    required int bytes,
    String? action,
    Future<void> Function()? onAction,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatBytes(bytes),
            style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: const []),
          ),
          if (action != null) ...[
            const SizedBox(width: 4),
            TextButton(onPressed: onAction, child: Text(action)),
          ],
        ],
      ),
    );
  }

  /// 清空图片缓存：删除 imgcache 目录下全部文件（含 .meta sidecar），
  /// 目录本身保留。清理后回内存缓存仍在的图继续显示，下次进文重新下载。
  Future<void> _clearImageCache() async {
    final strings = context.s;
    final ok = await _confirm(
      context,
      title: strings('storage.images.clearTitle'),
      message: strings(
        'storage.images.clearBody',
        args: {'size': formatBytes(_imgCacheBytes)},
      ),
      confirmText: strings('storage.clear'),
    );
    if (!ok) return;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}imgcache');
    try {
      if (dir.existsSync()) {
        for (final e in dir.listSync(followLinks: false)) {
          try {
            if (e is File) {
              e.deleteSync();
            } else if (e is Directory) {
              e.deleteSync(recursive: true);
            }
          } on Object {
            // 单个文件删不掉（占用/权限）不阻断整体清理
          }
        }
      }
    } on Object {
      // 目录不可读时同样按"清完"处理，重新加载会显示真实剩余
    }
    await _load();
  }

  /// 清空所有仓库的阅读历史（复用清空阅读历史的实现，会刷新元数据体积）。
  Future<void> _clearHistory(BuildContext context) async {
    final strings = context.s;
    final ok = await _confirm(
      context,
      title: strings('storage.clearHistory'),
      message: strings('storage.history.clearBody'),
      confirmText: strings('common.clear'),
    );
    if (!ok) return;
    RepoMeta.clearRecents(_reposRoot);
    if (_localRoot.isNotEmpty) RepoMeta.clearRecents(_localRoot);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.s('storage.cleared'))));
    await _load();
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmText,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.s('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmText),
          ),
        ],
      ),
    );
    return ok ?? false;
  }
}
