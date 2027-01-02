part of 'home_page.dart';

/// Home repository and local-folder card actions, shared with the repository
/// page where the underlying operation is identical.
extension _HomePageCardActions on _HomePageState {
  List<HomeActionItem> _repoCardActions({required bool pinned}) {
    final strings = context.strings;
    return [
      HomeActionItem(
        value: 'pin',
        label: strings(pinned ? 'home.unpinRepo' : 'home.pinRepo'),
        icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
      ),
      HomeActionItem(
        value: 'create-book',
        label: strings('repo.menuCreateBook'),
        icon: Icons.menu_book_outlined,
        dividerBefore: true,
      ),
      HomeActionItem(
        value: 'precache',
        label: strings('repo.menuPrecacheImages'),
        icon: Icons.download_for_offline_outlined,
      ),
      HomeActionItem(
        value: 'check-links',
        label: strings('repo.menuCheckLinks'),
        icon: Icons.link_off,
      ),
      HomeActionItem(
        value: 'branch',
        label: strings('repo.switchBranch'),
        icon: Icons.alt_route,
        dividerBefore: true,
      ),
      HomeActionItem(
        value: 'remote',
        label: strings('repo.menuRemoteUrl'),
        icon: Icons.link,
      ),
      HomeActionItem(
        value: 'history',
        label: strings('history.open'),
        icon: Icons.history,
      ),
      HomeActionItem(
        value: 'convert-local',
        label: strings('repo.convertToLocal'),
        icon: Icons.folder_open_outlined,
        dividerBefore: true,
      ),
      HomeActionItem(
        value: 'delete',
        label: strings('home.deleteRepo'),
        icon: Icons.delete_outline,
        destructive: true,
        dividerBefore: true,
      ),
    ];
  }

  List<HomeActionItem> _localCardActions() {
    final strings = context.strings;
    return [
      HomeActionItem(
        value: 'refresh',
        label: strings('home.refreshMirror'),
        icon: Icons.sync,
      ),
      HomeActionItem(
        value: 'remove',
        label: strings('home.removeFolder'),
        icon: Icons.delete_outline,
        destructive: true,
      ),
    ];
  }

  List<HomeActionItem> _openedFilesCardActions() {
    if (_openedFilesCount <= 0) return const [];
    return [
      HomeActionItem(
        value: 'clear',
        label: context.s('loose.clearFiles'),
        icon: Icons.delete_sweep_outlined,
        destructive: true,
      ),
    ];
  }

  Future<void> _onRepoCardAction(Directory repo, String action) async {
    switch (action) {
      case 'pin':
        RepoMeta.togglePin(repo.path);
        await _loadRepos();
      case 'create-book':
        await createBookFromRepo(context, repo);
      case 'precache':
        await precacheRepoImages(context, repo);
      case 'check-links':
        await checkRepoLinks(context, repo);
      case 'branch':
        await switchRepoBranch(context, repo, onSwitched: _loadRepos);
      case 'remote':
        await editRepoRemoteUrl(context, repo);
      case 'history':
        if (!mounted) return;
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => CommitHistoryPage(repoRoot: repo.path),
          ),
        );
      case 'convert-local':
        final converted = await convertRepoToLocalFolder(context, repo);
        if (!converted || !mounted) return;
        await _loadRepos();
        await _loadLocals();
      case 'delete':
        await _confirmDelete(repo);
    }
  }

  Future<void> _onLocalCardAction(LocalFolder folder, String action) async {
    switch (action) {
      case 'refresh':
        await _syncLocal(folder);
      case 'remove':
        await _confirmRemoveLocal(folder);
    }
  }

  Future<void> _onOpenedFilesCardAction(String action) async {
    if (action == 'clear') await _confirmClearOpenedFiles();
  }

  Future<void> _confirmClearOpenedFiles() async {
    Directory? dir;
    try {
      final cached = _openedFilesDir;
      dir = cached != null && cached.existsSync()
          ? cached
          : await openedFilesDir();
    } on Object catch (e) {
      if (mounted) {
        _showLooseProblem(
          LooseFileProblem(
            LooseFileProblemKind.readFailed,
            message: e.toString(),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    final count = countOpenedFiles(dir);
    if (count == 0) {
      await _refreshOpenedFilesMeta();
      return;
    }
    final strings = context.strings;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings('loose.clearTitle')),
        content: Text(strings('loose.clearBody', args: {'count': count})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings('common.clear')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final removed = clearOpenedFiles(dir);
    await _refreshOpenedFilesMeta();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(strings('loose.cleared', args: {'count': removed})),
      ),
    );
  }
}
