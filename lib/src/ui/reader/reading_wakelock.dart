import 'package:wakelock_plus/wakelock_plus.dart';

/// 阅读页屏幕常亮的引用计数。
///
/// 阅读栈里可能同时存在多个页面（网页渲染页上压着原生渲染页、分屏两栏），
/// 各自独立开关会让先退出的一页把仍在前台的页面熄屏。这里按持有者计数，
/// 归零才真正恢复系统行为。
class ReadingWakelock {
  const ReadingWakelock._();

  static int _holders = 0;

  static Future<void> acquire() async {
    _holders++;
    if (_holders != 1) return;
    try {
      await WakelockPlus.enable();
    } on Object {
      // 平台通道不可用（测试/桌面预览）时忽略，不影响阅读。
    }
  }

  static Future<void> release() async {
    if (_holders > 0) _holders--;
    if (_holders != 0) return;
    try {
      await WakelockPlus.disable();
    } on Object {
      // 同上：仅在常亮确实被打开时才会走到这里。
    }
  }

  /// 仅测试用：重置计数，避免用例之间互相影响。
  static void resetForTest() => _holders = 0;
}
