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
                      ? context.s(
                          'home.localSource',
                          args: {'name': entry.repoName},
                        )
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
    TextEditingController branchCtrl, {
    bool isPrivate = false,
    TextEditingController? usernameCtrl,
    TextEditingController? tokenCtrl,
    TextEditingController? sshKeyCtrl,
    TextEditingController? sshPassphraseCtrl,
  }) async {
    final strings = context.strings;
    final prefs = AppPrefs.instance;
    final rawUrl = urlCtrl.text.trim();
    final url = prefs == null
        ? normalizeGitUrl(rawUrl)
        : _resolveCloneUrl(rawUrl, prefs);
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
    GitCredential? credential;
    if (isSshUrl(url)) {
      final keyText = sshKeyCtrl?.text.trim() ?? '';
      if (keyText.isNotEmpty) {
        credential = buildSshCredential(
          url: url,
          privateKey: keyText,
          passphrase: sshPassphraseCtrl?.text ?? '',
        );
        if (credential == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.s('clone.sshKeyInvalid'))),
            );
          }
          return;
        }
      } else {
        credential = await GitCredentialStore.lookupForUrl(
          url: url,
          platform: platform,
        );
        if (credential == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.s('clone.sshKeyRequired'))),
            );
          }
          return;
        }
      }
    } else if (isPrivate) {
      final username = usernameCtrl?.text ?? '';
      final secret = tokenCtrl?.text ?? '';
      final entered = secret.trim();
      if (entered.isNotEmpty) {
        credential = buildGitCredential(
          url: url,
          platform: platform,
          username: username,
          secret: entered,
        );
        if (credential == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  context.s(
                    resolveGitUsername(platform: platform, input: username) ==
                            null
                        ? 'clone.usernameRequired'
                        : 'clone.tokenRequired',
                  ),
                ),
              ),
            );
          }
          return;
        }
      } else {
        credential = await GitCredentialStore.lookupForUrl(
          url: url,
          platform: platform,
          username: username,
        );
        if (credential == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.s('clone.tokenRequired'))),
            );
          }
          return;
        }
      }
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

  /// 解析克隆输入：完整 URL 原样返回；
  /// `owner/repo` / `repo` 按设置的默认平台与用户名拼接完整地址。
  String? _resolveCloneUrl(String input, AppPrefs prefs) {
    final v = input.trim();
    if (v.isEmpty) return null;
    if (v.startsWith('http://') || v.startsWith('https://') || isSshUrl(v)) {
      return normalizeGitUrl(v);
    }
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

  /// 导入 SSH 私钥文件（例如从文件管理器/下载目录选择的 id_ed25519）。
  Future<void> _importSshKeyFile(
    TextEditingController keyCtrl, {
    required bool Function() isActive,
  }) async {
    try {
      final picked = await openFile();
      if (picked == null || !mounted || !isActive()) return;
      final length = await picked.length();
      if (!mounted || !isActive()) return;
      if (length > 128 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.s('clone.sshKeyInvalid'))),
          );
        }
        return;
      }
      final text = await picked.readAsString();
      if (!mounted || !isActive()) return;
      if (!isLikelySshPrivateKey(text)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.s('clone.sshKeyInvalid'))),
          );
        }
        return;
      }
      keyCtrl.text = '${text.trim()}\n';
    } on Object {
      if (mounted && isActive()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.s('clone.sshKeyInvalid'))),
        );
      }
    }
  }

  Future<void> _showCloneDialog() async {
    final urlCtrl = TextEditingController();
    final branchCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    final sshKeyCtrl = TextEditingController();
    final sshPassphraseCtrl = TextEditingController();
    final prefs = AppPrefs.instance;
    var dialogActive = true;
    unawaited(_prefillFromClipboard(urlCtrl, isActive: () => dialogActive));
    var isPrivate = false;
    var rememberCredential = true;
    final ok = await showDialogWithControllers<bool>(
      context: context,
      controllers: [
        urlCtrl,
        branchCtrl,
        usernameCtrl,
        tokenCtrl,
        sshKeyCtrl,
        sshPassphraseCtrl,
      ],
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
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('clone-branch-field'),
                    controller: branchCtrl,
                    decoration: InputDecoration(
                      labelText: strings('clone.branchLabel'),
                      hintText: strings('clone.branchHint'),
                      suffixIcon: IconButton(
                        tooltip: strings('clone.chooseBranchTooltip'),
                        icon: const Icon(Icons.alt_route),
                        onPressed: () => _chooseRemoteBranch(
                          urlCtrl,
                          branchCtrl,
                          isPrivate: isPrivate,
                          usernameCtrl: usernameCtrl,
                          tokenCtrl: tokenCtrl,
                          sshKeyCtrl: sshKeyCtrl,
                          sshPassphraseCtrl: sshPassphraseCtrl,
                        ),
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: urlCtrl,
                    builder: (context, value, _) {
                      if (isSshUrl(value.text)) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: const ValueKey('clone-ssh-key-field'),
                              controller: sshKeyCtrl,
                              minLines: 2,
                              maxLines: 4,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                labelText: strings('clone.sshKey'),
                                helperText: strings('clone.sshKeyHelp'),
                                helperMaxLines: 4,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                OutlinedButton.icon(
                                  key: const ValueKey(
                                    'clone-ssh-import-button',
                                  ),
                                  onPressed: () async {
                                    await _importSshKeyFile(
                                      sshKeyCtrl,
                                      isActive: () => dialogActive,
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.file_open_outlined,
                                    size: 18,
                                  ),
                                  label: Text(strings('clone.sshImportKey')),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey(
                                    'clone-ssh-generate-button',
                                  ),
                                  onPressed: () async {
                                    final messenger = ScaffoldMessenger.of(
                                      context,
                                    );
                                    await generateSshKeyInto(
                                      sshKeyCtrl,
                                      messenger: messenger,
                                      strings: strings,
                                      isActive: () => dialogActive,
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.auto_awesome_outlined,
                                    size: 18,
                                  ),
                                  label: Text(strings('ssh.generate')),
                                ),
                              ],
                            ),
                            ValueListenableBuilder<TextEditingValue>(
                              valueListenable: sshKeyCtrl,
                              builder: (context, value, _) {
                                final publicKey =
                                    extractSshPublicKeyFromPrivateKey(
                                      value.text,
                                    );
                                if (publicKey == null) {
                                  return const SizedBox.shrink();
                                }
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: SshPublicKeyPreview(
                                    publicKey: publicKey,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              key: const ValueKey('clone-ssh-passphrase-field'),
                              controller: sshPassphraseCtrl,
                              obscureText: true,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                labelText: strings('clone.sshPassphrase'),
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            SwitchListTile(
                              key: const ValueKey('clone-remember-toggle'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(strings('clone.remember')),
                              subtitle: Text(strings('clone.rememberHelp')),
                              value: rememberCredential,
                              onChanged: (v) =>
                                  setDialogState(() => rememberCredential = v),
                            ),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SwitchListTile(
                            key: const ValueKey('clone-private-toggle'),
                            contentPadding: EdgeInsets.zero,
                            secondary: const Icon(Icons.lock_outline),
                            title: Text(strings('clone.privateToggle')),
                            subtitle: Text(strings('clone.privateHint')),
                            value: isPrivate,
                            onChanged: (v) =>
                                setDialogState(() => isPrivate = v),
                          ),
                          if (isPrivate) ...[
                            const SizedBox(height: 8),
                            TextField(
                              key: const ValueKey('clone-username-field'),
                              controller: usernameCtrl,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                labelText: strings('clone.username'),
                                helperText: strings('clone.usernameHint'),
                                helperMaxLines: 3,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              key: const ValueKey('clone-token-field'),
                              controller: tokenCtrl,
                              obscureText: true,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                labelText: strings('clone.token'),
                                helperText: strings('clone.tokenHelp'),
                                helperMaxLines: 3,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            SwitchListTile(
                              key: const ValueKey('clone-remember-toggle'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(strings('clone.remember')),
                              subtitle: Text(strings('clone.rememberHelp')),
                              value: rememberCredential,
                              onChanged: (v) =>
                                  setDialogState(() => rememberCredential = v),
                            ),
                          ],
                        ],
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
                onPressed: () {
                  final resolved = prefs == null
                      ? normalizeGitUrl(urlCtrl.text.trim())
                      : _resolveCloneUrl(urlCtrl.text.trim(), prefs);
                  if (resolved != null && isSshUrl(resolved)) {
                    final key = sshKeyCtrl.text.trim();
                    if (key.isNotEmpty && !isLikelySshPrivateKey(key)) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(content: Text(strings('clone.sshKeyInvalid'))),
                      );
                      return;
                    }
                  }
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
    final rawUrlInput = urlCtrl.text;
    final branchInput = branchCtrl.text.trim();
    final usernameInput = usernameCtrl.text;
    final tokenInput = tokenCtrl.text;
    final sshKeyInput = sshKeyCtrl.text.trim();
    final sshPassphraseInput = sshPassphraseCtrl.text;
    final privateRequested = isPrivate;
    final remember = rememberCredential;
    if (ok != true) return;
    if (!mounted) return;
    final strings = context.strings;

    final url = prefs == null
        ? rawUrlInput.trim()
        : _resolveCloneUrl(rawUrlInput, prefs);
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
    GitCredential? credential;
    if (isSshUrl(url)) {
      if (sshKeyInput.isNotEmpty) {
        credential = buildSshCredential(
          url: url,
          privateKey: sshKeyInput,
          passphrase: sshPassphraseInput,
        );
        if (credential == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings('clone.sshKeyInvalid'))),
          );
          return;
        }
      } else {
        credential = await GitCredentialStore.lookupForUrl(
          url: url,
          platform: platform,
        );
        if (credential == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.s('clone.sshKeyRequired'))),
          );
          return;
        }
      }
    } else if (privateRequested) {
      final enteredToken = tokenInput.trim();
      if (enteredToken.isNotEmpty) {
        credential = buildGitCredential(
          url: url,
          platform: platform,
          username: usernameInput,
          secret: enteredToken,
        );
        if (credential == null) {
          final key =
              resolveGitUsername(platform: platform, input: usernameInput) ==
                  null
              ? 'clone.usernameRequired'
              : 'clone.tokenRequired';
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(strings(key))));
          return;
        }
      } else {
        credential = await GitCredentialStore.lookupForUrl(
          url: url,
          platform: platform,
          username: usernameInput,
        );
        if (credential == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.s('clone.tokenRequired'))),
          );
          return;
        }
      }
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
      if (credential != null) {
        await GitCredentialStore.remember(credential, persist: remember);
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

/// 宽屏（横屏/平板）双栏布局与仓库/本地卡片的组装。方法仍属于
/// [_HomePageState]（part 文件共享私有成员）。
extension _HomePageLayout on _HomePageState {
  Widget _buildLandscape(
    BuildContext context,
    HomeTokens tokens,
    List<Directory> repos,
    List<LocalFolder> locals,
    _ContinueTarget? resume,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final leftWidth = (constraints.maxWidth * 0.36).clamp(340.0, 440.0);
        final rightWidth = constraints.maxWidth - leftWidth - 1;
        return SafeArea(
          top: true,
          child: Row(
            children: [
              SizedBox(
                width: leftWidth,
                child: _buildLeftPane(tokens, repos, locals, resume),
              ),
              Container(width: 1, color: tokens.heroDivider),
              Expanded(
                child: _buildRightPane(tokens, repos, locals, rightWidth - 56),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLeftPane(
    HomeTokens tokens,
    List<Directory> repos,
    List<LocalFolder> locals,
    _ContinueTarget? resume,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 16, 10),
          child: Row(
            children: [
              // 透明前景版：header 自带底色，不叠不透明方块图标
              SvgPicture.asset(
                'design/icons/icon_page_transparent.svg',
                width: 34,
                height: 34,
              ),
              const Spacer(),
              ..._headerActions(tokens, repos, locals, includeOverflow: false),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadRepos,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 96),
              children: [
                if (resume != null) ...[
                  HomeContinueHero(
                    title: resume.entry.fileName,
                    repo: _sourceLabel(resume.entry),
                    fraction: resume.fraction,
                    headingIndex: resume.headingIndex,
                    compact: true,
                    onTap: () => _openRecentEntry(resume.entry),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRightPane(
    HomeTokens tokens,
    List<Directory> repos,
    List<LocalFolder> locals,
    double contentWidth,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 20, 28, 0),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: math.min(contentWidth, 380),
                child: HomeSegmentedTabs(
                  repoCount: repos.length,
                  localCount: locals.length,
                  localSelected: _tab == _HomeTab.locals,
                  onChanged: _selectTab,
                ),
              ),
              const Spacer(),
              _buildOverflow(tokens, repos, locals),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 96),
              children: _tabContent(
                repos,
                locals,
                isTablet: true,
                contentWidth: contentWidth,
                landscape: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _tabContent(
    List<Directory> repos,
    List<LocalFolder> locals, {
    required bool isTablet,
    required double contentWidth,
    bool landscape = false,
  }) {
    final strings = context.strings;
    if (_tab == _HomeTab.repos) {
      if (repos.isEmpty) {
        return [
          HomeEmptyCard(
            title: strings('home.emptyReposTitle'),
            body: landscape
                ? strings('home.emptyReposBodyLandscape')
                : strings('home.emptyReposBodyPortrait'),
            icon: Icons.folder_special_outlined,
            actionLabel: strings('home.addRepo'),
            onAction: _showCloneDialog,
          ),
        ];
      }
      final single = repos.length == 1;
      if (isTablet && single) {
        final repo = repos.first;
        final children = <Widget>[_repoCard(repo, large: true)];
        if (landscape) {
          final hot = _hotDirectories(repo);
          if (hot.isNotEmpty) {
            children.add(const SizedBox(height: 20));
            children.add(
              HomeSectionHeader(title: strings('home.hotDirectories')),
            );
            children.add(const SizedBox(height: 10));
            children.add(
              _twoColumn(
                width: contentWidth,
                gap: 12,
                children: [
                  for (final dir in hot)
                    HomeHotDirectoryCard(
                      name: dir.name,
                      subtitle: strings(
                        'home.hotDirSubtitle',
                        args: {'count': dir.count, 'file': dir.recentFile},
                      ),
                      onTap: () => _openHotDirectory(repo, dir.name),
                    ),
                ],
              ),
            );
          }
          children.add(const SizedBox(height: 16));
          children.add(
            HomeEmptyCard(
              title: strings('home.moreToReadTitle'),
              body: strings('home.moreToReadBody'),
              icon: Icons.auto_stories_outlined,
              actionLabel: strings('home.addRepo'),
              onAction: _showCloneDialog,
            ),
          );
        }
        return children;
      }
      if (isTablet) {
        return [
          _twoColumn(
            width: contentWidth,
            gap: 10,
            children: [for (final repo in repos) _repoCard(repo, large: false)],
          ),
        ];
      }
      return [
        for (final repo in repos) ...[
          _repoCard(repo, large: false),
          const SizedBox(height: 10),
        ],
      ];
    }

    final children = <Widget>[];
    if (locals.isEmpty) {
      children.add(
        HomeEmptyCard(
          title: strings('home.emptyLocalsTitle'),
          body: strings('home.emptyLocalsBody'),
          icon: Icons.folder_open,
        ),
      );
      children.add(const SizedBox(height: 10));
    }
    if (isTablet && locals.isNotEmpty) {
      children.add(
        _twoColumn(
          width: contentWidth,
          gap: 10,
          children: [for (final folder in locals) _localCard(folder)],
        ),
      );
      children.add(const SizedBox(height: 10));
    } else {
      for (final folder in locals) {
        children.add(_localCard(folder));
        children.add(const SizedBox(height: 10));
      }
    }
    children.add(HomeAddLocalCard(onTap: _addLocalFolder));
    return children;
  }

  Widget _twoColumn({
    required double width,
    required double gap,
    required List<Widget> children,
  }) {
    final itemWidth = math.max(0.0, (width - gap) / 2);
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      alignment: WrapAlignment.start,
      children: [
        for (final child in children) SizedBox(width: itemWidth, child: child),
      ],
    );
  }

  HomeRepoCard _repoCard(Directory repo, {required bool large}) {
    final name = repo.path.split(Platform.pathSeparator).last;
    final meta = RepoMeta.read(repo.path);
    final issue = meta?.syncIssue;
    return HomeRepoCard(
      name: name,
      source: meta?.source,
      lastOpened: meta?.lastOpened,
      syncedAt: meta?.syncedAt,
      pinned: RepoMeta.isPinned(repo.path),
      fileCount: large ? NoteIndexCache.read(repo.path)?.length : null,
      large: large,
      syncIssue: issue == null
          ? null
          : context.s(
              issue.diverged ? 'home.syncConflictHint' : 'home.syncFailedHint',
            ),
      syncIssueConflict: issue?.diverged ?? false,
      onTap: () => _openRepo(repo),
      onTogglePin: () {
        RepoMeta.togglePin(repo.path);
        _loadRepos();
      },
      onDelete: () => _confirmDelete(repo),
    );
  }

  HomeLocalCard _localCard(LocalFolder folder) {
    final mirror = _mirrorFor(folder.name);
    return HomeLocalCard(
      name: folder.name,
      fileCount: mirror == null
          ? null
          : NoteIndexCache.read(mirror.path)?.length,
      onTap: () => _openLocal(folder),
      onRefresh: () => _syncLocal(folder),
      onRemove: () => _confirmRemoveLocal(folder),
    );
  }

  Directory? _mirrorFor(String name) {
    for (final dir in _localMirrors) {
      if (dir.path.split(Platform.pathSeparator).last == name) return dir;
    }
    return null;
  }

  String _sourceLabel(HomeRecentEntry entry) => entry.isLocal
      ? context.s('home.localSource', args: {'name': entry.repoName})
      : entry.repoName;

  /// 「继续阅读」候选：最近阅读里第一篇文章，且进度在 (2%, 98%) 之间
  /// （刚开始读的 0% 和已读完的不值得单独占一栏）。
  _ContinueTarget? _continueEntry(List<HomeRecentEntry> recents) {
    for (final entry in recents) {
      final (fraction, heading) = RepoMeta.readProgressInfo(
        entry.source.path,
        entry.relativePath,
      );
      if (fraction <= 0.02 || fraction >= 0.98) continue;
      final file = File(
        '${entry.source.path}${Platform.pathSeparator}'
        '${entry.relativePath.replaceAll('/', Platform.pathSeparator)}',
      );
      if (!file.existsSync()) continue;
      return _ContinueTarget(
        entry: entry,
        fraction: fraction,
        headingIndex: heading,
        remainingMinutes: estimateRemainingMinutes(
          file.statSync().size,
          fraction,
        ),
      );
    }
    return null;
  }

  List<_HotDirectory> _hotDirectories(Directory repo) {
    final files = NoteIndexCache.read(repo.path);
    if (files == null || files.isEmpty) return const [];
    final counts = <String, ({int count, String recent, DateTime modified})>{};
    for (final file in files) {
      final parts = file.relativePath.split('/');
      if (parts.length < 2 || parts.first.isEmpty) continue;
      final dir = parts.first;
      final base = parts.last;
      final prev = counts[dir];
      if (prev == null) {
        counts[dir] = (count: 1, recent: base, modified: file.modified);
      } else if (file.modified.isAfter(prev.modified)) {
        counts[dir] = (
          count: prev.count + 1,
          recent: base,
          modified: file.modified,
        );
      } else {
        counts[dir] = (
          count: prev.count + 1,
          recent: prev.recent,
          modified: prev.modified,
        );
      }
    }
    final dirs = [
      for (final entry in counts.entries)
        _HotDirectory(
          name: entry.key,
          count: entry.value.count,
          recentFile: entry.value.recent,
        ),
    ]..sort((a, b) => b.count.compareTo(a.count));
    return dirs.take(4).toList();
  }
}

/// 顶栏动作、溢出菜单与全局搜索入口。方法仍属于 [_HomePageState]
/// （part 文件共享私有成员）。
extension _HomePageChrome on _HomePageState {
  void _openGlobalSearch(List<Directory> repos, List<LocalFolder> locals) {
    if (repos.isEmpty && locals.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => GlobalSearchPage(repos: repos, locals: _localMirrors),
      ),
    );
  }

  AppBar _buildAppBar(
    HomeTokens tokens,
    List<Directory> repos,
    List<LocalFolder> locals,
  ) {
    return AppBar(
      backgroundColor: tokens.paper,
      surfaceTintColor: Colors.transparent,
      // 滚动后 header 与内容同色无边界，缺少区分度（用户反馈）：
      // 3dp scrolled 阴影明确「header 浮在内容之上」，静止时保持无边界
      scrolledUnderElevation: 3,
      elevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: tokens.icon),
      title: SvgPicture.asset(
        'design/icons/icon_page_transparent.svg',
        width: 34,
        height: 34,
      ),
      actions: _headerActions(tokens, repos, locals, includeOverflow: true),
    );
  }

  List<Widget> _headerActions(
    HomeTokens tokens,
    List<Directory> repos,
    List<LocalFolder> locals, {
    required bool includeOverflow,
  }) {
    final strings = context.strings;
    return [
      IconButton(
        tooltip: strings('home.searchAllTooltip'),
        icon: const Icon(Icons.search),
        onPressed: repos.isEmpty && locals.isEmpty
            ? null
            : () => _openGlobalSearch(repos, locals),
      ),
      IconButton(
        tooltip: strings('home.updatesInboxTooltip'),
        icon: Badge(
          isLabelVisible: _updateCount > 0,
          backgroundColor: tokens.red,
          textColor: Colors.white,
          label: Text(_updateCount > 99 ? '99+' : '$_updateCount'),
          child: const Icon(Icons.inbox_outlined),
        ),
        onPressed: (repos.isEmpty && locals.isEmpty) ? null : _openUpdates,
      ),
      if (_updatingAll)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      if (includeOverflow) _buildOverflow(tokens, repos, locals),
    ];
  }

  Widget _buildOverflow(
    HomeTokens tokens,
    List<Directory> repos,
    List<LocalFolder> locals,
  ) {
    final strings = context.strings;
    return PopupMenuButton<String>(
      tooltip: strings('common.more'),
      icon: Icon(Icons.more_vert, color: tokens.icon),
      onSelected: (value) {
        final prefs = AppPrefs.instance;
        switch (value) {
          case 'tags':
            _openTags(repos);
          case 'starred':
            _openStarred();
          case 'bookmarks':
            _openBookmarks();
          case 'queue':
            _openReadingQueue();
          case 'collections':
            _openCollections();
          case 'annotations':
            _openAnnotations();
          case 'sync':
            _pullAll();
          case 'theme':
            if (prefs != null) _showThemeSheet(prefs);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'tags',
          enabled: !(repos.isEmpty && locals.isEmpty),
          child: Row(
            children: [
              Icon(Icons.sell_outlined, size: 20),
              SizedBox(width: 12),
              Text(strings('home.menuTags')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'starred',
          enabled: !(repos.isEmpty && locals.isEmpty),
          child: Row(
            children: [
              const Icon(Icons.star_outline_rounded, size: 20),
              const SizedBox(width: 12),
              Text(strings('home.menuStarred')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'bookmarks',
          enabled: !(repos.isEmpty && locals.isEmpty),
          child: Row(
            children: [
              const Icon(Icons.bookmark_outline, size: 20),
              const SizedBox(width: 12),
              Text(strings('home.menuBookmarks')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'queue',
          enabled: !(repos.isEmpty && locals.isEmpty),
          child: Row(
            children: [
              const Icon(Icons.playlist_add_check_rounded, size: 20),
              const SizedBox(width: 12),
              Text(strings('home.menuReadingQueue')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'collections',
          enabled: !(repos.isEmpty && locals.isEmpty),
          child: Row(
            children: [
              const Icon(Icons.collections_bookmark_outlined, size: 20),
              const SizedBox(width: 12),
              Text(strings('home.menuCollections')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'annotations',
          enabled: !(repos.isEmpty && locals.isEmpty),
          child: Row(
            children: [
              const Icon(Icons.highlight_alt, size: 20),
              const SizedBox(width: 12),
              Text(strings('home.menuAnnotations')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'sync',
          enabled: !(_cloning || _updatingAll || _repos == null),
          child: Row(
            children: [
              const Icon(Icons.cloud_sync_outlined, size: 20),
              const SizedBox(width: 12),
              Text(
                strings(
                  _updatingAll ? 'home.menuUpdatingAll' : 'home.menuUpdateAll',
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'theme',
          enabled: AppPrefs.instance != null,
          child: Row(
            children: [
              const Icon(Icons.brightness_auto, size: 20),
              const SizedBox(width: 12),
              Text(strings('home.menuTheme')),
            ],
          ),
        ),
      ],
    );
  }
}
