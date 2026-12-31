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

/// Persisted sync failure banner shown on repository pages until resolved.
class _SyncIssueBanner extends StatelessWidget {
  const _SyncIssueBanner({
    required this.issue,
    required this.onRetry,
    required this.onReclone,
    required this.onDismiss,
  });

  final SyncIssue issue;
  final VoidCallback onRetry;
  final VoidCallback onReclone;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final foreground = theme.colorScheme.onErrorContainer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        key: const ValueKey('repo-sync-issue-banner'),
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                issue.diverged ? Icons.sync_problem : Icons.error_outline,
                size: 20,
                color: foreground,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings(
                        issue.diverged
                            ? 'repo.syncConflictTitle'
                            : 'repo.syncFailedTitle',
                      ),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      issue.message,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 2,
                      children: [
                        if (issue.diverged)
                          TextButton(
                            onPressed: onReclone,
                            child: Text(strings('repo.syncReclone')),
                          )
                        else
                          TextButton(
                            onPressed: onRetry,
                            child: Text(strings('repo.syncRetry')),
                          ),
                        TextButton(
                          onPressed: onDismiss,
                          child: Text(strings('repo.syncDismiss')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 断链清单：按来源文件分组展示，可一键复制。
class _BrokenLinksSheet extends StatelessWidget {
  const _BrokenLinksSheet({required this.broken});

  final List<BrokenLink> broken;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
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
                    broken.isEmpty
                        ? strings('repo.brokenLinksNone')
                        : strings(
                            'repo.brokenLinksCount',
                            args: {'count': broken.length},
                          ),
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
                          SnackBar(
                            content: Text(strings('repo.brokenLinksCopied')),
                          ),
                        );
                      }
                    },
                    child: Text(strings('repo.copyList')),
                  ),
                IconButton(
                  tooltip: strings('common.close'),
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
                      strings('repo.brokenLinksEmptyHint'),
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
      setState(() => _error = context.s('repo.invalidFileName'));
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: strings('repo.fileName'),
          hintText: strings('repo.fileNameHint'),
          suffixText: '.md',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings('common.cancel')),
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
    final strings = context.strings;
    RepoBranches info;
    try {
      info = await GitSyncService().listBranches(
        repoDir: widget.repoDir,
        strings: strings,
      );
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings('repo.branchLoadFailed', args: {'error': e})),
        ),
      );
      return;
    }
    if (!mounted) return;
    if (info.branches.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings('repo.noBranches'))),
      );
      return;
    }
    final theme = Theme.of(context);
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final dialogStrings = dialogContext.strings;
        return AlertDialog(
          title: Text(dialogStrings('repo.switchBranch')),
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
                    subtitle: b == info.current
                        ? Text(dialogStrings('repo.currentBranch'))
                        : null,
                    onTap: () => Navigator.pop(dialogContext, b),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(dialogStrings('common.cancel')),
            ),
          ],
        );
      },
    );
    if (selected == null || selected == info.current) return;
    if (!mounted) return;
    try {
      await runWithPullProgress<void>(
        context,
        title: strings('repo.switchingBranch'),
        action: (_) async {
          await GitSyncService().switchBranch(
            repoDir: widget.repoDir,
            branch: selected,
            strings: strings,
          );
        },
      );
    } on SyncException catch (e) {
      AppLog.instance.warn(
        'branch',
        'Switch branch failed: ${widget.repoDir.path} -> $selected',
        details: '$e',
      );
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    } on Object catch (e, st) {
      AppLog.instance.warn(
        'branch',
        'Switch branch error: ${widget.repoDir.path} -> $selected',
        details: '$e\n$st',
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings('repo.branchSwitchFailed', args: {'error': e})),
        ),
      );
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
        content: Text(
          strings('repo.branchSwitched', args: {'branch': selected}),
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  /// Shows the current `origin` URL and lets the reader switch to a mirror.
  /// The local Git config and the repository `.meta` source stay in sync.
  Future<void> _editRemoteUrl() async {
    final strings = context.strings;
    final repoRoot = widget.repoDir.path;
    final gitUrl = GitSyncService.readRemoteUrl(repoRoot);
    final metaUrl = RepoMeta.read(repoRoot)?.url ?? '';
    final current = gitUrl.isNotEmpty ? gitUrl : metaUrl;
    final updated = await showRemoteUrlDialog(
      context,
      initialUrl: current,
      onSave: (url) async {
        GitSyncService.setRemoteUrl(repoDir: widget.repoDir, url: url);
        RepoMeta.setUrl(repoRoot, url);
      },
    );
    if (updated == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(strings('repo.remoteUpdated')),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// 预缓存笔记中的远程图片到本地磁盘缓存（离线可读）。
  Future<void> _precacheImages() async {
    final scanner = _scanner;
    await showImagePrefetchDialog(
      context,
      repoRoot: widget.repoDir.path,
      useDefaults: scanner.useDefaults,
      customRules: scanner.customRules,
    );
  }

  bool get _isOpenedFilesFolder => isOpenedFilesFolder(widget.repoDir.path);

  bool get _showSyncAction => !_isOpenedFilesFolder;

  bool get _canCreateLocalNote =>
      LocalFolderService.isLocalMirror(widget.repoDir.path) &&
      !_isOpenedFilesFolder;

  String _repoPageTitle(AppStrings strings) {
    if (widget.subPath.isNotEmpty) return widget.subPath.split('/').last;
    if (_isOpenedFilesFolder) return strings('loose.folderTitle');
    return widget.repoDir.path.split(Platform.pathSeparator).last;
  }

  Future<void> _pull() async {
    final strings = context.strings;
    // Opened files are local copies; refreshing rescans them without a source.
    if (_isOpenedFilesFolder) {
      await _refresh();
      return;
    }
    // 本地文件夹镜像：没有 git 远端，「同步」= 重新镜像授权文件夹的最新内容
    if (LocalFolderService.isLocalMirror(widget.repoDir.path)) {
      final folder = await LocalFolderService.matchMirror(widget.repoDir.path);
      if (folder == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings('repo.localFolderRemoved'))),
          );
        }
        return;
      }
      try {
        await LocalFolderService.syncFolder(folder);
        await _refresh();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(strings('home.refreshed')),
              duration: const Duration(seconds: 1),
            ),
          );
        }
      } on Object catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(strings('home.refreshFailure', args: {'error': e})),
            ),
          );
        }
      }
      return;
    }
    final credential = await credentialForRepo(widget.repoDir.path);
    if (!mounted) return;
    final repoName = widget.repoDir.path.split(Platform.pathSeparator).last;
    try {
      final outcome = await runWithPullProgress<PullOutcome>(
        context,
        title: strings('repo.pullingTitle'),
        action: (onProgress) => GitSyncService().pull(
          repoDir: widget.repoDir,
          credential: credential,
          strings: strings,
          onProgress: (p) => onProgress(
            strings('repo.pullingDetail', args: {'name': repoName}),
            p,
          ),
        ),
      );
      RepoMeta.touchSynced(widget.repoDir.path);
      if (outcome.result != PullResult.upToDate) {
        // 记录本次 pull 带来的新增/修改，供列表打标（打开文件后清除）
        RepoMeta.setRecentChanges(
          widget.repoDir.path,
          outcome.changes,
          fromCommit: outcome.fromCommit,
          toCommit: outcome.toCommit,
        );
      }
      _loadRecentChanges();
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              outcome.result == PullResult.upToDate
                  ? strings('repo.upToDate')
                  : strings(
                      'repo.updatedFiles',
                      args: {'count': outcome.changes.length},
                    ),
            ),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } on SyncException catch (e, st) {
      AppLog.instance.error(
        'sync',
        'Pull failed: ${widget.repoDir.path}',
        error: e,
        stackTrace: st,
      );
      RepoMeta.recordSyncFailure(
        widget.repoDir.path,
        message: e.message,
        diverged: e.diverged,
      );
      if (!mounted) return;
      _loadRecentChanges();
      if (e.diverged) {
        // 远端改写了提交历史，本地永远无法 fast-forward：询问是否重新克隆
        await _offerReclone();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings('repo.syncFailed', args: {'error': e})),
          ),
        );
      }
    } on Exception catch (e, st) {
      AppLog.instance.error(
        'sync',
        'Pull error: ${widget.repoDir.path}',
        error: e,
        stackTrace: st,
      );
      RepoMeta.recordSyncFailure(
        widget.repoDir.path,
        message: '$e',
        diverged: false,
      );
      if (mounted) {
        _loadRecentChanges();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings('repo.syncFailed', args: {'error': e})),
          ),
        );
      }
    }
  }

  /// 历史分叉时询问是否重新克隆：删除本地仓库后按 RepoMeta 记录的来源
  /// 重新下载。阅读进度、收藏、更新标记都存在仓库外的 meta 里，不受影响。
  Future<void> _offerReclone({int behind = 0}) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final strings = dialogContext.strings;
        return AlertDialog(
          title: Text(strings('repo.recloneTitle')),
          content: Text(
            behind > 0
                ? strings('repo.recloneBodyBehind', args: {'behind': behind})
                : strings('repo.recloneBody'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings('repo.later')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings('repo.reclone')),
            ),
          ],
        );
      },
    );
    if (go == true && mounted) await _reclone();
  }

  /// 删除本地仓库目录并按原 URL 重新克隆（进度/收藏等元数据保留）。
  ///
  /// 非阻塞：确认后立即关闭弹窗，删除与克隆在后台 isolate 执行，进度同步到
  /// 系统通知与页面顶部横幅；完成后首页自动刷新。重新克隆期间本地内容暂时
  /// 不可读，先清空当前列表避免点到已被删除的旧文件。
  Future<void> _reclone() async {
    final strings = context.strings;
    final repoPath = widget.repoDir.path;
    final parent = widget.repoDir.parent;
    final meta = RepoMeta.read(repoPath);
    final url = meta?.url;
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(strings('repo.missingOrigin'))));
      return;
    }
    final sanitizedUrl = stripUrlUserInfo(url);
    GitCredential? credential;
    final credentialId = meta?.credentialId;
    if (credentialId != null && credentialId.isNotEmpty) {
      final stored = await GitCredentialStore.lookup(credentialId);
      if (stored == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.s('repo.missingCredential'))),
          );
        }
        return;
      }
      // Ignore a token/key saved for a different host after a remote switch.
      credential = credentialMatchesUrl(stored, sanitizedUrl) ? stored : null;
    }
    if (!mounted) return;
    final cloneTasks = CloneTaskController.instance;
    if (cloneTasks.isCloning) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(strings('repo.cloneBusy'))));
      return;
    }
    final name = repoPath.split(Platform.pathSeparator).last;
    var owner = '';
    try {
      final segments = Uri.parse(sanitizedUrl).path.split('/')
        ..removeWhere((s) => s.isEmpty);
      if (segments.length >= 2) owner = segments[segments.length - 2];
    } on Object {
      // 解析失败时 owner 留空，仅影响展示
    }
    final info = RepoInfo(
      platform: guessPlatform(sanitizedUrl),
      owner: owner,
      name: name,
      cloneUrl: sanitizedUrl,
      isPrivate: credential != null,
    );
    final messenger = ScaffoldMessenger.of(context);
    final cancelToken = CloneCancelToken();
    final task = cloneTasks.begin(
      repoName: name,
      cancelToken: cancelToken,
      strings: strings,
      initialDetail: strings('repo.preparingReclone'),
    );
    _clearSearch();
    _clearNotesForReclone();
    messenger.showSnackBar(
      SnackBar(
        content: Text(strings('repo.recloneStarted')),
        duration: const Duration(seconds: 2),
      ),
    );
    try {
      await task.setStage(strings('repo.deletingLocal'), cancellable: false);
      await GitSyncService().deleteRepo(
        repoPath,
        reposRoot: parent.path,
        strings: strings,
      );
      if (task.isCancelled) throw const SyncException('已取消克隆');
      await task.setStage(strings('repo.connectingRemote'), cancellable: true);
      await GitSyncService().clone(
        repo: info,
        parentDir: parent,
        credential: credential,
        onProgress: task.updateProgress,
        cancelToken: cancelToken,
        strings: strings,
      );
      if (task.isCancelled) {
        await GitSyncService().deleteRepo(
          repoPath,
          reposRoot: parent.path,
          strings: strings,
        );
        throw const SyncException('已取消克隆');
      }
      await task.setStage(strings('repo.checkingOut'), cancellable: false);
      RepoMeta.writeClone(
        repoPath,
        url: sanitizedUrl,
        branch: GitSyncService.readHeadBranch(repoPath),
        credentialId: credential?.id,
      );
      if (mounted) _loadRecentChanges();
      await task.finish(kind: CloneFinishKind.success);
      cloneTasks.markReposChanged();
      if (mounted) await _refresh();
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings('repo.recloned', args: {'name': name})),
          duration: const Duration(seconds: 2),
        ),
      );
    } on SyncException catch (e, st) {
      final cancelled = e.message == '已取消克隆';
      if (cancelled) {
        AppLog.instance.info('clone', 'Re-clone cancelled: $name');
      } else {
        AppLog.instance.error(
          'clone',
          'Re-clone failed: $name',
          error: e,
          stackTrace: st,
        );
      }
      await task.finish(
        kind: cancelled ? CloneFinishKind.cancelled : CloneFinishKind.failed,
        message: cancelled ? null : e.message,
      );
      if (cancelled) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('repo.recloneCancelled')),
            duration: const Duration(seconds: 5),
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('repo.recloneFailed', args: {'error': e})),
          ),
        );
      }
      unawaited(() async {
        await GitSyncService.waitForCleanup(repoPath);
        cloneTasks.markReposChanged();
      }());
    } on Exception catch (e, st) {
      AppLog.instance.error(
        'clone',
        'Re-clone error: $name',
        error: e,
        stackTrace: st,
      );
      await task.finish(kind: CloneFinishKind.failed, message: '$e');
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings('repo.recloneFailed', args: {'error': e})),
        ),
      );
      unawaited(() async {
        await GitSyncService.waitForCleanup(repoPath);
        cloneTasks.markReposChanged();
      }());
    } finally {
      await task.finish(
        kind: CloneFinishKind.failed,
        message: strings('repo.recloneFailedShort'),
      );
    }
  }
}

/// 仓库能力提示与仓库内检测到的电子书卡片。
extension _RepoPageBookHelpers on _RepoPageState {
  /// 后台检测子模块/LFS 提示；失败静默忽略，不影响文件列表。
  Future<void> _loadCapabilities() async {
    final root = widget.repoDir.path;
    try {
      final caps = await detectRepoCapabilitiesInBackground(root);
      if (mounted) _setStateInPart(() => _capabilities = caps);
    } on Object {
      // 只读提示属于增强信息，检测失败时保持空提示
    }
  }

  /// 仓库能力提示条：未初始化子模块与 Git LFS。
  Widget _buildCapabilityHints(ThemeData theme) {
    final caps = _capabilities;
    if (!caps.hasNotices) return const SizedBox.shrink();
    final strings = context.strings;
    final hints = <Widget>[];
    if (caps.uninitializedSubmodules.isNotEmpty) {
      final subs = caps.uninitializedSubmodules;
      final shown = subs.take(3).join(strings('repo.listSeparator'));
      final more = subs.length > 3
          ? strings('repo.submoduleMore', args: {'count': subs.length})
          : '';
      hints.add(
        _capabilityHint(
          key: const ValueKey('repo-submodule-hint'),
          theme: theme,
          icon: Icons.account_tree_outlined,
          text: strings(
            'repo.capabilitySubmoduleHint',
            args: {'count': subs.length, 'shown': shown, 'more': more},
          ),
          onTap: () => showSubmoduleGuidanceDialog(context, caps),
        ),
      );
    }
    if (caps.usesLfs) {
      hints.add(
        _capabilityHint(
          key: const ValueKey('repo-lfs-hint'),
          theme: theme,
          icon: Icons.cloud_off_outlined,
          text: strings('repo.capabilityLfsHint'),
          onTap: () => showLfsGuidanceDialog(context),
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Column(mainAxisSize: MainAxisSize.min, children: hints),
    );
  }

  Widget _capabilityHint({
    required Key key,
    required ThemeData theme,
    required IconData icon,
    required String text,
    VoidCallback? onTap,
  }) {
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: theme.colorScheme.secondaryContainer.withAlpha(140),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.info_outline,
                    size: 16,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 上次 pull 之后新增/修改且尚未打开过的文件（path → 'a'/'m'）。
  void _loadRecentChanges() {
    _setStateInPart(() {
      _recentChanges = RepoMeta.readRecentChanges(widget.repoDir.path);
      _syncIssue = RepoMeta.readSyncIssue(widget.repoDir.path);
    });
  }

  /// Opens a detected book reader; returning refreshes shelf state.
  Future<void> _openDetectedBook(BookRoot book) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BookReaderPage(
          repoRoot: widget.repoDir.path,
          rootPath: book.path,
          files: _allNotes,
        ),
      ),
    );
    if (mounted) _setStateInPart(() {});
  }

  /// Materializes a detected book into the user's shelf.
  Future<void> _addDetectedBook(BookRoot book) async {
    final added = BookShelf.addDetected(
      widget.repoDir.path,
      book,
      files: _allNotes,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (added == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(context.s('books.addFailed'))),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            context.s('books.addedToShelf', args: {'title': added.title}),
          ),
        ),
      );
    }
    _setStateInPart(() {});
  }

  Widget _buildDetectedBooks(ThemeData theme) {
    final prefs = AppPrefs.instance;
    if (prefs == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) => prefs.showRepoBooks
          ? _buildDetectedBookCards(theme)
          : const SizedBox.shrink(),
    );
  }

  Widget _buildDetectedBookCards(ThemeData theme) {
    if (_bookCandidates.isEmpty) return const SizedBox.shrink();
    final repoName = widget.repoDir.path.split(Platform.pathSeparator).last;
    final shelvedRoots = {
      for (final book in UserBookStore.read(widget.repoDir.path))
        BookOutlineReader.normalizeRoot(book.rootPath),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              context.s('books.inRepoSection'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final cardWidth = math.min(constraints.maxWidth - 32, 380.0);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final book in _bookCandidates)
                      SizedBox(
                        width: cardWidth,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: BookCandidateCard(
                            book: book,
                            repoRoot: widget.repoDir.path,
                            repoName: repoName,
                            showRepo: false,
                            onTap: () => _openDetectedBook(book),
                            onAdd:
                                shelvedRoots.contains(
                                  BookOutlineReader.normalizeRoot(book.path),
                                )
                                ? null
                                : () => _addDetectedBook(book),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
