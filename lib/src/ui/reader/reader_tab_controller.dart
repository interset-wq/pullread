import 'package:flutter/foundation.dart';

/// 全局仓库级标签会话：一个标签 = 一个仓库的阅读会话。
///
/// 底部「多开」tab 的标签面据此渲染；同一仓库允许开多个标签
/// （比如同时阅读某仓库的多篇文章），每个标签是独立的浏览会话。
/// 会话在内存中，不落盘。
class ReaderTabController extends ChangeNotifier {
  ReaderTabController._();

  static final ReaderTabController instance = ReaderTabController._();

  /// 已打开标签的仓库根路径（允许重复：同仓库多标签）。
  final List<String> tabs = [];

  /// Stable per-tab ids, parallel to [tabs]. Closing a tab shifts list
  /// indexes; widget caches keyed by these ids keep the right navigator
  /// state attached to each remaining session.
  final List<int> _tabIds = [];
  int _nextId = 1;

  int activeIndex = 0;

  bool get isEmpty => tabs.isEmpty;

  List<int> get tabIds => List<int>.unmodifiable(_tabIds);

  int get activeId {
    if (_tabIds.isEmpty) return 0;
    return _tabIds[activeIndex.clamp(0, _tabIds.length - 1)];
  }

  String get activeRepo =>
      tabs.isEmpty ? '' : tabs[activeIndex.clamp(0, tabs.length - 1)];

  /// 新开一个仓库标签（同仓库可多开），并激活它。
  void open(String repoRoot) {
    tabs.add(repoRoot);
    _tabIds.add(_nextId++);
    activeIndex = tabs.length - 1;
    notifyListeners();
  }

  void close(int index) {
    if (index < 0 || index >= tabs.length) return;
    final activeIdBefore = _tabIds.isEmpty
        ? null
        : _tabIds[activeIndex.clamp(0, _tabIds.length - 1)];
    final wasActive = index == activeIndex;
    tabs.removeAt(index);
    _tabIds.removeAt(index);
    if (tabs.isEmpty) {
      activeIndex = 0;
    } else if (!wasActive && activeIdBefore != null) {
      final kept = _tabIds.indexOf(activeIdBefore);
      activeIndex = kept >= 0 ? kept : 0;
    } else {
      activeIndex = (index > 0 ? index - 1 : 0).clamp(0, tabs.length - 1);
    }
    notifyListeners();
  }

  void select(int index) {
    if (index < 0 || index >= tabs.length) return;
    activeIndex = index;
    notifyListeners();
  }

  /// 总览页请求退出多开：HomePage 监听到后恢复之前的底部 tab。
  bool exitRequested = false;

  void requestExit() {
    exitRequested = true;
    notifyListeners();
  }

  /// 首页消费掉退出请求。
  bool takeExitRequest() {
    final requested = exitRequested;
    exitRequested = false;
    return requested;
  }
}
