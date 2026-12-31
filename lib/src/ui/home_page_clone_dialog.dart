part of 'home_page.dart';

/// 克隆仓库的对话框与地址解析：仓库地址输入、远端分支选择、
/// 剪贴板快速导入与克隆进度/取消。方法仍属于 [_HomePageState]。
extension _HomePageCloneDialog on _HomePageState {
  /// 克隆对话框里选远端分支：先解析地址，再联网列出远端分支让用户选择。
  /// 选「使用默认分支」清空输入框；取消不改动。
  Future<void> _chooseRemoteBranch(
    TextEditingController urlCtrl,
    TextEditingController branchCtrl,
  ) async {
    final strings = context.strings;
    final prefs = AppPrefs.instance;
    final url = _resolveCloneUrl(urlCtrl.text.trim(), prefs);
    if (url == null ||
        url.isEmpty ||
        urlHasUserInfo(url) ||
        parseRepoUrl(url) == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.s('clone.invalidUrl'))));
      }
      return;
    }
    final platform = guessPlatform(url);
    final credential = await GitCredentialStore.lookupForUrl(
      url: url,
      platform: platform,
    );
    if (isSshUrl(url) && credential == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.s('clone.sshKeyRequired'))),
        );
      }
      return;
    }
    final future = GitSyncService().listRemoteBranches(
      url: stripUrlUserInfo(url),
      credential: credential,
      strings: strings,
    );
    if (!mounted) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.s('clone.branchPickerTitle')),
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
                return Text(context.s('clone.noRemoteBranches'));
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
            child: Text(dialogContext.s('clone.useDefaultBranch')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.s('common.cancel')),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    branchCtrl.text = picked;
  }

  /// 解析克隆输入：完整 URL 原样返回（GitHub SSH 走内置 443 地址）；
  /// `owner/repo` / `repo` 简写只按默认平台拼成 HTTPS 地址，绝不生成 SSH。
  String? _resolveCloneUrl(String input, AppPrefs? prefs) {
    final v = input.trim();
    if (v.isEmpty) return null;
    if (prefs != null) {
      return resolveCloneInput(
        v,
        platform: prefs.platform,
        defaultOwner: prefs.defaultOwner,
      );
    }
    final normalized = normalizeGitUrl(v);
    if (isSshUrl(normalized)) {
      return applyBuiltInSshEndpoint(normalized);
    }
    if (normalized.startsWith('http://') || normalized.startsWith('https://')) {
      return normalized;
    }
    return null;
  }

  void _openRepoSettings() {
    final prefs = AppPrefs.instance;
    if (prefs == null || !mounted) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => RepoSettingsPage(prefs: prefs)),
    );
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
  Future<void> _prefillFromClipboard(
    TextEditingController ctrl, {
    required bool Function() isActive,
  }) async {
    try {
      final text = (await Clipboard.getData('text/plain'))?.text?.trim();
      if (!isActive()) return;
      if (text == null || text.isEmpty || text.length > 500) return;
      final isHttpUrl =
          (text.startsWith('http://') || text.startsWith('https://')) &&
          _repoUrlRegExp.hasMatch(text);
      final isSsh = isSshUrl(text) && parseRepoUrl(text) != null;
      final isShort = RegExp(r'^[\w.\-]+/[\w.\-]+$').hasMatch(text);
      if (!isHttpUrl && !isSsh && !isShort) return;
      ctrl.text = isHttpUrl || isShort ? text : normalizeGitUrl(text);
    } catch (_) {
      // 剪贴板不可用（部分设备权限受限）时静默跳过
    }
  }

  Future<void> _showCloneDialog() async {
    final urlCtrl = TextEditingController();
    final branchCtrl = TextEditingController();
    final prefs = AppPrefs.instance;
    var dialogActive = true;
    String? urlErrorKey;
    String? branchErrorKey;
    unawaited(_prefillFromClipboard(urlCtrl, isActive: () => dialogActive));
    final ok = await showDialogWithControllers<bool>(
      context: context,
      controllers: [urlCtrl, branchCtrl],
      builder: (dialogContext) {
        final strings = dialogContext.strings;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(strings('clone.title')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: urlCtrl,
                    keyboardType: TextInputType.url,
                    onChanged: (_) {
                      if (urlErrorKey != null) {
                        setDialogState(() => urlErrorKey = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: strings('clone.urlLabel'),
                      hintText: strings('clone.urlHint'),
                      helperText: prefs == null
                          ? null
                          : strings(
                              'clone.urlHelper',
                              args: {
                                'platform': prefs.platform.label(strings),
                                'owner': prefs.defaultOwner.isEmpty
                                    ? strings('clone.defaultOwnerPlaceholder')
                                    : prefs.defaultOwner,
                              },
                            ),
                      helperMaxLines: 3,
                      errorText: urlErrorKey == null
                          ? null
                          : strings(urlErrorKey!),
                      errorMaxLines: 3,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('clone-branch-field'),
                    controller: branchCtrl,
                    onChanged: (_) {
                      if (branchErrorKey != null) {
                        setDialogState(() => branchErrorKey = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: strings('clone.branchLabel'),
                      hintText: strings('clone.branchHint'),
                      errorText: branchErrorKey == null
                          ? null
                          : strings(branchErrorKey!),
                      suffixIcon: IconButton(
                        tooltip: strings('clone.chooseBranchTooltip'),
                        icon: const Icon(Icons.alt_route),
                        onPressed: () =>
                            _chooseRemoteBranch(urlCtrl, branchCtrl),
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: urlCtrl,
                    builder: (context, value, _) {
                      final resolved = _resolveCloneUrl(value.text, prefs);
                      final valid =
                          resolved != null &&
                          resolved.isNotEmpty &&
                          !urlHasUserInfo(resolved) &&
                          parseRepoUrl(resolved) != null;
                      if (!valid) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: CloneCredentialHint(
                          url: resolved,
                          onManageCredentials: prefs == null
                              ? null
                              : () {
                                  Navigator.of(dialogContext).pop(false);
                                  _openRepoSettings();
                                },
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(strings('common.cancel')),
              ),
              FilledButton(
                onPressed: () async {
                  final resolved = _resolveCloneUrl(urlCtrl.text.trim(), prefs);
                  if (resolved == null || resolved.isEmpty) {
                    setDialogState(() => urlErrorKey = 'clone.unresolvedUrl');
                    return;
                  }
                  if (urlHasUserInfo(resolved)) {
                    setDialogState(
                      () => urlErrorKey = 'clone.urlCredentialsForbidden',
                    );
                    return;
                  }
                  if (parseRepoUrl(resolved) == null) {
                    setDialogState(() => urlErrorKey = 'clone.invalidRepoUrl');
                    return;
                  }
                  final branch = branchCtrl.text.trim();
                  if (branch.isNotEmpty &&
                      !GitSyncService.isSafeBranchName(branch)) {
                    setDialogState(
                      () => branchErrorKey = 'clone.invalidBranch',
                    );
                    return;
                  }
                  if (isSshUrl(resolved)) {
                    final credential = await GitCredentialStore.lookupForUrl(
                      url: resolved,
                      platform: guessPlatform(resolved),
                    );
                    if (!context.mounted) return;
                    if (credential == null) {
                      setDialogState(
                        () => urlErrorKey = 'clone.sshKeyRequired',
                      );
                      return;
                    }
                  }
                  if (!context.mounted) return;
                  Navigator.pop(context, true);
                },
                child: Text(strings('clone.button')),
              ),
            ],
          ),
        );
      },
    );
    dialogActive = false;
    if (ok != true) return;
    if (!mounted) return;
    final strings = context.strings;
    final url = _resolveCloneUrl(urlCtrl.text.trim(), prefs);
    final branchInput = branchCtrl.text.trim();
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings('clone.unresolvedUrl'))));
      return;
    }
    if (urlHasUserInfo(url)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings('clone.urlCredentialsForbidden'))),
      );
      return;
    }
    final parsed = parseRepoUrl(url);
    if (parsed == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings('clone.invalidRepoUrl'))));
      return;
    }
    if (branchInput.isNotEmpty &&
        !GitSyncService.isSafeBranchName(branchInput)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings('clone.invalidBranch'))));
      return;
    }
    final platform = guessPlatform(url);
    final credential = await GitCredentialStore.lookupForUrl(
      url: url,
      platform: platform,
    );
    if (isSshUrl(url) && credential == null) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings('clone.sshKeyRequired')),
          action: prefs == null
              ? null
              : SnackBarAction(
                  label: strings('clone.openSettings'),
                  onPressed: _openRepoSettings,
                ),
        ),
      );
      return;
    }
    if (!mounted) return;
    final info = RepoInfo(
      platform: platform,
      owner: parsed.owner,
      name: parsed.name,
      cloneUrl: url,
      isPrivate: credential != null,
    );
    final cloneTasks = CloneTaskController.instance;
    if (cloneTasks.isCloning) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s('clone.busy'))));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final cancelToken = CloneCancelToken();
    final task = cloneTasks.begin(
      repoName: info.name,
      cancelToken: cancelToken,
      strings: strings,
    );
    // 非阻塞：对话框已关闭，克隆在后台 isolate 继续；进度显示在系统通知
    // 与首页顶部横幅，用户可继续浏览、阅读或离开应用。
    messenger.showSnackBar(
      SnackBar(
        content: Text(strings('clone.started', args: {'name': info.name})),
        duration: const Duration(seconds: 2),
      ),
    );
    try {
      final root = await _reposRoot;
      await _sync.clone(
        repo: info,
        parentDir: root,
        credential: credential,
        onProgress: task.updateProgress,
        cancelToken: cancelToken,
        strings: strings,
      );
      final clonePath = '${root.path}${Platform.pathSeparator}${info.name}';
      if (task.isCancelled) {
        await _sync.deleteRepo(
          clonePath,
          reposRoot: root.path,
          strings: strings,
        );
        throw const SyncException('已取消克隆');
      }
      await task.setStage(
        strings('clone.stageCheckingOut'),
        cancellable: false,
      );
      // 克隆始终先检出远端 HEAD（不传 checkoutBranch）；用户选了别的分支时
      // 再用既有的 switchBranch 切换。切换失败保留已克隆仓库并提示。
      var branch = GitSyncService.readHeadBranch(clonePath);
      String? switchError;
      if (branchInput.isNotEmpty && branchInput != branch) {
        try {
          await GitSyncService().switchBranch(
            repoDir: Directory(clonePath),
            branch: branchInput,
            strings: strings,
          );
          branch = GitSyncService.readHeadBranch(clonePath) ?? branchInput;
        } on Object catch (e, st) {
          switchError = '$e';
          AppLog.instance.warn(
            'clone',
            'Switch branch after clone failed: ${info.name} -> $branchInput',
            details: '$e\n$st',
          );
        }
      }
      RepoMeta.writeClone(
        clonePath,
        url: url,
        branch: branch,
        credentialId: credential?.id,
      );
      await BookIndex.refresh(clonePath);
      await _loadRepos();
      await task.finish(kind: CloneFinishKind.success);
      if (switchError != null && mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              strings(
                'clone.branchSwitchFailed',
                args: {
                  'branch': branchInput,
                  'error': switchError,
                  'current': branch ?? 'default',
                },
              ),
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      } else if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('clone.success', args: {'name': info.name})),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } on TimeoutException catch (e, st) {
      AppLog.instance.warn(
        'clone',
        'Clone timed out: ${info.name}',
        details: '$e\n$st',
      );
      await task.finish(
        kind: CloneFinishKind.failed,
        message: strings('clone.timeout'),
      );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('clone.timeout')),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    } on SyncException catch (e, st) {
      final cancelled = e.message == '已取消克隆';
      if (cancelled) {
        AppLog.instance.info('clone', 'Clone cancelled: ${info.name}');
      } else {
        AppLog.instance.error(
          'clone',
          'Clone failed: ${info.name}',
          error: e,
          stackTrace: st,
        );
      }
      await task.finish(
        kind: cancelled ? CloneFinishKind.cancelled : CloneFinishKind.failed,
        message: cancelled ? null : e.message,
      );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              cancelled
                  ? strings('clone.cancelled')
                  : strings('clone.failed', args: {'message': e.message}),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      if (cancelled) {
        // 孤儿 isolate 会在原生克隆自然返回后退出；在后台等它清理完
        // 半成品目录再刷新列表，不阻塞 UI（加号按钮由任务结束立即复位，
        // 重试克隆前 clone() 也会隐式等待清理完成）
        unawaited(() async {
          final root = await _reposRoot;
          await GitSyncService.waitForCleanup(
            '${root.path}${Platform.pathSeparator}${info.name}',
          );
          if (mounted) await _loadRepos();
        }());
      }
    } on Exception catch (e, st) {
      AppLog.instance.error(
        'clone',
        'Clone error: ${info.name}',
        error: e,
        stackTrace: st,
      );
      await task.finish(kind: CloneFinishKind.failed, message: '$e');
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('clone.failed', args: {'message': e})),
          ),
        );
      }
    } finally {
      await task.finish(
        kind: CloneFinishKind.failed,
        message: strings('clone.failed', args: {'message': ''}),
      );
    }
  }
}
