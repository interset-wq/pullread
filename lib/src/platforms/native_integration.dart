import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// Actions that native integrations (launcher shortcuts, home screen widgets)
/// can ask the Flutter shell to perform.
enum NativeShortcutAction { continueReading, bookshelf, search, updates }

const _actionIds = <NativeShortcutAction, String>{
  NativeShortcutAction.continueReading: 'continue',
  NativeShortcutAction.bookshelf: 'bookshelf',
  NativeShortcutAction.search: 'search',
  NativeShortcutAction.updates: 'updates',
};

String nativeShortcutId(NativeShortcutAction action) => _actionIds[action]!;

NativeShortcutAction? parseNativeShortcutAction(Object? raw) {
  if (raw is! String) return null;
  final normalized = raw.trim();
  for (final entry in _actionIds.entries) {
    if (entry.value == normalized) return entry.key;
  }
  return null;
}

/// One launcher long-press shortcut item.
class NativeShortcutItem {
  const NativeShortcutItem({
    required this.action,
    required this.label,
    this.description = '',
  });

  final NativeShortcutAction action;
  final String label;
  final String description;

  Map<String, Object?> toJson() => {
    'id': nativeShortcutId(action),
    'label': label,
    if (description.isNotEmpty) 'description': description,
  };
}

/// Summary shown by the Android home screen widget (and future platforms).
class NativeWidgetPayload {
  const NativeWidgetPayload({
    required this.header,
    required this.title,
    required this.subtitle,
    this.progress = -1,
    this.action = NativeShortcutAction.continueReading,
    this.coverBase = '#1F6F54',
    this.coverSecond = '#15523E',
    this.coverAccent = '#F5B301',
    this.coverInitial = '?',
    this.cta = '',
  });

  final String header;
  final String title;
  final String subtitle;

  /// 0..1 reading fraction; negative hides the progress bar.
  final double progress;
  final NativeShortcutAction action;

  /// Generated cover palette shared with the Flutter bookshelf covers.
  final String coverBase;
  final String coverSecond;
  final String coverAccent;
  final String coverInitial;
  final String cta;

  Map<String, Object?> toJson() {
    final value = progress.isFinite ? progress : -1.0;
    return {
      'header': header,
      'title': title,
      'subtitle': subtitle,
      'progress': value < 0 ? -1.0 : value.clamp(0.0, 1.0),
      'action': nativeShortcutId(action),
      'coverBase': coverBase,
      'coverSecond': coverSecond,
      'coverAccent': coverAccent,
      'coverInitial': coverInitial,
      'cta': cta,
    };
  }
}

/// Bridge for system integrations: launcher shortcuts and home screen widgets.
///
/// The native side stores pending actions launched from a shortcut/widget
/// (including cold starts) until [takePendingAction] consumes them, and pushes
/// warm actions through the `onAction` method call.
class NativeIntegration {
  NativeIntegration({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'pullread/native';

  static final NativeIntegration instance = NativeIntegration();

  final MethodChannel _channel;
  final StreamController<NativeShortcutAction> _actions =
      StreamController<NativeShortcutAction>.broadcast();
  bool _attached = false;
  String? _lastShortcutsSignature;
  String? _lastWidgetSignature;

  Stream<NativeShortcutAction> get actions => _actions.stream;

  /// Installs the native -> Dart action callback once.
  void attach() {
    if (_attached) return;
    _attached = true;
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onAction') {
      final action = parseNativeShortcutAction(call.arguments);
      if (action != null) _actions.add(action);
    }
    return null;
  }

  /// Returns and clears a shortcut/widget action that launched the app.
  Future<NativeShortcutAction?> takePendingAction() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('getPendingAction');
      return parseNativeShortcutAction(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> setShortcuts(List<NativeShortcutItem> items) async {
    try {
      await _channel.invokeMethod<Object?>('setShortcuts', {
        'shortcuts': [for (final item in items) item.toJson()],
      });
    } on MissingPluginException {
      // Native integration is unavailable (tests, unsupported platforms).
    } on PlatformException {
      // Shortcuts are best-effort system metadata.
    }
  }

  Future<void> updateWidget(NativeWidgetPayload payload) async {
    try {
      await _channel.invokeMethod<Object?>('updateWidget', payload.toJson());
    } on MissingPluginException {
      // Native integration is unavailable (tests, unsupported platforms).
    } on PlatformException {
      // Widget updates are best-effort visual state.
    }
  }

  /// Pushes the current shell state to native, skipping identical updates.
  Future<void> sync({
    required List<NativeShortcutItem> shortcuts,
    required NativeWidgetPayload widget,
  }) async {
    final shortcutSignature = jsonEncode([
      for (final item in shortcuts) item.toJson(),
    ]);
    if (shortcutSignature != _lastShortcutsSignature) {
      _lastShortcutsSignature = shortcutSignature;
      await setShortcuts(shortcuts);
    }
    final widgetSignature = jsonEncode(widget.toJson());
    if (widgetSignature != _lastWidgetSignature) {
      _lastWidgetSignature = widgetSignature;
      await updateWidget(widget);
    }
  }

  /// Clears sync dedupe state (used by tests).
  void resetForTest() {
    _lastShortcutsSignature = null;
    _lastWidgetSignature = null;
  }
}
