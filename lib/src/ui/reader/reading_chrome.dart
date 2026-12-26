import 'package:flutter/foundation.dart';

/// Shared immersive-reading chrome state for note, book and code views.
///
/// The chrome (app bar, reader footer and breadcrumb) starts visible. When
/// auto-hide is enabled, scrolling down hides it, scrolling up reveals it, and
/// tapping the reading surface toggles full screen. System back also restores
/// the chrome; no floating exit control is shown (matching browser
/// auto-hiding address bars without resizing the content).
class ReadingChromeController extends ChangeNotifier {
  /// Accumulated scroll distance needed before hiding or revealing the chrome.
  static const double scrollThreshold = 6;

  bool _hidden = false;
  bool _autoHideEnabled = true;
  double _scrollDelta = 0;

  bool get hidden => _hidden;
  bool get visible => !_hidden;
  bool get autoHideEnabled => _autoHideEnabled;

  void setAutoHide(bool enabled) {
    if (_autoHideEnabled == enabled) return;
    _autoHideEnabled = enabled;
    if (!enabled && _hidden) {
      _hidden = false;
      _scrollDelta = 0;
      notifyListeners();
    }
  }

  void setHidden(bool hidden) {
    if (_hidden == hidden) return;
    if (hidden && !_autoHideEnabled) return;
    _hidden = hidden;
    _scrollDelta = 0;
    notifyListeners();
  }

  void hide() => setHidden(true);
  void show() => setHidden(false);
  void toggle() {
    if (_hidden) {
      show();
    } else if (_autoHideEnabled) {
      hide();
    }
  }

  /// Explicit exit control (and system back) restores the visible chrome.
  void exitFullscreen() => show();

  void reset() {
    _scrollDelta = 0;
    setHidden(false);
  }

  /// Scroll-driven chrome visibility used by the Flutter code view.
  void handleScrollDelta(double delta) {
    if (!_autoHideEnabled || delta == 0) return;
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
    if (!_autoHideEnabled) return;
    if (direction > 0) {
      hide();
    } else if (direction < 0) {
      show();
    }
  }
}
