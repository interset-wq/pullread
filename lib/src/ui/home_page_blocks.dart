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

/// 克隆仓库的对话框与地址解析：仓库地址输入、远端分支选择、
/// 剪贴板快速导入与克隆进度/取消。方法仍属于 [_HomePageState]。
extension _HomePageCloneDialog on _HomePageState {
  /// 克隆对话框里选远端分支：先解析地址，再联网列出远端分支让用户选择。
  /// 选「使用默认分支」清空输入框；取消不改动。
  Future<void> _chooseRemoteBranch(
    TextEditingController urlCtrl,
    TextEditingController branchCtrl,
  ) async {
    final prefs = AppPrefs.instance;
    final rawUrl = urlCtrl.text.trim();
    final url = prefs == null ? rawUrl : _resolveCloneUrl(rawUrl, prefs);
    if (url == null || url.isEmpty || parseRepoUrl(url) == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先填写有效的仓库地址')),
        );
      }
      return;
    }
    final future = GitSyncService().listRemoteBranches(url: url);
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('选择分支'),
        content: SizedBox(
          width: double.maxFinite,
          child: FutureBuilder<List<String>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Text('${snapshot.error}');
              }
              final branches = snapshot.data ?? const <String>[];
              if (branches.isEmpty) {
                return const Text('远端没有可选分支');
              }
              return ListView(
                shrinkWrap: true,
                children: [
                  for (final branch in branches)
                    ListTile(
                      leading: const Icon(Icons.alt_route),
                      title: Text(branch),
                      onTap: () => Navigator.pop(dialogContext, branch),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ''),
            child: const Text('使用默认分支'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    branchCtrl.text = picked;
  }

  /// 解析克隆输入：完整 URL 原样返回；
  /// `owner/repo` / `repo` 按设置的默认平台与用户名拼接完整地址。
  String? _resolveCloneUrl(String input, AppPrefs prefs) {
    final v = input.trim();
    if (v.isEmpty) return null;
    if (v.startsWith('http://') || v.startsWith('https://')) return v;
    final parts = v.split('/').where((e) => e.isNotEmpty).toList();
    final owner = switch (parts.length) {
      2 => parts[0],
      1 => prefs.defaultOwner,
      _ => null,
    };
    final repo = parts.last;
    if (owner == null || owner.isEmpty || repo.isEmpty) return null;
    // 「其他」平台没有可拼接的域名（自建 Gitea 等必须给完整 URL）
    if (prefs.platform.webBase.isEmpty) return null;
    return '${prefs.platform.webBase}/$owner/$repo.git';
  }

  /// 仓库地址匹配（剪贴板快速导入）：任意域名下的 `host/owner/repo`，
  /// 不限于内置平台——自建 Gitea / GitLab 的完整 URL 也能直接导入。
  static final RegExp _repoUrlRegExp = RegExp(
    r'https?://(?:www\.)?[^\s/]+/[\w.\-]+/[\w.\-]+',
    caseSensitive: false,
  );

  /// 剪贴板快速导入（剪贴板导入）：克隆页打开时读取剪贴板，
  /// 内容是仓库地址（完整 URL 或 `owner/repo` 短格式）则自动填充；
  /// 识别失败静默不打扰。
  Future<void> _prefillFromClipboard(TextEditingController ctrl) async {
    try {
      final text = (await Clipboard.getData('text/plain'))?.text?.trim();
      if (text == null || text.isEmpty || text.length > 500) return;
      final isUrl = text.startsWith('http://') || text.startsWith('https://');
      final ok = isUrl
          ? _repoUrlRegExp.hasMatch(text)
          : RegExp(r'^[\w.\-]+/[\w.\-]+$').hasMatch(text);
      if (!ok) return;
      ctrl.text = text;
    } catch (_) {
      // 剪贴板不可用（部分设备权限受限）时静默跳过
    }
  }

  Future<void> _showCloneDialog() async {
    final urlCtrl = TextEditingController();
    final branchCtrl = TextEditingController();
    final prefs = AppPrefs.instance;
    unawaited(_prefillFromClipboard(urlCtrl));
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加仓库'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: '仓库地址',
                hintText: 'notes · owner/notes · https://…',
                helperText: prefs == null
                    ? null
                    : '仅输仓库名时按 ${prefs.platform.displayName} / '
                          '${prefs.defaultOwner.isEmpty ? '<默认用户名>' : prefs.defaultOwner} 拼接'
                          '（可在设置中修改）',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('clone-branch-field'),
              controller: branchCtrl,
              decoration: InputDecoration(
                labelText: '分支（可选）',
                hintText: '留空使用远端默认分支',
                suffixIcon: IconButton(
                  tooltip: '选择远端分支',
                  icon: const Icon(Icons.alt_route),
                  onPressed: () => _chooseRemoteBranch(urlCtrl, branchCtrl),
                ),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('克隆'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;

    final url = prefs == null
        ? urlCtrl.text.trim()
        : _resolveCloneUrl(urlCtrl.text, prefs);
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '无法解析地址：可输入完整 URL、用户名/仓库名，'
            '或在设置中先填写默认用户名',
          ),
        ),
      );
      return;
    }
    final parsed = parseRepoUrl(url);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '无法识别仓库地址：仓库名不能为空、不能以点开头，'
            '也不能包含路径分隔符等非法字符',
          ),
        ),
      );
      return;
    }
    final branchInput = branchCtrl.text.trim();
    if (branchInput.isNotEmpty &&
        !GitSyncService.isSafeBranchName(branchInput)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('分支名不合法：不能包含空格、.. 或路径特殊字符')),
      );
      return;
    }
    final info = RepoInfo(
      platform: guessPlatform(url),
      owner: parsed.owner,
      name: parsed.name,
      cloneUrl: url,
    );
    _setCloning(true);
    final rootNav = Navigator.of(context, rootNavigator: true);
    var busyClosed = false;
    void closeBusy() {
      if (busyClosed) return;
      busyClosed = true;
      rootNav.pop();
    }

    // 进度对话框：对象传输阶段显示百分比与已下载体积，可取消
    final cancelToken = CloneCancelToken();
    final progress = ValueNotifier<CloneProgress?>(null);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          content: ValueListenableBuilder<CloneProgress?>(
            valueListenable: progress,
            builder: (dialogContext, p, _) {
              final fraction = p?.fraction;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('正在克隆仓库…'),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: fraction),
                  const SizedBox(height: 8),
                  Text(
                    p == null
                        ? '连接中…'
                        : fraction == null
                        ? formatBytes(p.receivedBytes)
                        : '${p.receivedObjects} / ${p.totalObjects} 个对象 · '
                              '${formatBytes(p.receivedBytes)}',
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: cancelToken.cancel,
                      child: const Text('取消'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    try {
      await _sync.clone(
        repo: info,
        parentDir: await _reposRoot,
        onProgress: (p) {
          if (!busyClosed) progress.value = p;
        },
        cancelToken: cancelToken,
      );
      final root = await _reposRoot;
      final clonePath = '${root.path}${Platform.pathSeparator}${info.name}';
      // 克隆始终先检出远端 HEAD（不传 checkoutBranch）；用户选了别的分支时
      // 再用既有的 switchBranch 切换。切换失败保留已克隆仓库并提示。
      var branch = GitSyncService.readHeadBranch(clonePath);
      String? switchError;
      if (branchInput.isNotEmpty && branchInput != branch) {
        try {
          await GitSyncService().switchBranch(
            repoDir: Directory(clonePath),
            branch: branchInput,
          );
          branch = GitSyncService.readHeadBranch(clonePath) ?? branchInput;
        } on Object catch (e) {
          switchError = '$e';
        }
      }
      RepoMeta.writeClone(clonePath, url: url, branch: branch);
      await _loadRepos();
      closeBusy();
      if (switchError != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '已克隆，但切换到分支“$branchInput”失败：$switchError'
              '（当前为 ${branch ?? '默认分支'}）',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } on TimeoutException {
      closeBusy();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('克隆超时：请检查手机网络（Wi-Fi DNS / 移动数据）后重试'),
            duration: Duration(seconds: 6),
          ),
        );
      }
    } on SyncException catch (e) {
      closeBusy();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message == '已取消克隆' ? '已取消克隆' : '克隆失败: $e'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      if (e.message == '已取消克隆') {
        // 孤儿 isolate 会在原生克隆自然返回后退出；在后台等它清理完
        // 半成品目录再刷新列表，不阻塞 UI（加号按钮由 finally 立即复位，
        // 重试克隆前 clone() 也会隐式等待清理完成）
        unawaited(() async {
          final root = await _reposRoot;
          await GitSyncService.waitForCleanup(
            '${root.path}${Platform.pathSeparator}${info.name}',
          );
          if (mounted) await _loadRepos();
        }());
      }
    } on Exception catch (e) {
      closeBusy();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('克隆失败: $e')));
      }
    } finally {
      _setCloning(false);
    }
  }
}
