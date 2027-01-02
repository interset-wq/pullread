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

    final children = <Widget>[
      HomeOpenedFilesCard(
        fileCount: _openedFilesCount,
        onTap: _openOpenedFiles,
        actions: _openedFilesCardActions(),
        onAction: _onOpenedFilesCardAction,
      ),
      const SizedBox(height: 10),
    ];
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
    final pinned = meta?.pinned ?? false;
    return HomeRepoCard(
      name: name,
      source: meta?.source,
      lastOpened: meta?.lastOpened,
      syncedAt: meta?.syncedAt,
      pinned: pinned,
      fileCount: large ? NoteIndexCache.read(repo.path)?.length : null,
      large: large,
      syncIssue: issue == null
          ? null
          : context.s(
              issue.diverged ? 'home.syncConflictHint' : 'home.syncFailedHint',
            ),
      syncIssueConflict: issue?.diverged ?? false,
      onTap: () => _openRepo(repo),
      actions: _repoCardActions(pinned: pinned),
      onAction: (action) => _onRepoCardAction(repo, action),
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
      actions: _localCardActions(),
      onAction: (action) => _onLocalCardAction(folder, action),
    );
  }

  Directory? _mirrorFor(String name) {
    for (final dir in _localMirrors) {
      if (dir.path.split(Platform.pathSeparator).last == name) return dir;
    }
    return null;
  }

  String _sourceLabel(HomeRecentEntry entry) => entry.isLocal
      ? context.s(
          'home.localSource',
          args: {'name': _localFolderLabel(entry.repoName)},
        )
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

/// Cross-tab handoff from the bookshelf to Lumi's ebook-index flow.
extension _HomePageLumi on _HomePageState {
  Future<void> _openEbookIndexWithLumi(Directory source) async {
    if (!mounted) return;
    if (!(_aiSettings?.enabled ?? false)) {
      showAiIssue(context, context.s('ai.disabled'));
      return;
    }
    final repos = _repos ?? const <Directory>[];
    final isRepo = repos.any((dir) => dir.path == source.path);
    var name = source.path.split(RegExp(r'[\\/]')).last;
    if (!isRepo) {
      try {
        final folder = await LocalFolderService.matchMirror(source.path);
        if (folder != null) name = folder.name;
      } on Object {
        // Keep the mirror directory name.
      }
    }
    if (!mounted) return;
    final draft = context.s(
      isRepo ? 'books.aiIndexPromptRepo' : 'books.aiIndexPromptLocal',
      args: {'name': name},
    );
    _showLumiDraft(draft);
  }
}
