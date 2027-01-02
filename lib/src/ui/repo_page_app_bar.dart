part of 'repo_page.dart';

/// 仓库页顶部栏：电子书模式、同步/排序操作与「更多」菜单。
extension _RepoPageAppBar on _RepoPageState {
  bool get _showCommitHistory =>
      !_isOpenedFilesFolder &&
      !LocalFolderService.isLocalMirror(widget.repoDir.path);

  AppBar _buildRepoAppBar(BuildContext context, AppStrings strings) {
    return AppBar(
      title: Text(_repoPageTitle(strings)),
      actions: [
        if (_showSyncAction)
          IconButton(
            onPressed: _pull,
            icon: const Icon(Icons.sync),
            tooltip: strings('repo.syncTooltip'),
          ),
        PopupMenuButton<String>(
          tooltip: strings('common.more'),
          onSelected: (value) {
            switch (value) {
              case 'ebook':
                Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => BookReaderPage(
                      repoRoot: widget.repoDir.path,
                      rootPath: widget.subPath,
                      files: _allNotes,
                    ),
                  ),
                );
              case 'sort':
                _setStateInPart(() => _sortByModified = !_sortByModified);
              case 'new-note':
                _createLocalNote();
              case 'unread':
                _setStateInPart(() => _unreadOnly = !_unreadOnly);
              case 'home':
                Navigator.popUntil(
                  context,
                  (route) =>
                      route.settings.name == 'repo-root' || route.isFirst,
                );
              case 'updates':
                _checkUpdates();
              case 'branch':
                _switchBranch();
              case 'remote':
                _editRemoteUrl();
              case 'history':
                Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        CommitHistoryPage(repoRoot: widget.repoDir.path),
                  ),
                );
              case 'links':
                _checkLinks();
              case 'create-book':
                _createBookFromTree();
              case 'precache':
                _precacheImages();
              case 'convert-local':
                unawaited(_convertToLocalFolder());
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'ebook',
              child: Row(
                children: [
                  const Icon(Icons.menu_book_outlined, size: 20),
                  const SizedBox(width: 12),
                  Flexible(child: Text(strings('repo.ebookModeTooltip'))),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'sort',
              child: Row(
                children: [
                  Icon(
                    _sortByModified ? Icons.sort_by_alpha : Icons.schedule,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      strings(
                        _sortByModified
                            ? 'repo.sortByName'
                            : 'repo.sortByModified',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const PopupMenuDivider(),
            if (_canCreateLocalNote)
              PopupMenuItem(
                value: 'new-note',
                child: Row(
                  children: [
                    const Icon(Icons.note_add_outlined, size: 20),
                    const SizedBox(width: 12),
                    Flexible(child: Text(strings('repo.menuNewNote'))),
                  ],
                ),
              ),
            PopupMenuItem(
              value: 'create-book',
              child: Row(
                children: [
                  const Icon(Icons.menu_book_outlined, size: 20),
                  const SizedBox(width: 12),
                  Flexible(child: Text(strings('repo.menuCreateBook'))),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'precache',
              child: Row(
                children: [
                  const Icon(Icons.download_for_offline_outlined, size: 20),
                  const SizedBox(width: 12),
                  Flexible(child: Text(strings('repo.menuPrecacheImages'))),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'unread',
              child: Row(
                children: [
                  Icon(
                    _unreadOnly
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      strings(
                        _unreadOnly ? 'repo.showAllFiles' : 'repo.unreadOnly',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.subPath.isNotEmpty)
              PopupMenuItem(
                value: 'home',
                child: Row(
                  children: [
                    const Icon(Icons.home_outlined, size: 20),
                    const SizedBox(width: 12),
                    Flexible(child: Text(strings('repo.backToRoot'))),
                  ],
                ),
              ),
            const PopupMenuDivider(),
            if (!LocalFolderService.isLocalMirror(widget.repoDir.path))
              PopupMenuItem(
                value: 'updates',
                child: Row(
                  children: [
                    const Icon(Icons.system_update_alt, size: 20),
                    const SizedBox(width: 12),
                    Flexible(child: Text(strings('repo.menuCheckUpdates'))),
                  ],
                ),
              ),
            if (!LocalFolderService.isLocalMirror(widget.repoDir.path))
              PopupMenuItem(
                value: 'branch',
                child: Row(
                  children: [
                    const Icon(Icons.alt_route, size: 20),
                    const SizedBox(width: 12),
                    Flexible(child: Text(strings('repo.switchBranch'))),
                  ],
                ),
              ),
            if (_showCommitHistory)
              PopupMenuItem(
                value: 'remote',
                child: Row(
                  children: [
                    const Icon(Icons.link, size: 20),
                    const SizedBox(width: 12),
                    Flexible(child: Text(strings('repo.menuRemoteUrl'))),
                  ],
                ),
              ),
            if (_showCommitHistory)
              PopupMenuItem(
                value: 'history',
                child: Row(
                  children: [
                    const Icon(Icons.history, size: 20),
                    const SizedBox(width: 12),
                    Flexible(child: Text(strings('history.open'))),
                  ],
                ),
              ),
            PopupMenuItem(
              value: 'links',
              child: Row(
                children: [
                  const Icon(Icons.link_off, size: 20),
                  const SizedBox(width: 12),
                  Flexible(child: Text(strings('repo.menuCheckLinks'))),
                ],
              ),
            ),
            if (!LocalFolderService.isLocalMirror(widget.repoDir.path) &&
                !isOpenedFilesFolder(widget.repoDir.path))
              PopupMenuItem(
                value: 'convert-local',
                child: Row(
                  children: [
                    const Icon(Icons.folder_open_outlined, size: 20),
                    const SizedBox(width: 12),
                    Flexible(child: Text(strings('repo.convertToLocal'))),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSearchBar(
    BuildContext context,
    AppStrings strings, {
    required bool searching,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SearchBar(
        controller: _searchController,
        focusNode: _searchFocus,
        hintText: _contentMode
            ? (searching
                  ? strings('repo.searchContentActive')
                  : strings('repo.searchContent'))
            : (searching
                  ? strings('repo.searching')
                  : strings('repo.searchFiles')),
        leading: const Icon(Icons.search),
        elevation: const WidgetStatePropertyAll(0),
        constraints: const BoxConstraints(minHeight: 44),
        trailing: [
          if (_contentMode)
            IconButton(
              tooltip: strings('search.syntaxHelp'),
              icon: const Icon(Icons.help_outline, size: 20),
              onPressed: () => showSearchSyntaxHelp(context),
            ),
          IconButton(
            tooltip: strings(
              _contentMode ? 'repo.searchFilesTooltip' : 'repo.searchContent',
            ),
            icon: Icon(_contentMode ? Icons.title : Icons.subject, size: 20),
            onPressed: _toggleContentMode,
          ),
          if (searching)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: strings('common.clear'),
              onPressed: _clearSearch,
            ),
        ],
        onChanged: _onQueryChanged,
      ),
    );
  }
}
