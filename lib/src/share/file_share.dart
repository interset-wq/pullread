import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';

typedef FileShareInvoker = Future<ShareResult> Function(ShareParams params);

enum FileShareError { missing }

/// Failure raised before invoking the system share sheet.
class FileShareException implements Exception {
  const FileShareException(this.error, [this.detail]);

  final FileShareError error;
  final Object? detail;

  @override
  String toString() => detail == null
      ? 'FileShareException(${error.name})'
      : 'FileShareException(${error.name}, $detail)';
}

/// Shares real repository/local-mirror files through the platform share sheet.
///
/// Files are passed by their original path; share_plus copies them into the
/// receiving app's accessible share cache without modifying the repository.
class FileShare {
  FileShare._();

  static FileShareInvoker? _invokerForTest;

  @visibleForTesting
  static void setInvokerForTest(FileShareInvoker? invoker) {
    _invokerForTest = invoker;
  }

  static Future<void> shareFile({
    required String path,
    String? fileName,
    String? subject,
    String? text,
  }) async {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FileShareException(FileShareError.missing);
    }
    final rawName = fileName?.trim() ?? '';
    final name = rawName.isEmpty ? p.basename(path) : rawName;
    final params = ShareParams(
      files: [XFile(file.path, mimeType: mimeTypeForName(name))],
      fileNameOverrides: [name],
      subject: subject ?? name,
      text: text,
    );
    final invoker = _invokerForTest ?? SharePlus.instance.share;
    await invoker(params);
  }
}

String fileShareErrorMessage(Object error, AppStrings strings) {
  if (error is FileShareException && error.error == FileShareError.missing) {
    return strings('share.missing');
  }
  final detail = error is FileShareException
      ? error.detail ?? error.error
      : error;
  return strings('share.failed', args: {'error': detail});
}

String mimeTypeForName(String fileName) {
  final ext = p.extension(fileName).toLowerCase();
  switch (ext) {
    case '.md':
    case '.markdown':
    case '.mdx':
      return 'text/markdown';
    case '.html':
    case '.htm':
      return 'text/html';
    case '.json':
      return 'application/json';
    case '.ipynb':
      return 'application/x-ipynb+json';
    case '.pdf':
      return 'application/pdf';
    case '.zip':
      return 'application/zip';
    case '.epub':
      return 'application/epub+zip';
    case '.png':
      return 'image/png';
    case '.jpg':
    case '.jpeg':
      return 'image/jpeg';
    case '.gif':
      return 'image/gif';
    case '.webp':
      return 'image/webp';
    case '.svg':
      return 'image/svg+xml';
    case '.mp3':
      return 'audio/mpeg';
    case '.m4a':
      return 'audio/mp4';
    case '.wav':
      return 'audio/wav';
    case '.mp4':
      return 'video/mp4';
    case '.mov':
      return 'video/quicktime';
  }
  if (NoteScanner.mdExtensions.contains(ext) ||
      NoteScanner.codeExtensions.contains(ext)) {
    return 'text/plain';
  }
  if (NoteScanner.imageExtensions.contains(ext)) {
    return 'image/*';
  }
  return 'application/octet-stream';
}
