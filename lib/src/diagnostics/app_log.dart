import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Severity of a diagnostics log entry.
enum AppLogLevel { info, warning, error }

extension AppLogLevelLabel on AppLogLevel {
  String get label => switch (this) {
    AppLogLevel.info => 'INFO',
    AppLogLevel.warning => 'WARN',
    AppLogLevel.error => 'ERROR',
  };
}

/// One diagnostics entry. Stored as a single JSON line on disk.
@immutable
class AppLogEntry {
  const AppLogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.details,
  });

  final DateTime timestamp;
  final AppLogLevel level;
  final String tag;
  final String message;
  final String? details;

  Map<String, Object?> toJson() => {
    'time': timestamp.toIso8601String(),
    'level': level.name,
    'tag': tag,
    'message': message,
    if (details != null) 'details': details,
  };

  static AppLogEntry? tryFromJson(Map<String, Object?> json) {
    final rawTime = json['time'];
    final timestamp = rawTime is String ? DateTime.tryParse(rawTime) : null;
    final message = json['message'];
    if (timestamp == null || message is! String) return null;
    final level = switch (json['level']) {
      'warning' => AppLogLevel.warning,
      'error' => AppLogLevel.error,
      _ => AppLogLevel.info,
    };
    return AppLogEntry(
      timestamp: timestamp,
      level: level,
      tag: json['tag'] is String ? json['tag'] as String : 'app',
      message: message,
      details: json['details'] is String ? json['details'] as String : null,
    );
  }

  String format() {
    final head =
        '${timestamp.toIso8601String()} [${level.label}] [$tag] $message';
    final extra = details;
    if (extra == null || extra.isEmpty) return head;
    return '$head\n$extra';
  }
}

/// Local-only diagnostics ring buffer.
///
/// Logs are kept in memory (latest [maxEntries]) and mirrored to
/// `<app support>/logs/diagnostics.jsonl`. Logging must never affect app
/// behaviour, so every I/O failure is swallowed. Common secret patterns are
/// redacted before an entry is stored or exported.
class AppLog extends ChangeNotifier {
  AppLog({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  static final AppLog instance = AppLog();

  static const int maxEntries = 500;
  static const int _maxMessageLength = 2000;
  static const int _maxDetailsLength = 6000;
  static const String _directoryName = 'logs';
  static const String _fileName = 'diagnostics.jsonl';

  final DateTime Function() _now;
  final List<AppLogEntry> _entries = [];
  File? _file;
  bool _initialized = false;
  bool _writeQueued = false;
  Future<void>? _initFuture;
  Future<void> _writeQueue = Future<void>.value();

  int get count => _entries.length;
  bool get initialized => _initialized;
  File? get file => _file;
  List<AppLogEntry> get entries => List<AppLogEntry>.unmodifiable(_entries);

  /// Loads persisted entries and merges them with anything logged before init.
  Future<void> init({Directory? directory}) {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _init(directory);
  }

  Future<void> _init(Directory? directory) async {
    final loaded = <AppLogEntry>[];
    File? file;
    try {
      final dir =
          directory ??
          Directory(
            p.join(
              (await getApplicationSupportDirectory()).path,
              _directoryName,
            ),
          );
      if (!dir.existsSync()) await dir.create(recursive: true);
      file = File(p.join(dir.path, _fileName));
      if (await file.exists()) {
        final lines = await file.readAsLines();
        final start = lines.length > maxEntries ? lines.length - maxEntries : 0;
        for (final line in lines.sublist(start)) {
          try {
            final decoded = jsonDecode(line);
            if (decoded is! Map) continue;
            final entry = AppLogEntry.tryFromJson(
              decoded.map((key, value) => MapEntry('$key', value)),
            );
            if (entry != null) loaded.add(entry);
          } on Object {
            // A truncated/corrupt line must not discard the rest of the log.
          }
        }
      }
    } on Object {
      file = null;
    }

    final merged = <AppLogEntry>[...loaded, ..._entries]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    if (merged.length > maxEntries) {
      merged.removeRange(0, merged.length - maxEntries);
    }
    _entries
      ..clear()
      ..addAll(merged);
    _file = file;
    _initialized = true;
    notifyListeners();
    if (_file != null) await _scheduleWrite();
  }

  void info(String tag, String message, {String? details}) =>
      add(AppLogLevel.info, tag, message, details: details);

  void warn(String tag, String message, {String? details}) =>
      add(AppLogLevel.warning, tag, message, details: details);

  void error(
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
    String? details,
  }) {
    final extra = [
      if (details != null && details.trim().isNotEmpty) details.trim(),
      if (error != null) '$error',
      if (stackTrace != null && stackTrace.toString().trim().isNotEmpty)
        stackTrace.toString().trimRight(),
    ].join('\n');
    add(AppLogLevel.error, tag, message, details: extra.isEmpty ? null : extra);
  }

  void add(AppLogLevel level, String tag, String message, {String? details}) {
    final entry = AppLogEntry(
      timestamp: _now(),
      level: level,
      tag: redactSensitive(tag).trim(),
      message: _truncate(redactSensitive(message).trim(), _maxMessageLength),
      details: _prepareDetails(details),
    );
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    notifyListeners();
    if (_initialized) unawaited(_scheduleWrite());
  }

  Future<void> clear() async {
    _entries.clear();
    notifyListeners();
    await _scheduleWrite();
  }

  /// Waits until currently queued disk writes have completed.
  Future<void> flush() => _writeQueue;

  /// Human-readable export with header metadata (newest entry last).
  String exportText() {
    final buffer = StringBuffer()
      ..writeln('PullRead diagnostics')
      ..writeln('generated: ${_now().toIso8601String()}')
      ..writeln('entries: ${_entries.length}')
      ..writeln('---');
    for (final entry in _entries) {
      buffer.writeln(entry.format());
    }
    return buffer.toString();
  }

  /// Writes [exportText] to a temporary `.txt` file suitable for sharing.
  Future<File?> exportFile({Directory? directory}) async {
    try {
      final dir =
          directory ??
          Directory(
            p.join((await getTemporaryDirectory()).path, 'diagnostics'),
          );
      if (!dir.existsSync()) await dir.create(recursive: true);
      final stamp = _now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
      final file = File(p.join(dir.path, 'pullread-diagnostics-$stamp.txt'));
      await file.writeAsString(exportText(), flush: true);
      return file;
    } on Object {
      return null;
    }
  }

  String? _prepareDetails(String? details) {
    if (details == null || details.trim().isEmpty) return null;
    return _truncate(redactSensitive(details.trim()), _maxDetailsLength);
  }

  String _truncate(String value, int limit) {
    if (value.length <= limit) return value;
    return '${value.substring(0, limit)}\n…(truncated)';
  }

  Future<void> _scheduleWrite() {
    final file = _file;
    if (file == null) return _writeQueue;
    if (_writeQueued) return _writeQueue;
    _writeQueued = true;
    _writeQueue = _writeQueue.then((_) async {
      _writeQueued = false;
      final target = _file;
      if (target == null) return;
      try {
        final lines = _entries
            .map((entry) => jsonEncode(entry.toJson()))
            .join('\n');
        await target.writeAsString(
          lines.isEmpty ? '' : '$lines\n',
          flush: true,
        );
      } on Object {
        // Diagnostics must never break the app; a read-only or full disk just
        // degrades to the in-memory ring buffer.
      }
    });
    return _writeQueue;
  }
}

/// Masks URL credentials and common token/password fields before logging.
String redactSensitive(String input) {
  var text = input;
  text = text.replaceAllMapped(
    RegExp(r'([a-zA-Z][a-zA-Z0-9+.-]*://)([^/\s@]+)@'),
    (match) => '${match[1]}***@',
  );
  text = text.replaceAllMapped(
    RegExp(
      r'([?&](?:access_token|private_token|token|password|passwd|key)=)[^&\s]+',
      caseSensitive: false,
    ),
    (match) => '${match[1]}***',
  );
  text = text.replaceAllMapped(
    RegExp(r'(authorization\s*[:=]\s*)(?:bearer\s+)?\S+', caseSensitive: false),
    (match) => '${match[1]}***',
  );
  text = text.replaceAllMapped(
    RegExp(
      r'\b(token|password|passwd|secret|authorization|api[_-]?key)(\s*[:=]\s*)([^\s&]+)',
      caseSensitive: false,
    ),
    (match) => '${match[1]}${match[2]}***',
  );
  text = text.replaceAllMapped(RegExp(r'\bsk-[A-Za-z0-9_-]{8,}'), (_) => '***');
  return text;
}
