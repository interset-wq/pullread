import 'package:flutter/material.dart';

import '../../i18n/app_strings.dart';

/// Shared immersive-reading chrome state for note, book and code views.
///
/// The chrome (app bar, reader footer and breadcrumb) starts visible. Scrolling
/// down hides it, scrolling up reveals it, and tapping the reading surface
/// toggles full screen. A floating exit control is shown whenever the chrome is
/// hidden so every view keeps an explicit way out.
class ReadingChromeController extends ChangeNotifier {
  /// Accumulated scroll distance needed before hiding or revealing the chrome.
  static const double scrollThreshold = 6;

  bool _hidden = false;
  double _scrollDelta = 0;

  bool get hidden => _hidden;
  bool get visible => !_hidden;

  void setHidden(bool hidden) {
    if (_hidden == hidden) return;
    _hidden = hidden;
    _scrollDelta = 0;
    notifyListeners();
  }

  void hide() => setHidden(true);
  void show() => setHidden(false);
  void toggle() => setHidden(!_hidden);

  /// Explicit exit control (and system back) restores the visible chrome.
  void exitFullscreen() => show();

  void reset() {
    _scrollDelta = 0;
    setHidden(false);
  }

  /// Scroll-driven chrome visibility used by the Flutter code view.
  void handleScrollDelta(double delta) {
    if (delta == 0) return;
    _scrollDelta += delta;
    if (_scrollDelta >= scrollThreshold) {
      _scrollDelta = 0;
      hide();
    } else if (_scrollDelta <= -scrollThreshold) {
      _scrollDelta = 0;
      show();
    }
  }

  /// Direction from the WebView scroll bridge: positive is down, negative up.
  void handleScrollDirection(int direction) {
    if (direction > 0) {
      hide();
    } else if (direction < 0) {
      show();
    }
  }
}

/// Floating control kept on screen while immersive reading hides all bars.
class ImmersiveExitButton extends StatelessWidget {
  const ImmersiveExitButton({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface.withValues(alpha: 0.92),
      elevation: 2,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: context.s('reader.exitFullscreen'),
        icon: const Icon(Icons.fullscreen_exit),
        onPressed: onPressed,
      ),
    );
  }
}
