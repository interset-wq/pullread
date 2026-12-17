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

  int activeIndex = 0;

  bool get isEmpty => tabs.isEmpty;

  String get activeRepo =>
      tabs.isEmpty ? '' : tabs[activeIndex.clamp(0, tabs.length - 1)];

  /// 新开一个仓库标签（同仓库可多开），并激活它。
  void open(String repoRoot) {
    tabs.add(repoRoot);
    activeIndex = tabs.length - 1;
    notifyListeners();
  }

  void close(int index) {
    if (index < 0 || index >= tabs.length) return;
    tabs.removeAt(index);
    if (tabs.isNotEmpty) {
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
