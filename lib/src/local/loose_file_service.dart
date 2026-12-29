import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';
import '../utils/dir_size.dart';

/// Native loose-file bridge channel (`pullread/loose_file`).
const MethodChannel looseFileChannel = MethodChannel('pullread/loose_file');

/// Maximum temporary copy accepted from the system share sheet / Files app.
const int kLooseFileMaxBytes = 20 * 1024 * 1024;

/// Extensions accepted for temporary, repository-free reading.
const Set<String> kLooseFileExtensions = {
  '.md',
  '.markdown',
  '.mdx',
  '.ipynb',
  '.html',
  '.htm',
  '.txt',
};

/// File copied by native code from a share/download/content URI.
class IncomingLooseFile {
  const IncomingLooseFile({
    required this.path,
    required this.name,
    this.mimeType,
  });

  final String path;
  final String name;
  final String? mimeType;
}

enum LooseFileProblemKind { unsupported, tooLarge, multiple, readFailed }

/// Localized open failure from validation or the native bridge.
class LooseFileProblem implements Exception {
  const LooseFileProblem(this.kind, {this.message});

  final LooseFileProblemKind kind;
  final String? message;

  String localized(AppStrings strings) {
    switch (kind) {
      case LooseFileProblemKind.unsupported:
        return strings('loose.unsupported');
      case LooseFileProblemKind.tooLarge:
        return strings(
          'loose.tooLarge',
          args: {'size': formatBytes(kLooseFileMaxBytes)},
        );
      case LooseFileProblemKind.multiple:
        return strings('loose.multipleFiles');
      case LooseFileProblemKind.readFailed:
        final detail = message?.trim() ?? '';
        return strings(
          'loose.readFailed',
          args: {
            'message': detail.isEmpty
                ? strings('artifact.unknownError')
                : detail,
          },
        );
    }
  }

  @override
  String toString() => 'LooseFileProblem(${kind.name}, $message)';
}

/// One item drained from the native incoming-file queue.
class LooseFilePending {
  const LooseFilePending.file(IncomingLooseFile value)
    : file = value,
      problem = null;

  const LooseFilePending.error(LooseFileProblem value)
    : file = null,
      problem = value;

  final IncomingLooseFile? file;
  final LooseFileProblem? problem;
}

/// Channel wrapper used by the app shell to listen for and drain loose files.
class LooseFileInbox {
  const LooseFileInbox({this.channel = looseFileChannel});

  final MethodChannel channel;

  /// Registers for `fileAvailable` callbacks from native code.
  void listen(void Function() onFileAvailable) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'fileAvailable') {
        onFileAvailable();
      }
      return null;
    });
  }

  void cancel() {
    channel.setMethodCallHandler(null);
  }

  Future<LooseFilePending?> takePending() async {
    Object? raw;
    try {
      raw = await channel.invokeMethod<Object?>('getPendingFile');
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      return LooseFilePending.error(
        LooseFileProblem(
          LooseFileProblemKind.readFailed,
          message: e.message ?? e.code,
        ),
      );
    }
    if (raw == null) return null;
    if (raw is! Map) {
      return const LooseFilePending.error(
        LooseFileProblem(
          LooseFileProblemKind.readFailed,
          message: 'Invalid native file payload',
        ),
      );
    }
    final error = raw['error'];
    if (error is String && error.isNotEmpty) {
      final message = raw['message'];
      final detail = message is String && message.isNotEmpty ? message : null;
      final kind = switch (error) {
        'too_large' => LooseFileProblemKind.tooLarge,
        'multiple' => LooseFileProblemKind.multiple,
        _ => LooseFileProblemKind.readFailed,
      };
      return LooseFilePending.error(
        LooseFileProblem(
          kind,
          message:
              detail ??
              (kind == LooseFileProblemKind.readFailed ? error : null),
        ),
      );
    }
    final path = raw['path'];
    if (path is! String || path.isEmpty) {
      return const LooseFilePending.error(
        LooseFileProblem(
          LooseFileProblemKind.readFailed,
          message: 'Missing shared file path',
        ),
      );
    }
    final name = raw['name'];
    final mime = raw['mimeType'];
    return LooseFilePending.file(
      IncomingLooseFile(
        path: path,
        name: name is String && name.isNotEmpty
            ? name
            : path.split(Platform.pathSeparator).last,
        mimeType: mime is String && mime.isNotEmpty ? mime : null,
      ),
    );
  }
}

/// Temporary workspace for one loose file; deleting [sessionRoot] removes the
/// copy and any `.meta` progress/bookmarks stored beside it.
class LooseFileSession {
  LooseFileSession._({
    required this.sessionRoot,
    required this.repoRoot,
    required this.note,
  });

  final Directory sessionRoot;
  final String repoRoot;
  final NoteFile note;

  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    try {
      if (sessionRoot.existsSync()) sessionRoot.deleteSync(recursive: true);
    } on Object {
      // Best-effort cleanup on platforms that briefly retain open handles.
    }
  }
}

/// Resolves a safe filename and verifies the extension is readable as a loose
/// file. Returns `null` when unsupported.
String? resolveLooseFileName(String rawName, String? mimeType) {
  var name = rawName
      .split(RegExp(r'[\\/]'))
      .last
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '')
      .trim();
  if (name.isEmpty || name == '.' || name == '..') name = 'shared';
  if (!name.contains('.')) {
    final inferred = _extensionForMime(mimeType);
    if (inferred != null) name = '$name$inferred';
  }
  if (name.length > 120) {
    final ext = p.extension(name);
    if (ext.isNotEmpty && ext.length < 40) {
      final stem = name.substring(0, name.length - ext.length);
      final keep = math.max(1, 120 - ext.length);
      name = '${stem.substring(0, math.min(stem.length, keep))}$ext';
    } else {
      name = name.substring(0, 120);
    }
  }
  final extension = p.extension(name).toLowerCase();
  if (!kLooseFileExtensions.contains(extension)) return null;
  return name;
}

String? _extensionForMime(String? rawMime) {
  final mime = (rawMime ?? '').split(';').first.trim().toLowerCase();
  switch (mime) {
    case 'text/markdown':
    case 'text/x-markdown':
      return '.md';
    case 'text/html':
    case 'application/xhtml+xml':
      return '.html';
    case 'application/json':
    case 'application/x-ipynb+json':
      return '.ipynb';
    case 'text/plain':
      return '.txt';
    default:
      return null;
  }
}

String _newSessionId() {
  final now = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final salt = math.Random().nextInt(1 << 32).toRadixString(36);
  return '$now-$salt';
}

/// Copies/converts a native incoming file into a temporary session workspace.
Future<LooseFileSession> prepareLooseFileSession(
  IncomingLooseFile incoming, {
  Directory? tempBase,
}) async {
  final source = File(incoming.path);
  Directory? sessionRoot;
  try {
    final name = resolveLooseFileName(incoming.name, incoming.mimeType);
    if (name == null) {
      throw const LooseFileProblem(LooseFileProblemKind.unsupported);
    }
    if (!source.existsSync() ||
        source.statSync().type != FileSystemEntityType.file) {
      throw const LooseFileProblem(
        LooseFileProblemKind.readFailed,
        message: 'Shared file is missing',
      );
    }
    if (source.lengthSync() > kLooseFileMaxBytes) {
      throw const LooseFileProblem(LooseFileProblemKind.tooLarge);
    }
    final base = tempBase ?? await getTemporaryDirectory();
    sessionRoot = Directory(p.join(base.path, 'loose_files', _newSessionId()));
    final docRoot = Directory(p.join(sessionRoot.path, 'doc'));
    docRoot.createSync(recursive: true);
    final target = File(p.join(docRoot.path, name));
    try {
      source.renameSync(target.path);
    } on FileSystemException {
      source.copySync(target.path);
      source.deleteSync();
    }
    final stat = target.statSync();
    return LooseFileSession._(
      sessionRoot: sessionRoot,
      repoRoot: docRoot.path,
      note: NoteFile(
        relativePath: name,
        absolutePath: target.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
  } on LooseFileProblem {
    if (sessionRoot != null) _deleteQuietly(sessionRoot);
    rethrow;
  } on Object catch (e) {
    if (sessionRoot != null) _deleteQuietly(sessionRoot);
    throw LooseFileProblem(
      LooseFileProblemKind.readFailed,
      message: e.toString(),
    );
  } finally {
    try {
      if (source.existsSync()) source.deleteSync();
    } on Object {
      // Best-effort cleanup of the native incoming cache file.
    }
  }
}

void _deleteQuietly(Directory dir) {
  try {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  } on Object {
    // Best-effort cleanup.
  }
}

/// Removes temporary loose-file workspaces left by a previous process.
Future<void> cleanupStaleLooseFileSessions({Directory? tempBase}) async {
  try {
    final base = tempBase ?? await getTemporaryDirectory();
    final root = Directory(p.join(base.path, 'loose_files'));
    if (!root.existsSync()) return;
    for (final entry in root.listSync(followLinks: false)) {
      try {
        entry.deleteSync(recursive: true);
      } on Object {
        // Keep going; one locked leftover must not block startup.
      }
    }
  } on Object {
    // Cleanup is best-effort and must never delay the home page.
  }
}
