import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';

import '../i18n/app_strings.dart';

/// Brand splash: white background with the centered PullRead mark and wordmark.
///
/// Shared by the startup bootstrap screen and the [HomePage] repository-loading
/// placeholder. The startup instance plays the bundled Lottie motion (generated
/// from `design/icons/splash_animated.svg` with svg2lottie), then fades the app
/// name in below the mark; the home placeholder passes [animate] false so
/// entering the home page never replays the entrance.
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

  /// Duration of the wordmark fade/slide after the logo settles.
  static const Duration nameRevealDuration = Duration(milliseconds: 420);

  /// How long the fully visible wordmark is held before [onCompleted] fires.
  static const Duration nameHoldDuration = Duration(milliseconds: 280);

  /// Total wordmark phase: reveal plus hold.
  static const Duration namePhaseDuration = Duration(milliseconds: 700);

  /// Total duration of the logo animation plus wordmark reveal and hold.
  static const Duration totalDuration = Duration(milliseconds: 2500);

  final double logoWidth;

  /// Whether to play the Lottie entrance. Disabled for the static home
  /// placeholder and automatically bypassed when system animations are off.
  final bool animate;

  /// Called once after the entrance sequence (logo animation and wordmark
  /// reveal) finishes. Not called when [animate] is false or system animations
  /// are disabled.
  final VoidCallback? onCompleted;

  @override
  State<BrandSplash> createState() => _BrandSplashState();
}

class _BrandSplashState extends State<BrandSplash>
    with TickerProviderStateMixin {
  AnimationController? _controller;
  AnimationController? _nameController;
  Animation<double>? _nameOpacity;
  Animation<Offset>? _nameOffset;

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
      final nameController = AnimationController(
        vsync: this,
        duration: BrandSplash.namePhaseDuration,
      );
      final reveal = nameController.drive(
        CurveTween(
          curve: Interval(
            0,
            BrandSplash.nameRevealDuration.inMilliseconds /
                BrandSplash.namePhaseDuration.inMilliseconds,
            curve: Curves.easeOutCubic,
          ),
        ),
      );
      _nameOpacity = reveal;
      _nameOffset = Tween<Offset>(
        begin: const Offset(0, 0.2),
        end: Offset.zero,
      ).animate(reveal);
      _controller = controller;
      _nameController = nameController;
      controller.addStatusListener(_onLogoStatus);
      nameController.addStatusListener(_onNameStatus);
      controller.forward();
    } else {
      _disposeControllers();
    }
  }

  void _onLogoStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _nameController?.forward();
  }

  void _onNameStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      widget.onCompleted?.call();
    }
  }

  void _disposeControllers() {
    _controller?.removeStatusListener(_onLogoStatus);
    _nameController?.removeStatusListener(_onNameStatus);
    _controller?.dispose();
    _nameController?.dispose();
    _controller = null;
    _nameController = null;
    _nameOpacity = null;
    _nameOffset = null;
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  AppStrings _resolveStrings(BuildContext context) {
    final localized = Localizations.of<AppStrings>(context, AppStrings);
    if (localized != null) return localized;
    return AppStrings.forLocale(PlatformDispatcher.instance.locale);
  }

  @override
  Widget build(BuildContext context) {
    final strings = _resolveStrings(context);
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
    // Resolve the platform font from the theme explicitly: before MaterialApp
    // exists the splash gets the engine default font, while inside MaterialApp
    // without a Material ancestor it would inherit the fallback error text
    // style (monospace). Keeping the wordmark isolated prevents a visible font
    // jump when the animated splash hands over to the home placeholder.
    final wordmarkFontFamily = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.fontFamily;
    final nameText = Text(
      strings.get('about.appName'),
      textAlign: TextAlign.center,
      style: TextStyle(
        inherit: false,
        fontFamily: wordmarkFontFamily,
        fontSize: 24,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
        height: 1.2,
        color: const Color(0xFF1F6F54),
        decoration: TextDecoration.none,
      ),
    );
    final nameOpacity = _nameOpacity;
    final nameOffset = _nameOffset;
    final name = nameOpacity != null && nameOffset != null
        ? FadeTransition(
            opacity: nameOpacity,
            child: SlideTransition(position: nameOffset, child: nameText),
          )
        : nameText;
    // May run outside MaterialApp (startup has no Directionality ancestor).
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Colors.white,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [logo, const SizedBox(height: 4), name],
          ),
        ),
      ),
    );
  }
}
