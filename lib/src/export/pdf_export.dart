import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Thrown when a PDF export cannot produce a usable file.
class PdfExportException implements Exception {
  const PdfExportException(this.message, {this.cancelled = false});

  final String message;

  /// True when the user cancelled the export from the notification or banner.
  final bool cancelled;

  @override
  String toString() => message;
}

/// Progress reported by the native print pipeline while rendering the page.
class PdfExportProgress {
  const PdfExportProgress({required this.stage, this.done = 0, this.total = 0});

  /// One of `prepare`, `note`, `book` or `print`.
  final String stage;
  final int done;
  final int total;

  double? get fraction {
    if (total <= 0) return null;
    return (done / total).clamp(0.0, 1.0);
  }
}

/// Generates fixed-layout PDFs by asking the native platform to print the
/// tokenised loopback print page through the bundled WebView engine.
///
/// The native side waits for the page to finish markdown, KaTeX and Mermaid
/// rendering before printing A4 pages, so the PDF does not depend on the
/// device screen size or the live reader viewport. Export runs without a
/// wall-clock timeout; long books report per-chapter progress and can be
/// cancelled through [cancelActive].
class PdfExporter {
  PdfExporter._();

  static const MethodChannel channel = MethodChannel('pullread/pdf');
  static void Function(PdfExportProgress progress)? _progressListener;
  static bool _progressHandlerInstalled = false;

  static void _ensureProgressHandler() {
    if (_progressHandlerInstalled) return;
    _progressHandlerInstalled = true;
    channel.setMethodCallHandler((call) async {
      if (call.method != 'onProgress') return null;
      final args = call.arguments;
      if (args is Map) {
        final stage = args['stage'];
        final done = args['done'];
        final total = args['total'];
        _progressListener?.call(
          PdfExportProgress(
            stage: stage is String ? stage : '',
            done: done is num ? done.toInt() : 0,
            total: total is num ? total.toInt() : 0,
          ),
        );
      }
      return true;
    });
  }

  /// Exports [url] to a temporary `.pdf` file and returns it.
  static Future<File> exportUrl({
    required String url,
    required String title,
    void Function(PdfExportProgress progress)? onProgress,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'http' ||
        (uri.host != '127.0.0.1' && uri.host != 'localhost')) {
      throw const PdfExportException('Unsupported PDF export URL');
    }
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, fileNameFor(title)));
    if (await file.exists()) {
      try {
        await file.delete();
      } on Object {
        // Overwrite below may still succeed; the native error is reported.
      }
    }
    _ensureProgressHandler();
    _progressListener = onProgress;
    Map<String, dynamic>? result;
    try {
      result = await channel.invokeMapMethod<String, dynamic>('exportPdf', {
        'url': url,
        'outputPath': file.path,
        'title': title,
      });
    } on MissingPluginException {
      throw const PdfExportException(
        'PDF export is unavailable on this platform',
      );
    } on PlatformException catch (error) {
      throw PdfExportException(
        error.message ?? error.code,
        cancelled: error.code == 'cancelled',
      );
    } finally {
      if (identical(_progressListener, onProgress)) {
        _progressListener = null;
      }
    }
    if (result == null || result['ok'] != true) {
      final message = result?['error'];
      throw PdfExportException(
        message is String && message.trim().isNotEmpty
            ? message.trim()
            : 'PDF export failed',
      );
    }
    if (!await file.exists() || await file.length() == 0) {
      throw const PdfExportException('PDF export produced no file');
    }
    return file;
  }

  /// Cancels the active export, if any. The pending [exportUrl] future then
  /// completes with a cancelled [PdfExportException].
  static Future<void> cancelActive() async {
    try {
      await channel.invokeMethod<bool>('cancel');
    } on MissingPluginException {
      // Platform does not support cancellation (or has no active export).
    } on PlatformException {
      // Best-effort cancellation; the export still finishes normally if not.
    }
  }

  /// User-facing safe file name for the exported document.
  static String fileNameFor(String title) {
    var cleaned = title
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    cleaned = cleaned.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    cleaned = cleaned.trim();
    while (cleaned.startsWith('.')) {
      cleaned = cleaned.substring(1).trim();
    }
    if (cleaned.isEmpty) cleaned = 'document';
    final runes = cleaned.runes.toList();
    if (runes.length > 80) {
      cleaned = String.fromCharCodes(runes.take(80)).trim();
    }
    if (cleaned.isEmpty) cleaned = 'document';
    return '$cleaned.pdf';
  }
}
