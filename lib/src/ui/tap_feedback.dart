import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 全局点击触感反馈：在应用根部监听单指轻点，位移超过触摸阈值（滚动/
/// 拖动）、按住过久（长按/选择）或出现多指时都不触发。是否启用由
/// 偏好设置里的点击振动开关控制。
class TapFeedbackRegion extends StatefulWidget {
  const TapFeedbackRegion({
    required this.enabled,
    required this.child,
    this.onTap,
    super.key,
  });

  final bool enabled;
  final Widget child;

  /// 触发时的动作，默认写入系统轻触振动；测试可注入计数回调。
  final VoidCallback? onTap;

  static void fire() {
    HapticFeedback.lightImpact();
  }

  @override
  State<TapFeedbackRegion> createState() => _TapFeedbackRegionState();
}

class _TapFeedbackRegionState extends State<TapFeedbackRegion> {
  /// 超过该时长视为长按（选择文本/长按菜单），不当作按钮轻点。
  static const Duration _maxTapDuration = Duration(milliseconds: 500);

  int? _pointer;
  Offset? _downPosition;
  Duration? _downTime;
  bool _cancelled = false;

  void _reset() {
    _pointer = null;
    _downPosition = null;
    _downTime = null;
    _cancelled = false;
  }

  void _handleDown(PointerDownEvent event) {
    if (!widget.enabled) return;
    if (_pointer != null) {
      _cancelled = true;
      return;
    }
    _pointer = event.pointer;
    _downPosition = event.position;
    _downTime = event.timeStamp;
    _cancelled = false;
  }

  void _handleMove(PointerMoveEvent event) {
    if (!widget.enabled || event.pointer != _pointer) return;
    final start = _downPosition;
    if (start != null && (event.position - start).distance > kTouchSlop) {
      _cancelled = true;
    }
  }

  void _handleUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final start = _downPosition;
    final downAt = _downTime;
    final cancelled = _cancelled || !widget.enabled;
    _reset();
    if (cancelled || start == null || downAt == null) return;
    if ((event.position - start).distance > kTouchSlop) return;
    if (event.timeStamp - downAt > _maxTapDuration) return;
    (widget.onTap ?? TapFeedbackRegion.fire)();
  }

  void _handleCancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _reset();
  }

  @override
  void didUpdateWidget(TapFeedbackRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _reset();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handleDown,
      onPointerMove: _handleMove,
      onPointerUp: _handleUp,
      onPointerCancel: _handleCancel,
      child: widget.child,
    );
  }
}
