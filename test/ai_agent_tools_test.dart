import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/ai/ai_agent.dart';
import 'package:pullread/src/ai/ai_agent_tools.dart';
import 'package:pullread/src/ai/ai_permissions.dart';
import 'package:pullread/src/annotations/annotation_store.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/diagnostics/app_log.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/local/local_folder_service.dart';
import 'package:pullread/src/notes/note_index.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);
  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

const _allPermissions = AiPermissions(
  metaWrite: true,
  localWrite: true,
  diagnosticsRead: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory docs;
  late Directory repo;
  late Directory source;
  late Directory mirror;
  late AiAgentToolBox toolbox;

  Future<AiAgentToolResult> call(
    String name, [
    Map<String, Object?> args = const {},
    AiPermissions permissions = _allPermissions,
  ]) {
    return toolbox.execute(
      AiAgentToolCall(name: name, arguments: args),
      permissions: permissions,
      apiKey: 'sk-never-leak',
    );
  }

  setUp(() async {
    root = Directory.systemTemp.createTempSync('pullread-lumi-tools-');
    docs = Directory(p.join(root.path, 'docs'))..createSync(recursive: true);
    repo = Directory(p.join(docs.path, 'repos', 'math'))
      ..createSync(recursive: true);
    File(p.join(repo.path, 'note.md')).writeAsStringSync('# Note');
    source = Directory(p.join(root.path, 'source'))
      ..createSync(recursive: true);
    mirror = Directory(p.join(docs.path, 'local', 'notes'))
      ..createSync(recursive: true);
    File(p.join(mirror.path, '.pullread_local')).writeAsStringSync('1');
    File(p.join(mirror.path, 'existing.md')).writeAsStringSync('# Existing');
    File(p.join(source.path, 'existing.md')).writeAsStringSync('# Existing');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    SharedPreferences.setMockInitialValues({
      'localFolders': ['${source.path}||notes'],
    });
    await LocalFolderService.syncFolder(
      LocalFolder(uri: source.path, name: 'notes'),
    );
    await AppLog.instance.clear();
    toolbox = AiAgentToolBox();
  });

  tearDown(() async {
    await AppLog.instance.clear();
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Ignore cleanup failures on Windows.
    }
  });

  test('guide and app info work without extra permissions', () async {
    final guide = await call('read_app_guide', const {});
    expect(guide.ok, isTrue);
    expect(guide.content, contains('Lumi'));
    expect(guide.content, contains('AI permissions'));

    final section = await call('read_app_guide', {'topic': 'diagnostics'});
    expect(section.ok, isTrue);
    expect(section.content, contains('diagnostics'));
    expect(section.content, isNot(contains('# PullRead quick guide')));

    final info = await call('read_app_info', const {});
    expect(info.ok, isTrue);
    expect(info.content, contains('repositories: 1'));
    expect(info.content, contains('localFolders: 1'));
    expect(info.content, contains('metaWrite=true'));
    expect(info.content, isNot(contains('sk-never-leak')));
  });

  test('permissions gate tools even when called directly', () async {
    final deniedDiagnostics = await call(
      'read_diagnostics',
      const {},
      const AiPermissions(),
    );
    expect(deniedDiagnostics.ok, isFalse);
    expect(deniedDiagnostics.content, contains('permission_denied'));

    final deniedSources = await call(
      'list_sources',
      const {},
      const AiPermissions(),
    );
    expect(deniedSources.ok, isFalse);
    expect(deniedSources.content, contains('permission_denied'));

    final deniedMeta = await call('save_annotation', const {
      'source': 'math',
      'kind': 'repository',
      'path': 'note.md',
      'quote': 'Note',
    }, const AiPermissions());
    expect(deniedMeta.ok, isFalse);
    expect(deniedMeta.content, contains('permission_denied'));
    expect(AnnotationStore.read(repo.path), isEmpty);

    final deniedLocal = await call('write_local_note', const {
      'source': 'notes',
      'path': 'new.md',
      'content': '# New',
    }, const AiPermissions());
    expect(deniedLocal.ok, isFalse);
    expect(File(p.join(mirror.path, 'new.md')).existsSync(), isFalse);

    final allowedSources = await call('list_sources', const {});
    expect(allowedSources.ok, isTrue);
    expect(allowedSources.content, contains('- math'));
    expect(allowedSources.content, contains('- notes'));
  });

  test('reads redacted diagnostics only with permission', () async {
    AppLog.instance.warn(
      'sync',
      'needle failed Authorization: Bearer sk-secret-value',
    );
    final result = await call('read_diagnostics', {'limit': 5});
    expect(result.ok, isTrue);
    expect(result.content, contains('needle failed'));
    expect(result.content, isNot(contains('sk-secret-value')));
    expect(result.content, contains('diagnostics: 1 of 1 entries'));
  });

  test('saves annotations and bookmarks to .meta', () async {
    final annotation = await call('save_annotation', {
      'source': 'math',
      'kind': 'repository',
      'path': 'folder/note.md',
      'quote': 'A quote',
      'note': 'Lumi note',
    });
    expect(annotation.ok, isTrue);
    final stored = AnnotationStore.readForPath(repo.path, 'folder/note.md');
    expect(stored, hasLength(1));
    expect(stored.single.quote, 'A quote');
    expect(stored.single.note, 'Lumi note');
    expect(File(p.join(repo.path, 'folder', 'note.md')).existsSync(), isFalse);

    final bookmark = await call('save_bookmark', {
      'source': 'math',
      'kind': 'repository',
      'path': 'folder/note.md',
      'title': 'Section',
      'fraction': 0.42,
      'excerpt': 'A short excerpt',
    });
    expect(bookmark.ok, isTrue);
    final bookmarks = RepoMeta.readBookmarks(repo.path);
    expect(bookmarks, hasLength(1));
    expect(bookmarks.single.fraction, 0.42);
    expect(bookmarks.single.title, 'Section');

    final traversal = await call('save_annotation', {
      'source': 'math',
      'kind': 'repository',
      'path': '../escape.md',
      'quote': 'x',
    });
    expect(traversal.ok, isFalse);
    expect(traversal.content, contains('invalid_path'));

    final hidden = await call('save_bookmark', {
      'source': 'math',
      'kind': 'repository',
      'path': '.meta/annotations.json',
      'title': 'bad',
      'fraction': 0,
    });
    expect(hidden.ok, isFalse);

    final missing = await call('save_annotation', {
      'source': 'nope',
      'kind': 'repository',
      'path': 'note.md',
      'quote': 'x',
    });
    expect(missing.ok, isFalse);
    expect(missing.content, contains('source_not_found'));
  });

  test('reads, creates and updates local notes', () async {
    final read = await call('read_local_note', {
      'source': 'notes',
      'path': 'existing.md',
    });
    expect(read.ok, isTrue);
    expect(read.content, contains('# Existing'));

    final create = await call('write_local_note', {
      'source': 'notes',
      'path': 'ideas/todo.md',
      'content': '# Ideas\n\n- one\n',
    });
    expect(create.ok, isTrue, reason: create.content);
    expect(create.content, contains('Created local note'));
    expect(
      File(p.join(mirror.path, 'ideas', 'todo.md')).readAsStringSync(),
      '# Ideas\n\n- one\n',
    );
    expect(
      File(p.join(source.path, 'ideas', 'todo.md')).readAsStringSync(),
      '# Ideas\n\n- one\n',
    );

    final update = await call('write_local_note', {
      'source': 'notes',
      'path': 'existing.md',
      'content': '# Updated',
    });
    expect(update.ok, isTrue, reason: update.content);
    expect(update.content, contains('Updated local note'));
    expect(
      File(p.join(mirror.path, 'existing.md')).readAsStringSync(),
      '# Updated',
    );
    expect(
      File(p.join(source.path, 'existing.md')).readAsStringSync(),
      '# Updated',
    );

    final badExt = await call('write_local_note', {
      'source': 'notes',
      'path': 'script.sh',
      'content': 'echo hi',
    });
    expect(badExt.ok, isFalse);
    expect(badExt.content, contains('invalid_path'));

    final escape = await call('write_local_note', {
      'source': 'notes',
      'path': '../escape.md',
      'content': '# bad',
    });
    expect(escape.ok, isFalse);

    final unicode = await call('read_local_note', {
      'source': 'notes',
      'path': '../secret.md',
    });
    expect(unicode.ok, isFalse);
  });

  test('Lumi explores repo docs and saves a validated ebook index', () async {
    File(p.join(repo.path, 'README.md')).writeAsStringSync('# Math\n');
    final docsDir = Directory(p.join(repo.path, 'docs'))
      ..createSync(recursive: true);
    File(p.join(docsDir.path, 'guide.md'))
        .writeAsStringSync('# Guide\n\nDetails.');
    await NoteIndexCache.write(repo.path, NoteScanner().scan(repo.path));
    await NoteIndexCache.write(mirror.path, NoteScanner().scan(mirror.path));

    final denied = await call('list_repo_docs', {
      'source': 'math',
      'kind': 'repository',
      'path': '',
    }, const AiPermissions(localWrite: true));
    expect(denied.ok, isFalse);
    expect(denied.content, contains('permission_denied'));
    final deniedSave = await call('save_ebook_index', {
      'source': 'math',
      'title': 'Math Guide',
      'index': '- [Home](README.md)',
    }, const AiPermissions());
    expect(deniedSave.ok, isFalse);

    final rootList = await call('list_repo_docs', {
      'source': 'math',
      'kind': 'repository',
      'path': '',
    });
    expect(rootList.ok, isTrue);
    expect(rootList.content, contains('docs/ (1 documents)'));
    expect(rootList.content, contains('README.md'));
    expect(rootList.content, contains('note.md'));

    final subList = await call('list_repo_docs', {
      'source': 'math',
      'kind': 'repository',
      'path': 'docs',
    });
    expect(subList.ok, isTrue);
    expect(subList.content, contains('docs/guide.md'));

    final read = await call('read_repo_doc', {
      'source': 'math',
      'kind': 'repository',
      'path': 'docs/guide.md',
    });
    expect(read.ok, isTrue);
    expect(read.content, contains('# Guide'));
    final escaped = await call('read_repo_doc', {
      'source': 'math',
      'kind': 'repository',
      'path': '../outside.md',
    });
    expect(escaped.ok, isFalse);

    final localList = await call('list_repo_docs', {
      'source': 'notes',
      'kind': 'local',
      'path': '',
    });
    expect(localList.ok, isTrue);
    expect(localList.content, contains('existing.md'));

    final save = await call('save_ebook_index', {
      'source': 'math',
      'kind': 'repository',
      'title': 'Math Guide',
      'description': 'Generated from Lumi.',
      'index':
          '- [Home](README.md)\n'
          '- [Guide](docs/guide.md)\n'
          '- [Missing](docs/missing.md)\n'
          '- [Sidebar](_sidebar.md)\n',
    });
    expect(save.ok, isTrue, reason: save.content);
    expect(save.content, contains('with 2 chapters'));
    expect(save.content, contains('.meta/user_books'));
    final stored = UserBookStore.read(repo.path);
    expect(stored, hasLength(1));
    expect(stored.single.title, 'Math Guide');
    expect(stored.single.rootPath, '');
    expect(stored.single.description, 'Generated from Lumi.');
    expect(stored.single.isAiIndex, isTrue);
    expect(stored.single.chapters.map((c) => c.path).toList(), [
      'README.md',
      'docs/guide.md',
    ]);
    expect(
      UserBookStore.sidebarFileFor(
        repo.path,
        stored.single.id,
      ).readAsStringSync(),
      '- [Home](README.md)\n- [Guide](docs/guide.md)\n',
    );
    expect(
      File(p.join(repo.path, 'docs', 'guide.md')).readAsStringSync(),
      '# Guide\n\nDetails.',
    );

    // Repeated saves replace the AI index instead of duplicating it.
    final updated = await call('save_ebook_index', {
      'source': 'math',
      'title': 'Math Guide 2',
      'index': '- [Guide](docs/guide.md)\n',
    });
    expect(updated.ok, isTrue);
    final afterUpdate = UserBookStore.read(repo.path);
    expect(afterUpdate, hasLength(1));
    expect(afterUpdate.single.id, stored.single.id);
    expect(afterUpdate.single.title, 'Math Guide 2');
    expect(afterUpdate.single.chapters.single.path, 'docs/guide.md');

    final invalid = await call('save_ebook_index', {
      'source': 'math',
      'title': 'Bad',
      'index': '- [Missing](docs/missing.md)\n',
    });
    expect(invalid.ok, isFalse);
    expect(invalid.content, contains('invalid_index'));
    expect(UserBookStore.read(repo.path), hasLength(1));
  });

  test('normalizes safe paths and rejects reserved segments', () {
    expect(normalizeAiRelativePath('notes/a.md'), 'notes/a.md');
    expect(
      normalizeAiRelativePath(
        'notes'
        r'\'
        'a.md',
      ),
      'notes/a.md',
    );
    expect(normalizeAiRelativePath('/abs.md'), isNull);
    expect(normalizeAiRelativePath('../x.md'), isNull);
    expect(normalizeAiRelativePath('a/./b.md'), isNull);
    expect(normalizeAiRelativePath('.hidden/a.md'), isNull);
    expect(normalizeAiRelativePath('.git/config'), isNull);
    expect(normalizeAiRelativePath('.meta/x.json'), isNull);
  });

  test('tool results keep diagnostics json-free and bounded', () async {
    for (var i = 0; i < 8; i++) {
      AppLog.instance.info('tag', 'message $i');
    }
    final result = await call('read_diagnostics', {'limit': 3});
    expect(result.ok, isTrue);
    expect(result.content, contains('message 7'));
    expect(result.content, contains('message 5'));
    expect(result.content, isNot(contains('message 4')));
    final json = jsonDecode(
      jsonEncode({'ok': result.ok, 'content': result.content}),
    );
    expect((json as Map)['ok'], isTrue);
  });
}
