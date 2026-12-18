part of 'repo_page.dart';

/// 目录树条目：目录行（可折叠）、文件行或空目录占位。
class _TreeEntry {
  const _TreeEntry._({
    required this.depth,
    this.dirRel,
    this.name,
    this.note,
    this.isEmptyPlaceholder = false,
  });

  /// 目录行：[dirRel] 为相对仓库根的路径，点击切换展开/折叠。
  factory _TreeEntry.dir(String dirRel, String name, int depth) =>
      _TreeEntry._(dirRel: dirRel, name: name, depth: depth);

  /// 文件行：直接打开 [note]。
  factory _TreeEntry.file(NoteFile note, int depth) =>
      _TreeEntry._(note: note, depth: depth);

  /// 空目录占位（展开后无可见内容时避免"点了没反应"）。
  factory _TreeEntry.placeholder(int depth) =>
      const _TreeEntry._(depth: 0, isEmptyPlaceholder: true);

  final int depth;
  final String? dirRel;
  final String? name;
  final NoteFile? note;
  final bool isEmptyPlaceholder;

  bool get isDir => dirRel != null;
}

/// 断链清单：按来源文件分组展示，可一键复制。
class _BrokenLinksSheet extends StatelessWidget {
  const _BrokenLinksSheet({required this.broken});

  final List<BrokenLink> broken;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.of(context).size.height * 0.6;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    broken.isEmpty ? '没有发现断链' : '断链 ${broken.length} 处',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (broken.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      final text = broken
                          .map(
                            (b) =>
                                '${b.sourceRelativePath} -> ${b.displayTarget}',
                          )
                          .join('\n');
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制断链清单')),
                        );
                      }
                    },
                    child: const Text('复制清单'),
                  ),
                IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: broken.isEmpty
                ? Center(
                    child: Text(
                      '所有相对链接、图片与页内锚点都能在仓库里找到',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: broken.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final item = broken[i];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          item.isImage
                              ? Icons.broken_image_outlined
                              : Icons.link_off,
                          size: 20,
                          color: theme.colorScheme.error,
                        ),
                        title: Text(
                          item.displayTarget,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          item.sourceRelativePath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 新建/重命名笔记的名称输入对话框：校验通过后返回规范化文件名。
class _NoteNameDialog extends StatefulWidget {
  const _NoteNameDialog({
    required this.title,
    required this.confirmLabel,
    this.initialName = '',
  });

  final String title;
  final String confirmLabel;
  final String initialName;

  @override
  State<_NoteNameDialog> createState() => _NoteNameDialogState();
}

class _NoteNameDialogState extends State<_NoteNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text;
    final name = LocalFolderService.normalizeNoteFileName(raw);
    if (name == null) {
      setState(() => _error = '请输入有效的文件名（不能包含 / \\ : * ? " < > |）');
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '文件名',
          hintText: '例如：读书笔记',
          suffixText: '.md',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

/// 仓库的 Git 同步操作：分支切换、pull、分叉后的重克隆询问与执行。
/// 方法仍属于 [_RepoPageState]（part 文件共享私有成员）。
extension _RepoPageGitOps on _RepoPageState {
  /// 切换仓库分支：列出本地已有的远端分支，选中后只读检出。
  ///
  /// 切换后清掉文件索引缓存与「最近更新」打标（都是当前分支的快照），
  /// 但保留阅读进度 / 收藏（按路径记录，切回原分支仍在）。失败时不动
  /// 当前分支，只提示错误。
  Future<void> _switchBranch() async {
    final messenger = ScaffoldMessenger.of(context);
    RepoBranches info;
    try {
      info = await GitSyncService().listBranches(repoDir: widget.repoDir);
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('读取分支失败：$e')));
      return;
    }
    if (!mounted) return;
    if (info.branches.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('这个仓库暂时没有可切换的分支')));
      return;
    }
    final theme = Theme.of(context);
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('切换分支'),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final b in info.branches)
                ListTile(
                  leading: Icon(
                    b == info.current ? Icons.check_circle : Icons.alt_route,
                    color: b == info.current
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(b),
                  subtitle: b == info.current ? const Text('当前分支') : null,
                  onTap: () => Navigator.pop(dialogContext, b),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (selected == null || selected == info.current) return;
    if (!mounted) return;
    try {
      await runWithPullProgress<void>(
        context,
        title: '正在切换分支',
        action: (_) async {
          await GitSyncService().switchBranch(
            repoDir: widget.repoDir,
            branch: selected,
          );
        },
      );
    } on SyncException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('切换分支失败：$e')));
      return;
    }
    // 索引缓存和更新打标都是旧分支的快照，直接失效；进度/收藏按路径保存
    // 在 meta 里，不清理。
    NoteIndexCache.remove(widget.repoDir.path);
    RepoMeta.clearRecentChanges(widget.repoDir.path);
    RepoMeta.setBranch(widget.repoDir.path, selected);
    if (!mounted) return;
    _resetBranchView();
    await _refresh();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text('已切换到 $selected'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _pull() async {
    // 本地文件夹镜像：没有 git 远端，「同步」= 重新镜像授权文件夹的最新内容
    if (LocalFolderService.isLocalMirror(widget.repoDir.path)) {
      final folder = await LocalFolderService.matchMirror(widget.repoDir.path);
      if (folder == null) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('本地文件夹授权已移除')));
        }
        return;
      }
      try {
        await LocalFolderService.syncFolder(folder);
        await _refresh();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('已刷新'),
              duration: Duration(seconds: 1),
            ),
          );
        }
      } on Object catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('刷新失败: $e')));
        }
      }
      return;
    }
    try {
      final outcome = await runWithPullProgress<PullOutcome>(
        context,
        title: '正在拉取',
        action: (onProgress) => GitSyncService().pull(
          repoDir: widget.repoDir,
          onProgress: (p) => onProgress(
            widget.repoDir.path.split(Platform.pathSeparator).last,
            p,
          ),
        ),
      );
      RepoMeta.touchSynced(widget.repoDir.path);
      if (outcome.result != PullResult.upToDate) {
        // 记录本次 pull 带来的新增/修改，供列表打标（打开文件后清除）
        RepoMeta.setRecentChanges(widget.repoDir.path, outcome.changes);
        _loadRecentChanges();
      }
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              outcome.result == PullResult.upToDate
                  ? '已是最新'
                  : '已更新（${outcome.changes.length} 个文件）',
            ),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } on SyncException catch (e) {
      if (!mounted) return;
      if (e.diverged) {
        // 远端改写了提交历史，本地永远无法 fast-forward：询问是否重新克隆
        await _offerReclone();
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('同步失败: $e')));
      }
    } on Exception catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('同步失败: $e')));
      }
    }
  }

  /// 历史分叉时询问是否重新克隆：删除本地仓库后按 RepoMeta 记录的来源
  /// 重新下载。阅读进度、收藏、更新标记都存在仓库外的 meta 里，不受影响。
  Future<void> _offerReclone({int behind = 0}) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('远端提交历史已被改写'),
        content: Text(
          behind > 0
              ? '远端重写了提交记录，本地无法直接更新（落后 $behind 个新提交）。'
                    '重新克隆会删除本地仓库并重新下载全部内容；'
                    '阅读进度与收藏会保留。'
              : '远端重写了提交记录，本地无法直接更新。'
                    '重新克隆会删除本地仓库并重新下载全部内容；'
                    '阅读进度与收藏会保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('重新克隆'),
          ),
        ],
      ),
    );
    if (go == true && mounted) await _reclone();
  }

  /// 删除本地仓库目录并按原 URL 重新克隆（进度/收藏等元数据保留）。
  Future<void> _reclone() async {
    final meta = RepoMeta.read(widget.repoDir.path);
    final url = meta?.url;
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('缺少仓库来源信息，请删除该仓库后重新添加')));
      return;
    }
    final name = widget.repoDir.path.split(Platform.pathSeparator).last;
    var owner = '';
    try {
      final segments = Uri.parse(url).path.split('/')
        ..removeWhere((s) => s.isEmpty);
      if (segments.length >= 2) owner = segments[segments.length - 2];
    } on Object {
      // 解析失败时 owner 留空，仅影响展示
    }
    final info = RepoInfo(
      platform: guessPlatform(url),
      owner: owner,
      name: name,
      cloneUrl: url,
    );
    final rootNav = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 24),
            Expanded(child: Text('正在重新克隆仓库…')),
          ],
        ),
      ),
    );
    try {
      await GitSyncService().deleteRepo(
        widget.repoDir.path,
        reposRoot: widget.repoDir.parent.path,
      );
      await GitSyncService().clone(
        repo: info,
        parentDir: widget.repoDir.parent,
      );
      RepoMeta.writeClone(
        widget.repoDir.path,
        url: url,
        branch: GitSyncService.readHeadBranch(widget.repoDir.path),
      );
      await _refresh();
    } on Exception catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('重新克隆失败: $e')));
      }
    } finally {
      if (rootNav.canPop()) rootNav.pop();
    }
  }
}
