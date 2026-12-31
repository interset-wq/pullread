import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';

/// Brand splash: white background with the centered PullRead mark.
///
/// Shared by the startup bootstrap screen and the [HomePage] repository-loading
/// placeholder. The startup instance plays the bundled Lottie motion (generated
/// from `design/icons/splash_animated.svg` with svg2lottie); the home placeholder
/// passes [animate] false so entering the home page never replays the entrance.
class BrandSplash extends StatefulWidget {
  const BrandSplash({
    super.key,
    this.logoWidth = 160,
    this.animate = true,
    this.onCompleted,
  });

  /// Duration of the bundled [splash.json] entrance animation (108 frames at
  /// 60 fps). Kept in sync with the asset by test.
  static const Duration animationDuration = Duration(milliseconds: 1800);

  final double logoWidth;

  /// Whether to play the Lottie entrance. Disabled for the static home
  /// placeholder and automatically bypassed when system animations are off.
  final bool animate;

  /// Called once when the entrance animation reaches its final frame. Not
  /// called when [animate] is false or system animations are disabled.
  final VoidCallback? onCompleted;

  @override
  State<BrandSplash> createState() => _BrandSplashState();
}

class _BrandSplashState extends State<BrandSplash>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant BrandSplash oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  bool get _animationsDisabled {
    final media = MediaQuery.maybeOf(context);
    if (media != null) return media.disableAnimations;
    return WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
  }

  void _syncAnimation() {
    final shouldAnimate = widget.animate && !_animationsDisabled;
    if (shouldAnimate) {
      if (_controller != null) return;
      final controller = AnimationController(
        vsync: this,
        duration: BrandSplash.animationDuration,
      );
      _controller = controller;
      controller.addStatusListener(_onStatus);
      controller.forward();
    } else if (_controller != null) {
      _controller!.dispose();
      _controller = null;
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      widget.onCompleted?.call();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final staticLogo = SvgPicture.asset(
      'design/icons/icon_page_transparent.svg',
      width: widget.logoWidth,
    );
    final controller = _controller;
    final logo = controller != null
        ? Lottie.asset(
            'assets/lottie/splash.json',
            controller: controller,
            width: widget.logoWidth,
            height: widget.logoWidth,
            fit: BoxFit.contain,
            frameBuilder: (context, child, composition) =>
                composition == null ? staticLogo : child,
            errorBuilder: (context, error, stackTrace) => staticLogo,
          )
        : staticLogo;
    // May run outside MaterialApp (startup has no Directionality ancestor).
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Colors.white,
        child: Center(child: logo),
      ),
    );
  }
}
