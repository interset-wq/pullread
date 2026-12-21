import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';

/// Brand splash: white background with the centered PullRead mark.
///
/// Shared by the startup bootstrap screen and the [HomePage] repository-loading
/// placeholder. The startup instance plays the bundled Lottie motion (generated
/// from `design/icons/splash_animated.svg` with svg2lottie); the home placeholder
/// passes [animate] false so entering the home page never replays the entrance.
class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key, this.logoWidth = 160, this.animate = true});

  final double logoWidth;

  /// Whether to play the Lottie entrance. Disabled for the static home
  /// placeholder and automatically bypassed when system animations are off.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ??
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations;
    final staticLogo = SvgPicture.asset(
      'design/icons/icon_page_transparent.svg',
      width: logoWidth,
    );
    final logo = animate && !disableAnimations
        ? Lottie.asset(
            'assets/lottie/splash.json',
            width: logoWidth,
            height: logoWidth,
            fit: BoxFit.contain,
            repeat: false,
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
