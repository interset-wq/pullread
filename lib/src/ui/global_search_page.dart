import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../i18n/app_strings.dart';
import '../local/loose_file_service.dart';
import '../notes/note_scanner.dart';
import '../search/repo_search.dart';
import '../search/saved_search.dart';
import '../search/text_search.dart';
import '../theme/app_prefs.dart';
import 'open_note.dart';
import 'search_snippet_text.dart';
import 'search_syntax_dialog.dart';

/// 跨仓库/本地文件夹搜索页：逐个来源检索、结果按来源分组流式出现。
///
/// 单个来源的检索由 [RepoSearchService] 在 isolate 内完成；这里顺序遍历
/// 选中的来源，避免同时开一堆 isolate 抢 CPU。
/// 支持搜索历史（本地持久化）、按来源过滤、「仅标题 / 仅正文」两种模式。
class GlobalSearchPage extends StatefulWidget {
  const GlobalSearchPage({
    required this.repos,
    this.locals = const [],
    super.key,
  });

  /// Git 仓库的本地克隆根目录。
  final List<Directory> repos;

  /// 本地文件夹的镜像根目录（与仓库共用扫描 / 搜索 / 渲染管线）。
  final List<Directory> locals;

  @override
  State<GlobalSearchPage> createState() => _GlobalSearchPageState();
}

class _GlobalSearchPageState extends State<GlobalSearchPage> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _searching = false;
  bool _titleOnly = false;
  bool _invalidQuery = false;
  int _seq = 0;
  List<_GlobalHit> _hits = const [];

  /// 每个来源的命中文件总数（用于分页加载更多）；key 为来源名。
  Map<String, int> _sourceTotals = const {};

  /// 正在加载下一页的来源名集合。
  final Set<String> _loadingMoreSources = {};

  /// 选中的来源名集合；空 = 全部来源。
  Set<String> _selectedRepos = {};

  /// 搜索来源（Git 仓库 + 本地镜像），构建一次后复用。
  List<_SearchSource>? _sourcesCache;

  List<_SearchSource> get _sources => _sourcesCache ??= () {
    final out = <_SearchSource>[];
    for (final repo in widget.repos) {
      final label = repo.path.split(Platform.pathSeparator).last;
      out.add(_SearchSource(id: label, label: label, root: repo));
    }
    for (final local in widget.locals) {
      final name = local.path.split(Platform.pathSeparator).last;
      final label = openedFilesDisplayName(name, context.strings);
      out.add(
        _SearchSource(
          // 本地镜像使用独立 id，与同名 Git 仓库区分；显示名走本地化。
          id: 'local:$name',
          label: label,
          root: local,
          isLocal: true,
        ),
      );
    }
    return out;
  }();

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _seq++; // 作废旧查询/加载更多的在途结果
    final q = value.trim();
    setState(() {
      _query = q;
      _invalidQuery = false;
      _hits = const [];
      _sourceTotals = const {};
      _loadingMoreSources.clear();
    });
    if (q.isEmpty) {
      setState(() => _searching = false);
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 400), () => _run(q));
  }

  /// 条件变化（模式切换 / 仓库过滤）后重跑当前查询；空查询直接忽略。
  void _scheduleRun([int delayMs = 200]) {
    if (_query.isEmpty) return;
    _debounce?.cancel();
    _seq++; // 作废旧查询/加载更多的在途结果
    setState(() {
      _searching = true;
      _loadingMoreSources.clear();
    });
    _debounce = Timer(Duration(milliseconds: delayMs), () => _run(_query));
  }

  /// 来源在当前过滤范围（全部 / 勾选集合）内才参与检索。
  bool _inScope(_SearchSource source) {
    if (_selectedRepos.isEmpty) return true;
    return _selectedRepos.contains(source.id);
  }

  Future<void> _run(String query) async {
    final seq = ++_seq;
    final titleOnly = _titleOnly;
    // 搜索历史不在这里写：防抖后即写会把 flut 这类半截输入记成历史，
    // 改为真正打开结果时写入（_openHit）
    final merged = <_GlobalHit>[];
    if (mounted) {
      setState(() {
        _invalidQuery = false;
        _sourceTotals = const {};
        _loadingMoreSources.clear();
      });
    }
    for (final source in _sources) {
      if (!_inScope(source)) continue;
      if (!mounted || seq != _seq) return;
      RepoSearchPage page;
      try {
        page = await RepoSearchService.searchPage(
          repoRoot: source.root.path,
          query: query,
          titleOnly: titleOnly,
          strings: context.strings,
        );
      } on Object {
        page = const RepoSearchPage(results: [], totalHitFiles: 0, offset: 0);
      }
      if (!mounted || seq != _seq) return;
      merged.addAll([
        for (final hit in page.results) _GlobalHit(source: source, result: hit),
      ]);
      // 逐来源更新：先搜完的来源先出结果，不必等全部结束
      setState(() {
        _hits = List.of(merged);
        if (page.invalidQuery) _invalidQuery = true;
        _sourceTotals = {..._sourceTotals, source.id: page.totalHitFiles};
      });
      if (page.invalidQuery) {
        if (mounted && seq == _seq) setState(() => _searching = false);
        return;
      }
    }
    if (mounted && seq == _seq) setState(() => _searching = false);
  }

  /// 为某个来源加载下一页（每页 [RepoSearchService.maxHitFiles] 个），
  /// 结果追加在该来源分组的末尾。
  Future<void> _loadMore(_SearchSource source) async {
    final query = _query;
    final total = _sourceTotals[source.id];
    if (query.isEmpty || total == null || _searching) return;
    if (_loadingMoreSources.contains(source.id)) return;
    final shown = _hits.where((hit) => hit.source.id == source.id).length;
    if (shown >= total) return;
    final seq = _seq;
    final titleOnly = _titleOnly;
    setState(() => _loadingMoreSources.add(source.id));
    RepoSearchPage page;
    try {
      page = await RepoSearchService.searchPage(
        repoRoot: source.root.path,
        query: query,
        titleOnly: titleOnly,
        offset: shown,
        strings: context.strings,
      );
    } on Object {
      if (mounted && seq == _seq) {
        setState(() => _loadingMoreSources.remove(source.id));
      }
      return;
    }
    if (!mounted || seq != _seq || query != _query || titleOnly != _titleOnly) {
      // 新查询/模式切换已重置列表与加载状态，旧结果直接丢弃
      return;
    }
    setState(() {
      _loadingMoreSources.remove(source.id);
      _sourceTotals = {
        ..._sourceTotals,
        source.id: page.results.isEmpty ? shown : page.totalHitFiles,
      };
      var insertAt = _hits.length;
      for (var i = _hits.length - 1; i >= 0; i--) {
        if (_hits[i].source.id == source.id) {
          insertAt = i + 1;
          break;
        }
      }
      _hits = [
        ..._hits.sublist(0, insertAt),
        for (final result in page.results)
          _GlobalHit(source: source, result: result),
        ..._hits.sublist(insertAt),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: _titleOnly
                ? strings('search.hintTitleOnly')
                : strings('search.hintContent'),
          ),
          onChanged: _onChanged,
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              key: const ValueKey('save-search-button'),
              tooltip: strings('search.saveSearch'),
              icon: const Icon(Icons.bookmark_add_outlined),
              onPressed: _saveCurrentSearch,
            ),
          IconButton(
            tooltip: strings('search.syntaxHelp'),
            icon: const Icon(Icons.help_outline),
            onPressed: () => showSearchSyntaxHelp(context),
          ),
          if (_controller.text.isNotEmpty)
            IconButton(
              tooltip: strings('common.clear'),
              icon: const Icon(Icons.close),
              onPressed: () {
                _controller.clear();
                _onChanged('');
              },
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                // 「仅标题 / 仅正文」模式切换
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(strings('search.modeContent')),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(strings('search.modeTitleOnly')),
                    ),
                  ],
                  selected: {_titleOnly},
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onSelectionChanged: (selection) {
                    setState(() {
                      _titleOnly = selection.first;
                      _hits = const [];
                      _sourceTotals = const {};
                      _loadingMoreSources.clear();
                    });
                    _scheduleRun();
                  },
                ),
                const SizedBox(width: 8),
                Expanded(child: _repoFilterChips(theme)),
              ],
            ),
          ),
        ),
      ),
      body: _buildBody(theme),
    );
  }

  /// 来源过滤：横向滚动的筛选标签，未选任何来源 = 搜全部。
  Widget _repoFilterChips(ThemeData theme) {
    final sources = _sources;
    if (sources.length < 2) return const SizedBox.shrink();
    final strings = context.strings;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          FilterChip(
            label: Text(strings('search.allSources')),
            selected: _selectedRepos.isEmpty,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) {
              setState(() => _selectedRepos = {});
              _scheduleRun();
            },
          ),
          for (final source in sources)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: FilterChip(
                label: Text(source.displayName(strings)),
                selected: _selectedRepos.contains(source.id),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (selected) {
                  setState(() {
                    final next = Set.of(_selectedRepos);
                    selected ? next.add(source.id) : next.remove(source.id);
                    _selectedRepos = next;
                  });
                  // 改过滤条件立即重跑，否则要再改一次查询才生效
                  _scheduleRun();
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _saveCurrentSearch() async {
    if (_query.isEmpty) return;
    final prefs = AppPrefs.instance;
    if (prefs == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final strings = dialogContext.strings;
        var value = '';
        return AlertDialog(
          title: Text(strings('search.saveSearch')),
          content: TextField(
            key: const ValueKey('saved-search-name'),
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: strings('search.saveSearchName'),
              hintText: _query,
              border: const OutlineInputBorder(),
            ),
            onChanged: (text) => value = text,
            onSubmitted: (text) => Navigator.pop(dialogContext, text),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(strings('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, value),
              child: Text(strings('common.save')),
            ),
          ],
        );
      },
    );
    if (name == null || !mounted) return;
    await prefs.saveSearch(
      SavedSearch(
        name: name.trim(),
        query: _query,
        titleOnly: _titleOnly,
        sources: _selectedRepos.toList()..sort(),
      ),
    );
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('search.searchSaved')),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _applySavedSearch(SavedSearch search) {
    _controller.value = TextEditingValue(
      text: search.query,
      selection: TextSelection.collapsed(offset: search.query.length),
    );
    setState(() {
      _titleOnly = search.titleOnly;
      _selectedRepos = search.sources.toSet();
    });
    _onChanged(search.query);
  }

  Future<void> _removeSavedSearch(SavedSearch search) async {
    await AppPrefs.instance?.removeSavedSearch(search);
    if (mounted) setState(() {});
  }

  Widget _buildBody(ThemeData theme) {
    final strings = context.strings;
    if (_query.isEmpty) {
      final saved = AppPrefs.instance?.savedSearches ?? const <SavedSearch>[];
      final history = AppPrefs.instance?.searchHistory ?? const <String>[];
      if (history.isEmpty && saved.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              widget.repos.isEmpty && widget.locals.isEmpty
                  ? strings('search.noSources')
                  : strings(
                      'search.sourcesHint',
                      args: {'count': _sources.length},
                    ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (saved.isNotEmpty) ...[
            Text(
              strings('search.savedSearches'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in saved)
                  Tooltip(
                    message: item.displayName == item.query
                        ? item.query
                        : '${item.displayName} · ${item.query}',
                    child: InputChip(
                      avatar: const Icon(Icons.bookmark_outline, size: 16),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (item.displayName != item.query)
                              Text(
                                item.query,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _applySavedSearch(item),
                      onDeleted: () => unawaited(_removeSavedSearch(item)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              strings('search.savedSearchesHint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
          ],
          if (history.isNotEmpty) ...[
            Text(
              strings('search.history'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in history)
                  InputChip(
                    label: Text(item),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _controller.text = item;
                      _onChanged(item);
                    },
                    onDeleted: () =>
                        unawaited(AppPrefs.instance?.removeSearchHistory(item)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              strings('search.historyHint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      );
    }
    if (_invalidQuery) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            strings('search.invalidQuery'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      );
    }
    if (_hits.isEmpty) {
      return Center(
        child: _searching
            ? const CircularProgressIndicator()
            : Text(
                _titleOnly
                    ? strings('search.noFileMatches')
                    : strings('search.noContentMatches'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
      );
    }
    final visible = _hits
        .where(
          (hit) =>
              _selectedRepos.isEmpty || _selectedRepos.contains(hit.source.id),
        )
        .toList();
    final shownBySource = <String, int>{};
    for (final hit in visible) {
      shownBySource[hit.source.id] = (shownBySource[hit.source.id] ?? 0) + 1;
    }
    final items = <Widget>[];
    String? lastSource;
    for (var i = 0; i < visible.length; i++) {
      final hit = visible[i];
      final sourceId = hit.source.id;
      if (sourceId != lastSource) {
        lastSource = sourceId;
        items.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              hit.source.displayName(strings),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        );
      }
      items.add(_hitTile(theme, hit));
      final lastInGroup =
          i == visible.length - 1 || visible[i + 1].source.id != sourceId;
      if (!lastInGroup) continue;
      final total = _sourceTotals[sourceId];
      final shown = shownBySource[sourceId] ?? 0;
      if (total == null || shown >= total) continue;
      final loadingMore = _loadingMoreSources.contains(sourceId);
      items.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: loadingMore
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton.icon(
                    onPressed: _searching ? null : () => _loadMore(hit.source),
                    icon: const Icon(Icons.expand_more, size: 18),
                    label: Text(
                      strings(
                        'search.loadMore',
                        args: {'shown': shown, 'total': total},
                      ),
                    ),
                  ),
          ),
        ),
      );
    }
    if (_searching) {
      items.add(
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: items,
    );
  }

  Widget _hitTile(ThemeData theme, _GlobalHit hit) {
    final result = hit.result;
    return ListTile(
      title: Row(
        children: [
          Expanded(
            child: Text(
              result.relativePath.split('/').last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (!_titleOnly)
            Text(
              context.s('search.matchCount', args: {'count': result.matches}),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            result.relativePath,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          for (final snippet in result.snippets)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: snippet.fromAnnotation
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.format_quote,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(child: SearchSnippetText(snippet: snippet)),
                      ],
                    )
                  : SearchSnippetText(snippet: snippet),
            ),
        ],
      ),
      onTap: () => _openHit(hit),
    );
  }

  Future<void> _openHit(_GlobalHit hit) async {
    final relPath = hit.result.relativePath;
    final file = File(
      '${hit.source.root.path}${Platform.pathSeparator}'
      '${relPath.replaceAll('/', Platform.pathSeparator)}',
    );
    if (!file.existsSync()) return;
    final stat = file.statSync();
    // 打开结果 = 这条搜索对用户有意义，此刻才记入历史
    unawaited(AppPrefs.instance?.addSearchHistory(_query));
    SearchQuery? parsed;
    try {
      parsed = SearchQuery.parse(_query);
    } on FormatException {
      parsed = null;
    }
    await openNoteFile(
      context,
      repoRoot: hit.source.root.path,
      note: NoteFile(
        relativePath: relPath,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
      // 带着正文检索词进阅读页：自动打开查找条并定位到第一处命中
      // （仅标题模式没有正文命中，字段/OR 语法只取第一个正文词，不带语法符号）
      findQuery: _titleOnly ? null : parsed?.findSuggestion,
    );
  }
}

class _SearchSource {
  const _SearchSource({
    required this.id,
    required this.label,
    required this.root,
    this.isLocal = false,
  });

  /// 过滤/分组用的稳定标识（本地来源带 `local:` 前缀，避免与仓库同名冲突）。
  final String id;

  /// 显示名主体：仓库或文件夹名。
  final String label;
  final Directory root;
  final bool isLocal;

  String displayName(AppStrings strings) =>
      isLocal ? strings('home.localSource', args: {'name': label}) : label;
}

class _GlobalHit {
  const _GlobalHit({required this.source, required this.result});

  final _SearchSource source;
  final FileSearchResult result;
}
