import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Playback state reported by the native read-aloud engine.
enum ReadAloudState { stopped, playing, paused }

/// Raised when the platform text-to-speech engine cannot start a session.
class ReadAloudException implements Exception {
  const ReadAloudException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Decodes the JSON returned by `window.reader.speechSegments()`.
///
/// Android's `evaluateJavascript` returns a JSON-encoded string (so a string
/// result carries outer quotes while iOS returns the raw string), so this
/// unwraps one string layer before parsing the segment list.
List<String> decodeReadAloudSegments(Object? raw) {
  Object? value = raw;
  if (value is String) {
    var text = value.trim();
    if (text.isEmpty || text == 'null' || text == 'undefined') return const [];
    try {
      final once = jsonDecode(text);
      if (once is String) {
        text = once.trim();
        if (text.isEmpty || text == 'null') return const [];
        value = jsonDecode(text);
      } else {
        value = once;
      }
    } on Object {
      return const [];
    }
  }
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
}

/// Clamps persisted/user speech rates to the range supported by both engines.
double normalizeReadAloudRate(double value) => value.clamp(0.5, 2.0).toDouble();

/// Picks a speech language from the document text, falling back to the UI
/// language for Latin-only documents.
String detectReadAloudLanguage(
  List<String> segments, {
  required String uiLanguageCode,
}) {
  final sample = segments.take(6).join(' ');
  if (RegExp(r'[\u4e00-\u9fff]').hasMatch(sample)) return 'zh-CN';
  if (RegExp(r'[\u3040-\u30ff]').hasMatch(sample)) return 'ja-JP';
  if (RegExp(r'[\uac00-\ud7af]').hasMatch(sample)) return 'ko-KR';
  return uiLanguageCode.toLowerCase().startsWith('zh') ? 'zh-CN' : 'en-US';
}

/// Single global read-aloud session backed by the `pullread/tts` channel.
///
/// The native Android service / iOS speech synthesizer owns the utterance
/// queue so playback keeps running when the app is backgrounded or the screen
/// locks. This controller keeps the active session metadata, forwards controls
/// and publishes index/state updates to the reader page.
class ReadAloudController extends ChangeNotifier {
  ReadAloudController._();

  static final ReadAloudController instance = ReadAloudController._();

  static const MethodChannel channel = MethodChannel('pullread/tts');

  ReadAloudState _state = ReadAloudState.stopped;
  int _sessionId = 0;
  List<String> _segments = const [];
  int _index = 0;
  double _rate = 1.0;
  int _completionSerial = 0;
  int _errorSerial = 0;
  String? _lastError;
  Map<String, Object?>? _lastStartArgs;
  bool _handlerRegistered = false;

  ReadAloudState get state => _state;
  int get sessionId => _sessionId;
  int get segmentCount => _segments.length;
  int get index => _index;
  double get rate => _rate;
  int get completionSerial => _completionSerial;
  int get errorSerial => _errorSerial;
  String? get lastError => _lastError;
  bool get isActive => _state != ReadAloudState.stopped;
  bool get isPlaying => _state == ReadAloudState.playing;
  bool get isPaused => _state == ReadAloudState.paused;

  void _ensureHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<int> start({
    required List<String> segments,
    int startIndex = 0,
    double rate = 1.0,
    required String language,
    required String title,
    required String notificationTitle,
    required String pausedLabel,
    required String pauseLabel,
    required String resumeLabel,
    required String stopLabel,
    required String channelName,
  }) async {
    if (segments.isEmpty) {
      throw const ReadAloudException('No readable text');
    }
    _ensureHandler();
    final clampedRate = normalizeReadAloudRate(rate);
    final safeIndex = startIndex.clamp(0, segments.length - 1);
    final args = <String, Object?>{
      'segments': List<String>.unmodifiable(segments),
      'startIndex': safeIndex,
      'rate': clampedRate,
      'language': language,
      'title': title,
      'notificationTitle': notificationTitle,
      'pausedLabel': pausedLabel,
      'pauseLabel': pauseLabel,
      'resumeLabel': resumeLabel,
      'stopLabel': stopLabel,
      'channelName': channelName,
    };
    final nextSession = _sessionId + 1;
    _sessionId = nextSession;
    _segments = List<String>.unmodifiable(segments);
    _index = safeIndex;
    _rate = clampedRate;
    _lastStartArgs = args;
    _state = ReadAloudState.playing;
    try {
      await channel.invokeMethod<void>('start', args);
    } on Object catch (error) {
      if (_sessionId == nextSession) {
        _state = ReadAloudState.stopped;
        _segments = const [];
        _lastStartArgs = null;
        notifyListeners();
      }
      throw ReadAloudException('$error');
    }
    notifyListeners();
    return nextSession;
  }

  Future<void> pause() async {
    if (_state != ReadAloudState.playing) return;
    _state = ReadAloudState.paused;
    notifyListeners();
    try {
      await channel.invokeMethod<void>('pause');
    } on Object {
      // The native side may already be stopped; UI state remains consistent.
    }
  }

  Future<void> resume() async {
    if (_state != ReadAloudState.paused) return;
    _state = ReadAloudState.playing;
    notifyListeners();
    try {
      await channel.invokeMethod<void>('resume');
    } on Object {
      // Ignore: a failed resume is followed by the native error callback.
    }
  }

  Future<void> restart() async {
    final args = _lastStartArgs;
    if (args == null || _segments.isEmpty) return;
    _ensureHandler();
    final next = <String, Object?>{...args, 'startIndex': 0};
    _index = 0;
    _state = ReadAloudState.playing;
    notifyListeners();
    try {
      await channel.invokeMethod<void>('start', next);
    } on Object catch (error) {
      _state = ReadAloudState.stopped;
      notifyListeners();
      throw ReadAloudException('$error');
    }
  }

  Future<void> setRate(double rate) async {
    final value = normalizeReadAloudRate(rate);
    if (value == _rate) return;
    _rate = value;
    final args = _lastStartArgs;
    if (args != null) {
      _lastStartArgs = <String, Object?>{...args, 'rate': value};
    }
    notifyListeners();
    try {
      await channel.invokeMethod<void>('setRate', {'rate': value});
    } on Object {
      // Keep the local preference; the next start uses it anyway.
    }
  }

  Future<void> stop() async {
    if (_state == ReadAloudState.stopped && _lastStartArgs == null) return;
    _state = ReadAloudState.stopped;
    _segments = const [];
    _lastStartArgs = null;
    notifyListeners();
    try {
      await channel.invokeMethod<void>('stop');
    } on Object {
      // Nothing left to stop if the platform side is unavailable.
    }
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onProgress':
        final args = call.arguments;
        final raw = args is Map ? args['index'] : args;
        if (raw is! num || _state == ReadAloudState.stopped) return null;
        final maxIndex = _segments.isEmpty ? 0 : _segments.length - 1;
        final next = raw.toInt().clamp(0, maxIndex);
        if (next != _index || _state != ReadAloudState.playing) {
          _index = next;
          _state = ReadAloudState.playing;
          notifyListeners();
        }
      case 'onState':
        final args = call.arguments;
        final raw = args is Map ? args['state'] : args;
        final value = raw is String ? raw : '';
        switch (value) {
          case 'playing':
            if (_state != ReadAloudState.stopped &&
                _state != ReadAloudState.playing) {
              _state = ReadAloudState.playing;
              notifyListeners();
            }
          case 'paused':
            if (_state != ReadAloudState.stopped &&
                _state != ReadAloudState.paused) {
              _state = ReadAloudState.paused;
              notifyListeners();
            }
          case 'completed':
            if (_state != ReadAloudState.stopped) {
              _state = ReadAloudState.stopped;
              _segments = const [];
              _lastStartArgs = null;
              _completionSerial++;
              notifyListeners();
            }
          case 'stopped':
            if (_state != ReadAloudState.stopped) {
              _state = ReadAloudState.stopped;
              _segments = const [];
              _lastStartArgs = null;
              notifyListeners();
            }
        }
      case 'onError':
        final args = call.arguments;
        final raw = args is Map ? args['message'] : args;
        _lastError = raw?.toString();
        _state = ReadAloudState.stopped;
        _segments = const [];
        _lastStartArgs = null;
        _errorSerial++;
        notifyListeners();
    }
    return null;
  }

  /// Clears in-memory session state between widget tests.
  @visibleForTesting
  void resetForTest() {
    _state = ReadAloudState.stopped;
    _sessionId = 0;
    _segments = const [];
    _index = 0;
    _rate = 1.0;
    _completionSerial = 0;
    _errorSerial = 0;
    _lastError = null;
    _lastStartArgs = null;
  }
}
