import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Host bridge for selecting text in the reader.
///
/// On Android the system text-selection ActionMode is the only menu the user
/// sees (Copy, Share, Select all plus OEM/translation/AI entries added by the
/// platform). PullRead injects its Highlight and Note actions into that same
/// menu, so its actions can never be covered by another floating toolbar.
/// Other platforms use the WebView's own selection toolbar, docked away from
/// the selection while the system edit menu stays usable.
class SelectionMenuChannel {
  SelectionMenuChannel(this._onAction);

  static const MethodChannel channel = MethodChannel('pullread/selection');

  @visibleForTesting
  static bool debugForceNativeMenu = false;

  /// Platform natively merges reader actions into its selection menu.
  static bool get usesNativeMenu => debugForceNativeMenu || Platform.isAndroid;

  /// The channel is process-wide, while each reader page owns its channel
  /// instance. Route actions to the page that most recently enabled the menu
  /// instead of whatever instance happened to configure or dispose last.
  static SelectionMenuChannel? _active;
  static bool _handlerInstalled = false;

  final Future<void> Function(String action) _onAction;

  static void _ensureHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    channel.setMethodCallHandler(_handle);
  }

  static Future<Object?> _handle(MethodCall call) async {
    if (call.method == 'action' && call.arguments is String) {
      final active = _active;
      if (active == null) return null;
      await active._onAction(call.arguments as String);
      return 'ok';
    }
    return null;
  }

  Future<void> configure({
    required String highlightLabel,
    required String noteLabel,
    String? explainLabel,
    required bool enabled,
  }) async {
    if (!usesNativeMenu) return;
    if (!enabled) {
      // A background route losing its modal focus must not disable the menu
      // of the reader page that is still on top.
      if (!identical(_active, this)) return;
      _active = null;
    } else {
      _ensureHandler();
      _active = this;
    }
    try {
      await channel.invokeMethod<void>('configure', {
        'enabled': enabled,
        'highlight': highlightLabel,
        'note': noteLabel,
        'explain': ?explainLabel,
      });
    } on MissingPluginException {
      // Widget tests and non-Android hosts have no native selection menu.
    } on PlatformException {
      // Keep the WebView toolbar as a fallback if the host rejects injection.
    }
  }

  Future<void> finishNativeMenu() async {
    if (!usesNativeMenu) return;
    try {
      await channel.invokeMethod<void>('finish');
    } on Object {
      // No active ActionMode or host not attached.
    }
  }

  void dispose() {
    if (!usesNativeMenu) return;
    if (!identical(_active, this)) return;
    _active = null;
    // The handler stays installed within the process so the reader page
    // underneath can re-enable the menu without losing native actions.
    channel
        .invokeMethod<void>('configure', {'enabled': false})
        .catchError((Object _) {});
  }

  /// Resets process-wide routing state between widget tests.
  @visibleForTesting
  static void resetForTest() {
    _active = null;
    _handlerInstalled = false;
    channel.setMethodCallHandler(null);
    debugForceNativeMenu = false;
  }
}

/// WebView-side mode matching [SelectionMenuChannel.usesNativeMenu].
String selectionMenuModeForPlatform() =>
    SelectionMenuChannel.usesNativeMenu ? 'native' : 'docked';
