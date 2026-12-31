import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../git/sync_service.dart';
import '../i18n/app_strings.dart';
import '../utils/dir_size.dart';
import 'home_feed.dart';

/// 克隆进度的展示文案（通知栏、应用内横幅、测试共用）。
String formatCloneProgress(CloneProgress progress, AppStrings strings) {
  final bytes = formatBytes(progress.receivedBytes);
  final fraction = progress.fraction;
  if (fraction == null) {
    return progress.receivedObjects > 0
        ? strings(
            'clone.objects',
            args: {'objects': progress.receivedObjects, 'bytes': bytes},
          )
        : bytes;
  }
  final percent = (fraction * 100).round();
  return '$percent% · ${strings('clone.transfer', args: {'received': progress.receivedObjects, 'total': progress.totalObjects, 'bytes': bytes})}';
}

/// 原生后台克隆通知通道。
///
/// Android 由前台服务维护一条常驻状态栏通知（进度条 + 取消按钮），
/// 完成/失败时改为可点击返回应用的普通通知；通道不可用（iOS、测试环境）
/// 时静默降级为应用内横幅，不影响克隆本身。
class CloneNotificationChannel {
  const CloneNotificationChannel._();

  static const MethodChannel channel = MethodChannel('app_clone');

  static VoidCallback? _onCancel;
  static bool _handlerInstalled = false;

  /// 注册/清除通知栏「取消」回调（原生 → Dart）。
  static void setCancelHandler(VoidCallback? handler) {
    _onCancel = handler;
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'cancel') {
        _onCancel?.call();
        return true;
      }
      return null;
    });
  }

  static Future<void> start({
    required String repo,
    required String detail,
    required bool cancellable,
  }) => _invoke('start', {
    'repo': repo,
    'detail': detail,
    'cancellable': cancellable,
  });

  static Future<void> update({
    required String repo,
    required String detail,
    required double? fraction,
    required bool cancellable,
  }) => _invoke('update', {
    'repo': repo,
    'detail': detail,
    'fraction': fraction ?? -1.0,
    'cancellable': cancellable,
  });

  static Future<void> finish({
    required String repo,
    required CloneFinishKind kind,
    String? message,
  }) => _invoke('finish', {
    'repo': repo,
    'kind': kind.name,
    if (message != null && message.isNotEmpty)
      'message': message.length > 300
          ? '${message.substring(0, 300)}…'
          : message,
  });

  static Future<void> _invoke(String method, Map<String, Object?> args) async {
    try {
      await channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // 平台未实现该通道（iOS / 测试环境）：由应用内横幅兜底
    } on PlatformException {
      // 通知权限受限或前台服务启动失败：不打断克隆
    }
  }
}

enum CloneFinishKind { success, failed, cancelled }

/// 当前后台克隆任务的状态快照（应用内横幅使用）。
class CloneTaskStatus {
  const CloneTaskStatus({
    required this.repoName,
    required this.detail,
    this.fraction,
    this.cancellable = true,
    this.cancelling = false,
  });

  final String repoName;
  final String detail;

  /// 0~1；null 表示不确定进度。
  final double? fraction;
  final bool cancellable;
  final bool cancelling;

  CloneTaskStatus copyWith({
    String? detail,
    double? fraction,
    bool? cancellable,
    bool? cancelling,
    bool clearFraction = false,
  }) => CloneTaskStatus(
    repoName: repoName,
    detail: detail ?? this.detail,
    fraction: clearFraction ? null : (fraction ?? this.fraction),
    cancellable: cancellable ?? this.cancellable,
    cancelling: cancelling ?? this.cancelling,
  );
}

/// 一次后台克隆任务的句柄：汇报进度、切换阶段、结束任务并清理通知。
class CloneTaskHandle {
  CloneTaskHandle._(this._controller, this.repoName, this._cancelToken);

  final CloneTaskController _controller;
  final String repoName;
  final CloneCancelToken _cancelToken;

  bool get isCancelled => _cancelToken.isCancelled;

  void updateProgress(CloneProgress progress) =>
      _controller._updateProgress(this, progress);

  /// 更新阶段文案（如「正在检出文件…」）；可顺便撤销通知栏取消按钮。
  Future<void> setStage(String detail, {bool? cancellable}) =>
      _controller._setStage(this, detail, cancellable: cancellable);

  Future<void> finish({required CloneFinishKind kind, String? message}) =>
      _controller._finish(this, kind: kind, message: message);
}

/// 全局后台克隆任务控制器：持有唯一在途任务，向原生通知通道与
/// 应用内横幅同步进度，并接收通知栏的取消操作。
class CloneTaskController extends ChangeNotifier {
  CloneTaskController({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static final CloneTaskController instance = CloneTaskController();

  /// 通知栏进度刷新最小间隔，避免 libgit2 高频回调刷屏。
  static const Duration notificationInterval = Duration(milliseconds: 250);

  final DateTime Function() _now;
  AppStrings _strings = AppStrings.en;
  CloneTaskStatus? _active;
  CloneCancelToken? _cancelToken;
  CloneTaskHandle? _handle;
  DateTime? _lastNotificationAt;
  double? _lastNotificationFraction;
  int _reposRevision = 0;
  Future<void> _nativeQueue = Future<void>.value();

  CloneTaskStatus? get active => _active;
  bool get isCloning => _active != null;

  /// 仓库列表变更计数：仓库页重新克隆完成/失败后通知首页刷新。
  int get reposRevision => _reposRevision;

  /// 原生通知调用按顺序串行执行，避免进度 update 晚于 finish 到达。
  Future<void> whenNotificationsSent() => _nativeQueue;

  CloneTaskHandle begin({
    required String repoName,
    required CloneCancelToken cancelToken,
    bool cancellable = true,
    AppStrings? strings,
    String? initialDetail,
  }) {
    if (_active != null) {
      throw StateError('A clone task is already running');
    }
    _strings = strings ?? AppStrings.en;
    final detail = initialDetail ?? _strings('common.connecting');
    final status = CloneTaskStatus(
      repoName: repoName,
      detail: detail,
      cancellable: cancellable,
    );
    final handle = CloneTaskHandle._(this, repoName, cancelToken);
    _active = status;
    _cancelToken = cancelToken;
    _handle = handle;
    _lastNotificationAt = null;
    _lastNotificationFraction = null;
    CloneNotificationChannel.setCancelHandler(requestCancel);
    notifyListeners();
    unawaited(
      _enqueueNative(
        () => CloneNotificationChannel.start(
          repo: repoName,
          detail: detail,
          cancellable: cancellable,
        ),
      ),
    );
    return handle;
  }

  /// 通知栏取消按钮 / 应用内取消按钮触发的取消请求。
  void requestCancel() {
    final status = _active;
    if (status == null || status.cancelling || !status.cancellable) return;
    _cancelToken?.cancel();
    final updated = status.copyWith(
      detail: _strings('clone.cancelling'),
      clearFraction: true,
      cancellable: false,
      cancelling: true,
    );
    _active = updated;
    _lastNotificationAt = _now();
    _lastNotificationFraction = null;
    notifyListeners();
    unawaited(
      _enqueueNative(
        () => CloneNotificationChannel.update(
          repo: status.repoName,
          detail: updated.detail,
          fraction: null,
          cancellable: false,
        ),
      ),
    );
  }

  void markReposChanged() {
    _reposRevision++;
    notifyListeners();
  }

  void _updateProgress(CloneTaskHandle handle, CloneProgress progress) {
    if (!identical(_handle, handle)) return;
    final status = _active;
    if (status == null) return;
    // 取消后保留「正在取消…」文案，等 clone 在下一次进度回调处收尾。
    if (status.cancelling) return;
    final detail = formatCloneProgress(progress, _strings);
    final fraction = progress.fraction;
    _active = status.copyWith(detail: detail, fraction: fraction);
    notifyListeners();

    final now = _now();
    final lastAt = _lastNotificationAt;
    final changedKind =
        (fraction == null) != (_lastNotificationFraction == null);
    final reachedEnd =
        fraction != null &&
        fraction >= 1.0 &&
        _lastNotificationFraction != fraction;
    final due =
        lastAt == null || now.difference(lastAt) >= notificationInterval;
    if (!due && !changedKind && !reachedEnd) return;
    _lastNotificationAt = now;
    _lastNotificationFraction = fraction;
    unawaited(
      _enqueueNative(
        () => CloneNotificationChannel.update(
          repo: status.repoName,
          detail: detail,
          fraction: fraction,
          cancellable: status.cancellable,
        ),
      ),
    );
  }

  Future<void> _setStage(
    CloneTaskHandle handle,
    String detail, {
    bool? cancellable,
  }) {
    if (!identical(_handle, handle)) return _nativeQueue;
    final status = _active;
    if (status == null) return _nativeQueue;
    final updated = status.copyWith(
      detail: detail,
      clearFraction: true,
      cancellable: cancellable ?? status.cancellable,
    );
    _active = updated;
    _lastNotificationAt = _now();
    _lastNotificationFraction = null;
    notifyListeners();
    return _enqueueNative(
      () => CloneNotificationChannel.update(
        repo: status.repoName,
        detail: detail,
        fraction: null,
        cancellable: updated.cancellable,
      ),
    );
  }

  Future<void> _finish(
    CloneTaskHandle handle, {
    required CloneFinishKind kind,
    String? message,
  }) {
    if (!identical(_handle, handle)) return _nativeQueue;
    final repo = _active?.repoName ?? handle.repoName;
    _active = null;
    _cancelToken = null;
    _handle = null;
    CloneNotificationChannel.setCancelHandler(null);
    notifyListeners();
    return _enqueueNative(
      () => CloneNotificationChannel.finish(
        repo: repo,
        kind: kind,
        message: message,
      ),
    );
  }

  Future<void> _enqueueNative(Future<void> Function() action) {
    final next = _nativeQueue.then((_) => action());
    _nativeQueue = next;
    return next;
  }
}

/// 首页/仓库页顶部的非阻塞克隆进度条：与系统通知同步显示进度，
/// 并提供取消入口；任务结束后自动隐藏。
class CloneProgressBanner extends StatelessWidget {
  const CloneProgressBanner({this.controller, this.onCancel, super.key});

  final CloneTaskController? controller;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final taskController = controller ?? CloneTaskController.instance;
    final tokens = HomeTokens.of(context);
    final strings = context.strings;
    return ListenableBuilder(
      listenable: taskController,
      builder: (context, _) {
        final task = taskController.active;
        if (task == null) return const SizedBox.shrink();
        return Material(
          key: const ValueKey('clone-progress-banner'),
          color: tokens.card,
          child: Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.divider)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: tokens.green,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings(
                              'clone.bannerTitle',
                              args: {'name': task.repoName},
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: tokens.title,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            task.detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: tokens.meta),
                          ),
                        ],
                      ),
                    ),
                    if (task.cancellable)
                      TextButton(
                        onPressed: task.cancelling
                            ? null
                            : (onCancel ?? taskController.requestCancel),
                        child: Text(strings('common.cancel')),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: task.fraction,
                    minHeight: 2.5,
                    backgroundColor: tokens.divider,
                    color: tokens.green,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
