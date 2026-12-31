import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'reader_tab_controller.dart';
import '../../i18n/app_strings.dart';
import '../repo_page.dart';

/// Repository-level multi-open tabs: one tab = one repository with a full
/// [RepoPage].
///
/// Used as a first-level bottom-navigation tab ([embedded] true omits the
/// Scaffold/AppBar). Tab sessions live in the global [ReaderTabController]:
/// each tab is a complete [RepoPage] (file tree, search, pull, ...), lazily
/// built and kept alive by [IndexedStack] so each tab keeps its own state.
/// The same repository may be opened in several tabs. Sessions are in-memory.
class ReaderTabsPage extends StatefulWidget {
  const ReaderTabsPage({
    required this.sources,
    this.embedded = false,
    super.key,
  });

  /// Source roots available for new tabs (repositories + local mirrors).
  final List<Directory> sources;

  /// True when embedded in bottom navigation: do not create Scaffold/AppBar.
  final bool embedded;

  @override
  State<ReaderTabsPage> createState() => _ReaderTabsPageState();
}

class _ReaderTabsPageState extends State<ReaderTabsPage> {
  final ReaderTabController _controller = ReaderTabController.instance;

  /// Built tab panes: lazy + kept alive, keyed by stable tab id.
  final Map<int, Widget> _panes = {};

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    _prunePanes();
    if (mounted) setState(() {});
  }

  void _prunePanes() {
    final alive = _controller.tabIds.toSet();
    _panes.removeWhere((id, _) => !alive.contains(id));
  }

  Widget _paneFor(int id, String repoRoot) {
    return _panes.putIfAbsent(id, () {
      // Each tab owns a Navigator so opening notes from the repository page
      // pushes inside that tab while the tab strip stays reachable at any
      // depth. The key is the stable tab id, so closing a middle tab does not
      // shift another tab's navigation stack.
      return KeyedSubtree(
        key: ValueKey<int>(id),
        child: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => RepoPage(repoDir: Directory(repoRoot)),
          ),
        ),
      );
    });
  }

  Future<void> _showOverview() async {
    if (_controller.tabs.isEmpty) return;
    final result = await Navigator.push<Object>(
      context,
      MaterialPageRoute<Object>(builder: (_) => const _TabOverviewPage()),
    );
    // Drop cached panes of closed tabs after returning from the overview.
    _prunePanes();
    if (!mounted) return;
    setState(() {});
    if (result is int) {
      _controller.select(result);
    } else if (result == _OverviewAction.add) {
      await _addTab();
    } else if (result == _OverviewAction.exit) {
      _controller.requestExit();
    }
  }

  Future<void> _addTab() async {
    // The same repository can be opened again: list every source each time.
    if (widget.sources.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s('tabs.noSources'))));
      return;
    }
    final picked = await showDialog<Directory>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(context.s('tabs.new')),
        children: [
          for (final source in widget.sources)
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(
                source.uri.pathSegments.lastWhere(
                  (segment) => segment.isNotEmpty,
                  orElse: () => source.path,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                source.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.pop(dialogContext, source),
            ),
        ],
      ),
    );
    if (picked == null) return;
    _controller.open(picked.path);
  }

  Widget _buildBody() {
    final tabs = _controller.tabs;
    final active = _controller.activeIndex;
    // With no tabs, show an Edge-style tab overview: + to add, home to exit.
    if (tabs.isEmpty) {
      return SafeArea(
        child: Stack(
          children: [
            _TabOverviewGrid(onAdd: _addTab),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: context.s('tabs.exit'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => _controller.requestExit(),
              ),
            ),
          ],
        ),
      );
    }
    return Stack(
      children: [
        IndexedStack(
          index: active,
          children: [
            for (var i = 0; i < tabs.length; i++)
              _paneFor(_controller.tabIds[i], tabs[i]),
          ],
        ),
        // Persistent FAB: open the tab overview (switch / add tabs) from any
        // navigation depth, like Edge's tab-square button.
        Positioned(
          right: 16,
          bottom: 24,
          child: FloatingActionButton(
            heroTag: 'reader-tabs-overview',
            tooltip: context.s('tabs.allTooltip'),
            onPressed: _showOverview,
            child: _TabCountBadge(count: tabs.length),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      if (_controller.tabs.isEmpty) {
        return Scaffold(
          appBar: AppBar(
            title: Text(context.s('tabs.title')),
            actions: [
              IconButton(
                tooltip: context.s('tabs.exit'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => _controller.requestExit(),
              ),
            ],
          ),
          body: _TabOverviewGrid(onAdd: _addTab),
        );
      }
      return _buildBody();
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.s('tabs.readerTitle'))),
      body: _buildBody(),
    );
  }
}

/// Edge-style square + count button that opens the tab overview.
class _TabCountBadge extends StatelessWidget {
  const _TabCountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.onSurfaceVariant, width: 2),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Tab overview: a grid of open repository tabs; tap a card to switch,
/// tap its close button to close it, or use the trailing + card to add one.
class _TabOverviewPage extends StatelessWidget {
  const _TabOverviewPage();

  @override
  Widget build(BuildContext context) {
    final controller = ReaderTabController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(
            context.s('tabs.allTitle', args: {'count': controller.tabs.length}),
          ),
          actions: [
            IconButton(
              tooltip: context.s('tabs.new'),
              icon: const Icon(Icons.add),
              onPressed: () => Navigator.pop(context, _OverviewAction.add),
            ),
            IconButton(
              tooltip: context.s('tabs.exit'),
              icon: const Icon(Icons.home_outlined),
              onPressed: () => Navigator.pop(context, _OverviewAction.exit),
            ),
          ],
        ),
        body: _TabOverviewGrid(
          onAdd: () => Navigator.pop(context, _OverviewAction.add),
          onSelect: (index) => Navigator.pop(context, index),
        ),
      ),
    );
  }
}

enum _OverviewAction { add, exit }

/// Tab overview grid: cards for every open repository tab plus a trailing
/// new-tab card. Shared by the empty state and overview; listens to the
/// controller so closing a tab updates the grid immediately.
class _TabOverviewGrid extends StatelessWidget {
  const _TabOverviewGrid({required this.onAdd, this.onSelect});

  final VoidCallback onAdd;

  /// Reports the tapped tab index; null in the empty state (no cards).
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final controller = ReaderTabController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tabs = controller.tabs;
        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.86,
          ),
          itemCount: tabs.length + 1,
          itemBuilder: (context, i) {
            if (i == tabs.length) {
              return _NewTabCard(onTap: onAdd);
            }
            final repoRoot = tabs[i];
            final name = repoRoot
                .split(RegExp(r'[\\/]'))
                .lastWhere((segment) => segment.isNotEmpty);
            // Number duplicate tabs in opening order to tell instances apart.
            final duplicates = tabs
                .asMap()
                .entries
                .where((entry) => entry.value == repoRoot)
                .toList();
            final displayName = duplicates.length > 1
                ? '$name #${duplicates.indexWhere((entry) => entry.key == i) + 1}'
                : name;
            return _TabCard(
              name: displayName,
              selected: i == controller.activeIndex,
              onTap: () => onSelect?.call(i),
              onClose: () => controller.close(i),
            );
          },
        );
      },
    );
  }
}

/// A single tab card in the overview grid.
class _TabCard extends StatelessWidget {
  const _TabCard({
    required this.name,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? theme.colorScheme.secondaryContainer
          : theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    selected ? Icons.folder : Icons.folder_outlined,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      tooltip: context.s('tabs.closeTooltip'),
                      icon: const Icon(Icons.close),
                      onPressed: onClose,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Trailing "new tab" card in the overview grid.
class _NewTabCard extends StatelessWidget {
  const _NewTabCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add,
                size: 32,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Text(context.s('tabs.new'), style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}
