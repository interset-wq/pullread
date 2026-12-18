import 'dart:io';

import 'package:flutter/material.dart';

import 'reader_tab_controller.dart';
import '../repo_page.dart';

/// 仓库级标签多开：一个标签 = 一个仓库，承载完整功能的仓库页。
///
/// 作为首页底部导航的一级 tab（[embedded] 为 true 时不自带
/// Scaffold/AppBar）。标签会话由全局 [ReaderTabController] 持有：
/// 每个标签是一间完整的 [RepoPage]（目录树、搜索、pull 等全部功能），
/// 懒加载并由 [IndexedStack] 保活，各标签状态互不影响；同一仓库
/// 不重复开标签。会话在内存中，不落盘。
class ReaderTabsPage extends StatefulWidget {
  const ReaderTabsPage({
    required this.sources,
    this.embedded = false,
    super.key,
  });

  /// 可供新建标签的来源根（仓库 + 本地镜像）。
  final List<Directory> sources;

  /// 嵌入底部导航时为 true：不创建 Scaffold/AppBar。
  final bool embedded;

  @override
  State<ReaderTabsPage> createState() => _ReaderTabsPageState();
}

class _ReaderTabsPageState extends State<ReaderTabsPage> {
  final ReaderTabController _controller = ReaderTabController.instance;

  /// 已构建标签的页面缓存：懒加载 + 保活（键为标签下标）。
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
    if (mounted) setState(() {});
  }

  Widget _paneFor(int index) {
    return _panes.putIfAbsent(index, () {
      // 每标签独立 Navigator：在仓库页里继续打开的笔记推进本标签
      // 内部，标签栏始终可见，可在任意深度切换/新建标签。
      return Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => RepoPage(repoDir: Directory(_controller.tabs[index])),
        ),
      );
    });
  }

  Future<void> _showOverview() async {
    if (_controller.tabs.isEmpty) return;
    final action = await Navigator.push<_OverviewAction>(
      context,
      MaterialPageRoute<_OverviewAction>(
        builder: (_) => const _TabOverviewPage(),
      ),
    );
    // 从总览返回后清掉已关闭标签的缓存页面（下标整体收缩）
    _panes.removeWhere((index, _) => index >= _controller.tabs.length);
    if (!mounted) return;
    setState(() {});
    if (action == _OverviewAction.add) {
      await _addTab();
    } else if (action == _OverviewAction.exit) {
      _controller.requestExit();
    }
  }

  Future<void> _addTab() async {
    // 同仓库允许多开：所有来源都可再次选择。
    if (widget.sources.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('还没有可用的仓库或本地文件夹')));
      return;
    }
    final picked = await showDialog<Directory>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('新建标签'),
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
    // 没有标签时直接进入 Edge 式标签总览：＋ 新建、🏠 回首页。
    if (tabs.isEmpty) {
      return SafeArea(
        child: Stack(
          children: [
            _TabOverviewGrid(onAction: _onOverviewAction),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: '退出多开',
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
          children: [for (var i = 0; i < tabs.length; i++) _paneFor(i)],
        ),
        // 常驻 FAB：无论在标签内浏览到哪一层，都能一键进入标签
        // 总览（切换 / 新建标签），类似 Edge 的方框按钮。
        Positioned(
          right: 16,
          bottom: 24,
          child: FloatingActionButton(
            heroTag: 'reader-tabs-overview',
            tooltip: '全部标签',
            onPressed: _showOverview,
            child: _TabCountBadge(count: tabs.length),
          ),
        ),
      ],
    );
  }

  void _onOverviewAction(_OverviewAction action) {
    if (action == _OverviewAction.add) {
      _addTab();
    } else if (action == _OverviewAction.exit) {
      _controller.requestExit();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      if (_controller.tabs.isEmpty) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('多开'),
            actions: [
              IconButton(
                tooltip: '退出多开',
                icon: const Icon(Icons.home_outlined),
                onPressed: () => _controller.requestExit(),
              ),
            ],
          ),
          body: _TabOverviewGrid(onAction: _onOverviewAction),
        );
      }
      return _buildBody();
    }
    return Scaffold(
      appBar: AppBar(title: const Text('标签阅读')),
      body: _buildBody(),
    );
  }
}

/// Edge 风格的「方框 + 数字」按钮：点击进入标签总览。
class _TabCountBadge extends StatelessWidget {
  const _TabCountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 24,
      height: 24,
      child: CustomPaint(
        painter: _TabBadgePainter(color: theme.colorScheme.onSurfaceVariant),
        child: Center(
          child: Text(
            count > 99 ? '99+' : '$count',
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆角方框描边（示意浏览器标签的「窗口」）。
class _TabBadgePainter extends CustomPainter {
  const _TabBadgePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        const Radius.circular(6),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _TabBadgePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 标签总览：网格卡片展示所有已打开的仓库标签，点卡片切换，
/// 卡片右上角 ✕ 关闭，末尾的「＋」卡片新建。
class _TabOverviewPage extends StatelessWidget {
  const _TabOverviewPage();

  @override
  Widget build(BuildContext context) {
    final controller = ReaderTabController.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text('全部标签（${controller.tabs.length}）'),
        actions: [
          IconButton(
            tooltip: '新建标签',
            icon: const Icon(Icons.add),
            onPressed: () => Navigator.pop(context, _OverviewAction.add),
          ),
          IconButton(
            tooltip: '退出多开',
            icon: const Icon(Icons.home_outlined),
            onPressed: () => Navigator.pop(context, _OverviewAction.exit),
          ),
        ],
      ),
      body: _TabOverviewGrid(
        onAction: (action) => Navigator.pop(context, action),
      ),
    );
  }
}

enum _OverviewAction { select, add, exit }

/// 标签总览网格：所有已打开仓库标签的卡片 + 末尾「＋」新建卡片。
/// 空态（没有标签）与总览页共用，动作通过 [onAction] 上报。
class _TabOverviewGrid extends StatelessWidget {
  const _TabOverviewGrid({required this.onAction});

  final ValueChanged<_OverviewAction> onAction;

  @override
  Widget build(BuildContext context) {
    final controller = ReaderTabController.instance;
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.86,
      ),
      itemCount: controller.tabs.length + 1,
      itemBuilder: (context, i) {
        if (i == controller.tabs.length) {
          return _NewTabCard(onTap: () => onAction(_OverviewAction.add));
        }
        final repoRoot = controller.tabs[i];
        final name = repoRoot
            .split(RegExp(r'[\\/]'))
            .lastWhere((segment) => segment.isNotEmpty);
        // 同仓库多开时按出现顺序加序号，便于区分各实例
        final duplicates = controller.tabs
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
          onTap: () => onAction(_OverviewAction.select),
          onClose: () => controller.close(i),
        );
      },
    );
  }
}

/// 总览页的单张标签卡片。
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
                      tooltip: '关闭此标签',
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

/// 总览页末尾的「新建标签」卡片。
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
              Text('新建标签', style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}
