import 'dart:io';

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

  static const MethodChannel _channel = MethodChannel('pullread/selection');

  /// Platform natively merges reader actions into its selection menu.
  static bool get usesNativeMenu => Platform.isAndroid;

  final Future<void> Function(String action) _onAction;
  bool _attached = false;

  Future<void> configure({
    required String highlightLabel,
    required String noteLabel,
    required bool enabled,
  }) async {
    if (!Platform.isAndroid) return;
    if (!_attached) {
      _channel.setMethodCallHandler(_handle);
      _attached = true;
    }
    try {
      await _channel.invokeMethod<void>('configure', {
        'enabled': enabled,
        'highlight': highlightLabel,
        'note': noteLabel,
      });
    } on MissingPluginException {
      // Widget tests and non-Android hosts have no native selection menu.
    } on PlatformException {
      // Keep the WebView toolbar as a fallback if the host rejects injection.
    }
  }

  Future<void> finishNativeMenu() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('finish');
    } on Object {
      // No active ActionMode or host not attached.
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    if (call.method == 'action' && call.arguments is String) {
      await _onAction(call.arguments as String);
      return 'ok';
    }
    return null;
  }

  void dispose() {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler(null);
    _attached = false;
    _channel
        .invokeMethod<void>('configure', {'enabled': false})
        .catchError((Object _) {});
  }
}

/// WebView-side mode matching [SelectionMenuChannel.usesNativeMenu].
String selectionMenuModeForPlatform() =>
    SelectionMenuChannel.usesNativeMenu ? 'native' : 'docked';
