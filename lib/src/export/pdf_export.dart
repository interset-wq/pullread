import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Thrown when a PDF export cannot produce a usable file.
class PdfExportException implements Exception {
  const PdfExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Generates fixed-layout PDFs by asking the native platform to print the
/// tokenised loopback print page through the bundled WebView engine.
///
/// The native side waits for the page to finish markdown, KaTeX and Mermaid
/// rendering before printing A4 pages, so the PDF does not depend on the
/// device screen size or the live reader viewport.
class PdfExporter {
  PdfExporter._();

  static const MethodChannel channel = MethodChannel('pullread/pdf');
  static const defaultTimeout = Duration(seconds: 60);

  /// Exports [url] to a temporary `.pdf` file and returns it.
  static Future<File> exportUrl({
    required String url,
    required String title,
    Duration timeout = defaultTimeout,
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
    Map<String, dynamic>? result;
    try {
      result = await channel
          .invokeMapMethod<String, dynamic>('exportPdf', {
            'url': url,
            'outputPath': file.path,
            'title': title,
            'timeoutMs': timeout.inMilliseconds,
          })
          .timeout(timeout + const Duration(seconds: 15));
    } on MissingPluginException {
      throw const PdfExportException(
        'PDF export is unavailable on this platform',
      );
    } on PlatformException catch (error) {
      throw PdfExportException(error.message ?? error.code);
    } on TimeoutException {
      throw const PdfExportException('PDF export timed out');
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
