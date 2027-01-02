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

/// Maximum incoming copy accepted from the system share sheet / Files app.
const int kLooseFileMaxBytes = 20 * 1024 * 1024;

/// Retention limits for the persistent Opened files folder so repeated
/// shares cannot grow storage without bound.
const int kLooseFileMaxStoredCount = 50;
const int kLooseFileMaxStoredBytes = 100 * 1024 * 1024;

/// Extensions accepted for repository-free reading.
const Set<String> kLooseFileExtensions = {
  '.md',
  '.markdown',
  '.mdx',
  '.ipynb',
  '.html',
  '.htm',
  '.txt',
};

/// Dedicated folder under `<docs>/local` that keeps files opened from other
/// apps so they can be read again later.
const String openedFilesFolderName = 'opened';

/// Marker distinguishing the opened-files folder from user-authorized mirrors.
const String openedFilesMarkerName = '.pullread_opened';

/// Display name of the opened-files source in lists and recents.
String openedFilesDisplayName(String name, AppStrings strings) =>
    name == openedFilesFolderName ? strings('loose.folderTitle') : name;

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

enum LooseFileProblemKind {
  unsupported,
  tooLarge,
  multiple,
  missing,
  readFailed,
}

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
      case LooseFileProblemKind.missing:
        return strings('loose.missing');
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

/// A file stored in the persistent opened-files folder.
class StoredLooseFile {
  const StoredLooseFile({required this.repoRoot, required this.note});

  /// Root of the opened-files folder; used as the reading source root.
  final String repoRoot;
  final NoteFile note;
}

/// Resolves the dedicated `<docs>/local/opened` folder and ensures its markers.
Future<Directory> openedFilesDir({
  Directory? docsBase,
  bool create = true,
}) async {
  final docs = docsBase ?? await getApplicationDocumentsDirectory();
  final dir = Directory(p.joinAll([docs.path, 'local', openedFilesFolderName]));
  if (create) ensureOpenedFilesDir(docs);
  return dir;
}

/// Synchronous form used by tests and callers that already know `docsRoot`.
Directory ensureOpenedFilesDir(Directory docsRoot) {
  final dir = Directory(
    p.joinAll([docsRoot.path, 'local', openedFilesFolderName]),
  );
  dir.createSync(recursive: true);
  _writeMarker(dir, '.pullread_local', '1');
  final openedMarker = File(p.join(dir.path, openedFilesMarkerName));
  if (!openedMarker.existsSync()) openedMarker.writeAsStringSync('1');
  return dir;
}

/// Whether [path] is the dedicated opened-files folder.
bool isOpenedFilesFolder(String path) =>
    File(p.join(path, openedFilesMarkerName)).existsSync();

List<File> _openedLooseFiles(Directory dir) {
  final files = <File>[];
  if (!dir.existsSync()) return files;
  try {
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      if (kLooseFileExtensions.contains(p.extension(name).toLowerCase())) {
        files.add(entity);
      }
    }
  } on Object {
    // Keep whatever was readable; cleanup is best-effort.
  }
  return files;
}

/// Counts readable files currently stored in the opened-files folder.
int countOpenedFiles(Directory dir) => _openedLooseFiles(dir).length;

/// Removes oldest opened files beyond [maxCount] or [maxTotalBytes].
///
/// [keepFileName] is protected even if it is older than the other retained
/// files, so a freshly stored incoming file is never pruned immediately.
int pruneOpenedFiles(
  Directory dir, {
  int maxCount = kLooseFileMaxStoredCount,
  int maxTotalBytes = kLooseFileMaxStoredBytes,
  String? keepFileName,
}) {
  final entries = <({File file, String name, DateTime modified, int size})>[];
  for (final file in _openedLooseFiles(dir)) {
    try {
      final stat = file.statSync();
      entries.add((
        file: file,
        name: p.basename(file.path),
        modified: stat.modified,
        size: stat.size,
      ));
    } on Object {
      // Skip files that disappeared or cannot be stat'ed.
    }
  }
  if (entries.isEmpty) return 0;
  entries.sort((a, b) {
    final byTime = b.modified.compareTo(a.modified);
    return byTime != 0 ? byTime : a.name.compareTo(b.name);
  });
  final protectedName = keepFileName;
  ({File file, String name, DateTime modified, int size})? protected;
  if (protectedName != null) {
    for (final entry in entries) {
      if (entry.name == protectedName) {
        protected = entry;
        break;
      }
    }
  }
  var keptCount = 0;
  var keptBytes = 0;
  if (protected != null) {
    keptCount = 1;
    keptBytes = protected.size;
  }
  var removed = 0;
  for (final entry in entries) {
    if (entry.name == protectedName) continue;
    final fits =
        keptCount < maxCount && keptBytes + entry.size <= maxTotalBytes;
    if (fits) {
      keptCount++;
      keptBytes += entry.size;
      continue;
    }
    try {
      if (entry.file.existsSync()) entry.file.deleteSync();
      removed++;
    } on Object {
      // Leave undeletable files; the next cleanup pass will retry.
    }
  }
  return removed;
}

/// Deletes every saved opened file but keeps folder markers and metadata.
int clearOpenedFiles(Directory dir) {
  var removed = 0;
  for (final file in _openedLooseFiles(dir)) {
    try {
      file.deleteSync();
      removed++;
    } on Object {
      // Best-effort cleanup; report only files actually removed.
    }
  }
  return removed;
}

void _writeMarker(Directory dir, String name, String content) {
  try {
    final marker = File(p.join(dir.path, name));
    if (!marker.existsSync()) marker.writeAsStringSync(content);
  } on Object {
    // Marker write failure only affects source classification.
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

String _uniqueOpenedName(Directory dir, String name) {
  if (!File(p.join(dir.path, name)).existsSync()) return name;
  final ext = p.extension(name);
  final stem = name.substring(0, name.length - ext.length);
  for (var index = 2; ; index++) {
    final suffix = '-$index';
    final keep = math.max(1, 120 - ext.length - suffix.length);
    final trimmedStem = stem.length > keep ? stem.substring(0, keep) : stem;
    final candidate = '$trimmedStem$suffix$ext';
    if (!File(p.join(dir.path, candidate)).existsSync()) return candidate;
  }
}

/// Copies a native incoming file into the persistent opened-files folder and
/// cleans up the native cache copy.
Future<StoredLooseFile> storeIncomingLooseFile(
  IncomingLooseFile incoming, {
  Directory? docsBase,
}) async {
  final source = File(incoming.path);
  File? partial;
  try {
    final name = resolveLooseFileName(incoming.name, incoming.mimeType);
    if (name == null) {
      throw const LooseFileProblem(LooseFileProblemKind.unsupported);
    }
    if (!source.existsSync() ||
        source.statSync().type != FileSystemEntityType.file) {
      throw const LooseFileProblem(LooseFileProblemKind.missing);
    }
    if (source.lengthSync() > kLooseFileMaxBytes) {
      throw const LooseFileProblem(LooseFileProblemKind.tooLarge);
    }
    final docs = docsBase ?? await getApplicationDocumentsDirectory();
    final folder = ensureOpenedFilesDir(docs);
    final targetName = _uniqueOpenedName(folder, name);
    final target = File(p.join(folder.path, targetName));
    final temp = File(
      p.join(folder.path, '.incoming-${DateTime.now().microsecondsSinceEpoch}'),
    );
    partial = temp;
    source.copySync(temp.path);
    temp.renameSync(target.path);
    partial = null;
    try {
      pruneOpenedFiles(folder, keepFileName: targetName);
    } on Object {
      // Pruning must never discard the incoming file or fail the open.
    }
    final stat = target.statSync();
    return StoredLooseFile(
      repoRoot: folder.path,
      note: NoteFile(
        relativePath: targetName,
        absolutePath: target.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
  } on LooseFileProblem {
    _deleteQuietly(partial);
    rethrow;
  } on Object catch (e) {
    _deleteQuietly(partial);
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

void _deleteQuietly(File? file) {
  try {
    if (file != null && file.existsSync()) file.deleteSync();
  } on Object {
    // Best-effort cleanup.
  }
}

/// Removes temporary loose-file workspaces left by versions that deleted
/// shared files after closing. The persistent opened-files folder is untouched.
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
