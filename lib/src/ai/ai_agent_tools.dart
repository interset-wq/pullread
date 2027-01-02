import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../annotations/annotation.dart';
import '../annotations/annotation_store.dart';
import '../books/book_outline.dart';
import '../books/user_books.dart';
import '../diagnostics/app_log.dart';
import '../git/repo_meta.dart';
import '../local/local_folder_service.dart';
import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import '../update/app_version.dart';
import 'ai_agent.dart';
import 'ai_ebook.dart';
import 'ai_guide.dart';
import 'ai_permissions.dart';

/// Executes Lumi's local tools against PullRead data.
///
/// Every tool checks the relevant [AiPermission] again at execution time, so
/// the model cannot unlock a capability merely by mentioning it in a reply.
/// File writes are restricted to `.meta` metadata, or Markdown notes inside
/// authorized local folders; repository content and `.git` are never touched.
class AiAgentToolBox implements AiAgentToolExecutor {
  AiAgentToolBox({
    this.documentsDirectory,
    this.localFolders,
    this.repositories,
  });

  final Future<Directory> Function()? documentsDirectory;
  final Future<List<LocalFolder>> Function()? localFolders;
  final Future<List<Directory>> Function()? repositories;

  @override
  Future<AiAgentToolResult> execute(
    AiAgentToolCall call, {
    required AiPermissions permissions,
    required String apiKey,
  }) async {
    try {
      return switch (call.name) {
        'read_app_guide' => _readGuide(call.arguments),
        'read_app_info' => await _readAppInfo(permissions),
        'read_diagnostics' => _readDiagnostics(call.arguments, permissions),
        'list_sources' => await _listSources(permissions),
        'save_annotation' => await _saveAnnotation(call.arguments, permissions),
        'save_bookmark' => await _saveBookmark(call.arguments, permissions),
        'read_local_note' => await _readLocalNote(call.arguments, permissions),
        'write_local_note' => await _writeLocalNote(
          call.arguments,
          permissions,
        ),
        'list_repo_docs' => await _listRepoDocs(call.arguments, permissions),
        'read_repo_doc' => await _readRepoDoc(call.arguments, permissions),
        'save_ebook_index' => await _saveEbookIndex(
          call.arguments,
          permissions,
        ),
        _ => AiAgentToolResult.error('Unknown tool: ${call.name}'),
      };
    } on Object catch (error) {
      return AiAgentToolResult.error('Tool failed: ${error.runtimeType}');
    }
  }

  AiAgentToolResult _readGuide(Map<String, Object?> args) {
    final topic = _stringArg(args, 'topic').toLowerCase().trim();
    if (topic.isEmpty) return AiAgentToolResult.ok(kAiAppGuide);
    final sections = kAiAppGuide.split(RegExp(r'^## ', multiLine: true));
    final matches = <String>[];
    for (final section in sections.skip(1)) {
      if (section.toLowerCase().contains(topic)) {
        matches.add('## ${section.trim()}');
      }
    }
    if (matches.isEmpty) return AiAgentToolResult.ok(kAiAppGuide);
    return AiAgentToolResult.ok(matches.join('\n\n'));
  }

  Future<AiAgentToolResult> _readAppInfo(AiPermissions permissions) async {
    final version = await readAppVersionInfo();
    final repos = await _repos();
    final locals = await _localFolders();
    final buffer = StringBuffer()
      ..writeln('app: PullRead')
      ..writeln('version: ${version?.displayVersion ?? 'unknown'}')
      ..writeln('platform: ${Platform.operatingSystem}')
      ..writeln('repositories: ${repos.length}')
      ..writeln('localFolders: ${locals.length}')
      ..writeln('diagnosticsEntries: ${AppLog.instance.count}')
      ..writeln(
        'permissions: metaWrite=${permissions.metaWrite}, '
        'localWrite=${permissions.localWrite}, '
        'diagnosticsRead=${permissions.diagnosticsRead}',
      );
    return AiAgentToolResult.ok(buffer.toString().trim());
  }

  AiAgentToolResult _readDiagnostics(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) {
    if (!permissions.diagnosticsRead) {
      return AiAgentToolResult.error(
        'permission_denied: diagnostics reading is disabled. The user can '
        'enable it in Settings -> AI Assistant -> Permissions.',
      );
    }
    final rawLimit = args['limit'];
    final parsed = rawLimit is num
        ? rawLimit.toInt()
        : int.tryParse('${rawLimit ?? ''}') ?? 100;
    final limit = parsed.clamp(1, AppLog.maxEntries);
    final entries = AppLog.instance.entries;
    final start = entries.length > limit ? entries.length - limit : 0;
    final selected = entries.sublist(start);
    if (selected.isEmpty) {
      return AiAgentToolResult.ok(
        'No diagnostics entries are recorded (total ${AppLog.instance.count}, '
        'requested $limit).',
      );
    }
    final buffer = StringBuffer()
      ..writeln('diagnostics: ${selected.length} of ${entries.length} entries')
      ..writeln('---');
    for (final entry in selected) {
      buffer.writeln(entry.format());
    }
    return AiAgentToolResult.ok(buffer.toString().trimRight());
  }

  Future<AiAgentToolResult> _listSources(AiPermissions permissions) async {
    if (!permissions.anyLibraryAccess) {
      return AiAgentToolResult.error(
        'permission_denied: listing repositories and local folders is '
        'disabled.',
      );
    }
    final repos = await _repos();
    final locals = await _localFolders();
    final buffer = StringBuffer()
      ..writeln('repositories:')
      ..writeln(
        repos.isEmpty
            ? '  (none)'
            : repos.map((d) => '  - ${p.basename(d.path)}').join('\n'),
      )
      ..writeln('localFolders:')
      ..writeln(
        locals.isEmpty
            ? '  (none)'
            : locals.map((f) => '  - ${f.name}').join('\n'),
      );
    return AiAgentToolResult.ok(buffer.toString().trimRight());
  }

  Future<AiAgentToolResult> _saveAnnotation(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) async {
    if (!permissions.metaWrite) {
      return AiAgentToolResult.error(
        'permission_denied: metadata writes are disabled. The user can enable '
        'them in Settings -> AI Assistant -> Permissions.',
      );
    }
    final resolved = await _resolveSource(args);
    if (resolved.error != null) return AiAgentToolResult.error(resolved.error!);
    final rawPath = _stringArg(args, 'path');
    final path = normalizeAiRelativePath(rawPath);
    if (path == null) {
      return AiAgentToolResult.error(
        'invalid_path: provide a safe relative path like "notes/todo.md".',
      );
    }
    final quote = _stringArg(args, 'quote').trim();
    if (quote.isEmpty) {
      return AiAgentToolResult.error('missing_argument: quote');
    }
    final note = _stringArg(args, 'note').trim();
    final now = DateTime.now();
    final annotation = Annotation(
      id: Annotation.newId(now),
      relativePath: path,
      quote: quote.length > 2000 ? quote.substring(0, 2000) : quote,
      note: note.length > 4000 ? note.substring(0, 4000) : note,
      createdAt: now,
      updatedAt: now,
    );
    AnnotationStore.add(resolved.root!.path, annotation);
    return AiAgentToolResult.ok(
      'Saved annotation ${annotation.id} for "$path" in '
      '${resolved.kind} "${resolved.name}" (.meta/annotations.json).',
    );
  }

  Future<AiAgentToolResult> _saveBookmark(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) async {
    if (!permissions.metaWrite) {
      return AiAgentToolResult.error(
        'permission_denied: metadata writes are disabled. The user can enable '
        'them in Settings -> AI Assistant -> Permissions.',
      );
    }
    final resolved = await _resolveSource(args);
    if (resolved.error != null) return AiAgentToolResult.error(resolved.error!);
    final path = normalizeAiRelativePath(_stringArg(args, 'path'));
    if (path == null) {
      return AiAgentToolResult.error(
        'invalid_path: provide a safe relative path like "notes/todo.md".',
      );
    }
    final rawFraction = args['fraction'];
    final fraction =
        (rawFraction is num
                ? rawFraction.toDouble()
                : double.tryParse('${rawFraction ?? ''}') ?? 0)
            .clamp(0.0, 1.0);
    final title = _stringArg(args, 'title').trim();
    final excerpt = _stringArg(args, 'excerpt').trim();
    RepoMeta.addBookmark(
      resolved.root!.path,
      Bookmark(
        relativePath: path,
        fraction: fraction,
        title: title.isEmpty ? p.basename(path) : title,
        createdAt: DateTime.now(),
        excerpt: excerpt.isEmpty ? null : excerpt,
      ),
    );
    return AiAgentToolResult.ok(
      'Saved bookmark for "$path" at ${(fraction * 100).round()}% in '
      '${resolved.kind} "${resolved.name}" (.meta metadata).',
    );
  }

  Future<AiAgentToolResult> _readLocalNote(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) async {
    if (!permissions.localWrite) {
      return AiAgentToolResult.error(
        'permission_denied: local folder access is disabled. The user can '
        'enable it in Settings -> AI Assistant -> Permissions.',
      );
    }
    final local = await _resolveLocal(args);
    if (local.error != null) return AiAgentToolResult.error(local.error!);
    final path = normalizeAiRelativePath(_stringArg(args, 'path'));
    if (path == null) {
      return AiAgentToolResult.error(
        'invalid_path: provide a safe relative path like "notes/todo.md".',
      );
    }
    final file = File(p.join(local.mirrorRoot!, path));
    if (!await file.exists()) {
      return AiAgentToolResult.error(
        'not_found: "$path" does not exist in local folder "${local.name}".',
      );
    }
    final text = await file.readAsString();
    const maxChars = 40000;
    final truncated = text.length > maxChars;
    return AiAgentToolResult.ok(
      'local="${local.name}" path="$path"${truncated ? ' truncated="true"' : ''}\n'
      '${truncated ? text.substring(0, maxChars) : text}',
    );
  }

  Future<AiAgentToolResult> _writeLocalNote(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) async {
    if (!permissions.localWrite) {
      return AiAgentToolResult.error(
        'permission_denied: local folder writes are disabled. The user can '
        'enable them in Settings -> AI Assistant -> Permissions.',
      );
    }
    final local = await _resolveLocal(args);
    if (local.error != null) return AiAgentToolResult.error(local.error!);
    final path = normalizeAiRelativePath(_stringArg(args, 'path'));
    if (path == null) {
      return AiAgentToolResult.error(
        'invalid_path: provide a Markdown path like "notes/todo.md".',
      );
    }
    final lower = path.toLowerCase();
    if (!lower.endsWith('.md') &&
        !lower.endsWith('.markdown') &&
        !lower.endsWith('.mdx')) {
      return AiAgentToolResult.error(
        'invalid_path: only Markdown notes (.md/.markdown/.mdx) can be '
        'written.',
      );
    }
    final content = _stringArg(args, 'content');
    if (content.length > 200000) {
      return AiAgentToolResult.error(
        'content_too_large: keep the note under 200000 characters.',
      );
    }
    final bytes = utf8.encode(content);
    final mirrorRoot = local.mirrorRoot!;
    final target = File(p.join(mirrorRoot, path));
    final exists = await target.exists();
    if (exists) {
      final result = await LocalFolderService.saveEditInMirror(
        mirrorRoot: mirrorRoot,
        relativePath: path,
        bytes: bytes,
      );
      if (!result.mirrorOk) {
        return AiAgentToolResult.error(
          'write_failed: ${result.error ?? 'mirror write failed'}',
        );
      }
      return AiAgentToolResult.ok(
        'Updated local note "$path" in "${local.name}". '
        'mirror=${result.mirrorOk} source=${result.sourceOk}.',
      );
    }
    final folder = await _findLocalFolder(local.name);
    final result = await LocalFolderService.createNote(
      folder: folder,
      mirrorRoot: mirrorRoot,
      relativePath: path,
      bytes: bytes,
    );
    if (!result.mirrorOk) {
      return AiAgentToolResult.error(
        'write_failed: ${result.error ?? 'note creation failed'}',
      );
    }
    return AiAgentToolResult.ok(
      'Created local note "$path" in "${local.name}". '
      'mirror=${result.mirrorOk} source=${result.sourceOk} '
      'pending=${result.pending}.',
    );
  }

  static AiAgentToolResult _metaPermissionDenied() => AiAgentToolResult.error(
    'permission_denied: reading repository documents and writing metadata are '
    'disabled. The user can enable Write metadata (.meta) in Settings -> AI '
    'Assistant -> Permissions.',
  );

  Future<AiEbookSource> _ebookSourceFor(Directory root) async {
    List<NoteFile>? files = NoteIndexCache.read(root.path);
    if (files == null) {
      try {
        files = await scanNotesInBackground(root.path);
        await NoteIndexCache.write(root.path, files);
      } on Object {
        files = const <NoteFile>[];
      }
    }
    return AiEbookSource.fromPaths(root.path, [
      for (final file in files) file.relativePath,
    ]);
  }

  Future<AiAgentToolResult> _listRepoDocs(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) async {
    if (!permissions.metaWrite) return _metaPermissionDenied();
    final resolved = await _resolveSource(args);
    if (resolved.error != null) return AiAgentToolResult.error(resolved.error!);
    final source = await _ebookSourceFor(resolved.root!);
    final listing = source.listDirectory(_stringArg(args, 'path'));
    return listing.ok
        ? AiAgentToolResult.ok(listing.content)
        : AiAgentToolResult.error(listing.content);
  }

  Future<AiAgentToolResult> _readRepoDoc(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) async {
    if (!permissions.metaWrite) return _metaPermissionDenied();
    final resolved = await _resolveSource(args);
    if (resolved.error != null) return AiAgentToolResult.error(resolved.error!);
    final source = await _ebookSourceFor(resolved.root!);
    final excerpt = source.readDocument(_stringArg(args, 'path'));
    return excerpt.ok
        ? AiAgentToolResult.ok(excerpt.content)
        : AiAgentToolResult.error(excerpt.content);
  }

  Future<AiAgentToolResult> _saveEbookIndex(
    Map<String, Object?> args,
    AiPermissions permissions,
  ) async {
    if (!permissions.metaWrite) return _metaPermissionDenied();
    final resolved = await _resolveSource(args);
    if (resolved.error != null) return AiAgentToolResult.error(resolved.error!);
    final root = resolved.root!;
    final source = await _ebookSourceFor(root);
    final rawTitle = _stringArg(args, 'title').trim();
    final title = rawTitle.isEmpty
        ? resolved.name
        : rawTitle.length > 200
        ? rawTitle.substring(0, 200).trim()
        : rawTitle;
    final rawIndexArgument = _stringArg(args, 'index').trim().isNotEmpty
        ? _stringArg(args, 'index')
        : _stringArg(args, 'markdown');
    final rawIndex = rawIndexArgument.trim();
    if (rawIndex.isEmpty) {
      return AiAgentToolResult.error('missing_argument: index');
    }
    if (rawIndex.length > 120000) {
      return AiAgentToolResult.error(
        'content_too_large: keep the ebook index under 120000 characters.',
      );
    }
    final chapters = parseAiEbookIndex(
      rawIndex,
      existingPaths: source.documentPaths,
    );
    if (chapters.isEmpty) {
      return AiAgentToolResult.error(
        'invalid_index: no links matched existing documents. Call '
        'list_repo_docs for exact repository-relative paths and use docsify '
        'list syntax such as "- [Title](docs/guide.md)".',
      );
    }
    final rawDescription = _stringArg(args, 'description').trim();
    final description = rawDescription.length > 600
        ? rawDescription.substring(0, 600).trim()
        : rawDescription;
    final books = [...UserBookStore.read(root.path)];
    final existingIndex = books.indexWhere(
      (book) =>
          book.isAiIndex &&
          BookOutlineReader.normalizeRoot(book.rootPath) == '',
    );
    final String id;
    if (existingIndex >= 0) {
      id = books[existingIndex].id;
      books[existingIndex] = UserBook(
        id: id,
        title: title,
        rootPath: '',
        description: description,
        origin: 'ai-index',
        chapters: chapters,
      );
    } else {
      id = _newEbookBookId(books);
      books.add(
        UserBook(
          id: id,
          title: title,
          rootPath: '',
          description: description,
          origin: 'ai-index',
          chapters: chapters,
        ),
      );
    }
    if (!UserBookStore.save(root.path, books)) {
      return AiAgentToolResult.error(
        'write_failed: could not save the ebook index in .meta/user_books.',
      );
    }
    return AiAgentToolResult.ok(
      'Saved ebook "$title" with ${chapters.length} chapters as a user book '
      'in ${resolved.kind} "${resolved.name}" (.meta/user_books). Sidebar '
      'index: .meta/user_books/$id.sidebar.md. Repository files were not '
      'modified.',
    );
  }

  static String _newEbookBookId(List<UserBook> books) {
    final ids = {for (final book in books) book.id};
    var stamp = DateTime.now().microsecondsSinceEpoch;
    var id = stamp.toString();
    var suffix = 1;
    while (!ids.add(id)) {
      id = '$stamp-${suffix++}';
    }
    return id;
  }

  Future<List<Directory>> _repos() async {
    final injected = repositories;
    if (injected != null) return injected();
    try {
      final docs = await _docs();
      final root = Directory(p.join(docs.path, 'repos'));
      if (!await root.exists()) return const [];
      final out = <Directory>[];
      await for (final entity in root.list(followLinks: false)) {
        if (entity is Directory && !p.basename(entity.path).startsWith('.')) {
          out.add(entity);
        }
      }
      out.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
      return out;
    } on Object {
      return const [];
    }
  }

  Future<List<LocalFolder>> _localFolders() async {
    final injected = localFolders;
    if (injected != null) return injected();
    try {
      return await LocalFolderService.listFolders();
    } on Object {
      return const [];
    }
  }

  Future<Directory> _docs() async {
    final injected = documentsDirectory;
    if (injected != null) return injected();
    return getApplicationDocumentsDirectory();
  }

  Future<LocalFolder?> _findLocalFolder(String name) async {
    for (final folder in await _localFolders()) {
      if (folder.name == name) return folder;
    }
    return null;
  }

  Future<_ResolvedSource> _resolveSource(Map<String, Object?> args) async {
    final name = _stringArg(args, 'source').trim();
    if (name.isEmpty) {
      return const _ResolvedSource(error: 'missing_argument: source');
    }
    final kindRaw = _stringArg(args, 'kind').trim().toLowerCase();
    final kind = kindRaw.isEmpty ? 'repository' : kindRaw;
    if (kind != 'repository' && kind != 'local') {
      return const _ResolvedSource(
        error: 'invalid_argument: kind must be "repository" or "local".',
      );
    }
    if (kind == 'local') {
      final local = await _resolveLocal({'source': name});
      if (local.error != null) return _ResolvedSource(error: local.error);
      return _ResolvedSource(
        kind: 'local',
        name: local.name,
        root: Directory(local.mirrorRoot!),
      );
    }
    for (final repo in await _repos()) {
      if (p.basename(repo.path) == name) {
        return _ResolvedSource(kind: 'repository', name: name, root: repo);
      }
    }
    return _ResolvedSource(
      error:
          'source_not_found: no repository named "$name". '
          'Call list_sources to see available names.',
    );
  }

  Future<_ResolvedLocal> _resolveLocal(Map<String, Object?> args) async {
    final name = _stringArg(args, 'source').trim();
    if (name.isEmpty) {
      return const _ResolvedLocal(error: 'missing_argument: source');
    }
    LocalFolder? folder;
    for (final item in await _localFolders()) {
      if (item.name == name) {
        folder = item;
        break;
      }
    }
    if (folder == null) {
      return _ResolvedLocal(
        error:
            'source_not_found: no local folder named "$name". '
            'Call list_sources to see available names.',
      );
    }
    try {
      final mirror = await LocalFolderService.mirrorDir(folder.name);
      return _ResolvedLocal(name: folder.name, mirrorRoot: mirror.path);
    } on Object {
      return _ResolvedLocal(
        error: 'local_folder_unavailable: cannot open mirror for "$name".',
      );
    }
  }

  static String _stringArg(Map<String, Object?> args, String key) {
    final value = args[key];
    return value is String ? value : (value == null ? '' : '$value');
  }
}

class _ResolvedSource {
  const _ResolvedSource({
    this.kind = '',
    this.name = '',
    this.root,
    this.error,
  });

  final String kind;
  final String name;
  final Directory? root;
  final String? error;
}

class _ResolvedLocal {
  const _ResolvedLocal({this.name = '', this.mirrorRoot, this.error});

  final String name;
  final String? mirrorRoot;
  final String? error;
}

/// Normalizes a repository/local relative path, rejecting traversal, hidden
/// segments, absolute paths and `.git`/`.meta` content.
String? normalizeAiRelativePath(String input) {
  final raw = input.trim().replaceAll('\\', '/');
  if (raw.isEmpty || raw.startsWith('/')) return null;
  final parts = raw.split('/');
  for (final part in parts) {
    if (part.isEmpty || part == '.' || part == '..') return null;
    if (part.startsWith('.') || part.endsWith('.')) return null;
    if (RegExp(r'[\x00-\x1F:*?"<>|]').hasMatch(part)) return null;
  }
  final path = parts.join('/');
  final lower = path.toLowerCase();
  if (lower == '.git' ||
      lower.startsWith('.git/') ||
      lower.contains('/.git/') ||
      lower == '.meta' ||
      lower.startsWith('.meta/')) {
    return null;
  }
  return path;
}
