import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/repo_meta.dart';

/// `.meta` files can be hand-edited, partially written or restored from an old
/// backup. Malformed field types must never crash reading or saving state.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  late Directory reposRoot;
  late Directory repo;
  late File metaFile;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('repo-meta-corrupt-');
    reposRoot = Directory('${docs.path}${Platform.pathSeparator}repos')
      ..createSync();
    repo = Directory('${reposRoot.path}${Platform.pathSeparator}note-book')
      ..createSync();
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    metaFile = File(
      '${reposRoot.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}note-book.json',
    )..parent.createSync(recursive: true);
  });

  tearDown(() {
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略清理失败
    }
  });

  void writeMeta(Object value) => metaFile.writeAsStringSync(jsonEncode(value));

  test('RepoMeta.read and readSyncIssue ignore wrong field types', () {
    writeMeta({
      'url': 123,
      'branch': ['main'],
      'lastOpened': {'path': 'a.md'},
      'syncedAt': 42,
      'credentialId': false,
      'syncError': 7,
      'syncErrorAt': [],
      'syncDiverged': 'yes',
    });

    final meta = RepoMeta.read(repo.path)!;
    expect(meta.url, isNull);
    expect(meta.branch, isNull);
    expect(meta.lastOpened, isNull);
    expect(meta.syncedAt, isNull);
    expect(meta.credentialId, isNull);
    expect(meta.syncIssue, isNull);
    expect(RepoMeta.readSyncIssue(repo.path), isNull);

    writeMeta({
      'syncError': 'network failed',
      'syncErrorAt': 99,
      'syncDiverged': false,
    });
    final issue = RepoMeta.readSyncIssue(repo.path)!;
    expect(issue.message, 'network failed');
    expect(issue.at.millisecondsSinceEpoch, 0);
  });

  test('saving state recovers when container fields are malformed', () {
    writeMeta({
      'progress': 'broken',
      'readAloud': [],
      'bookProgress': 7,
      'bookShelf': 'nope',
      'bookmarks': 'not-a-list',
    });

    expect(RepoMeta.readProgressInfo(repo.path, 'a.md'), (0.0, null));
    RepoMeta.saveProgressInfo(repo.path, 'a.md', 0.25, 2);
    expect(RepoMeta.readProgressInfo(repo.path, 'a.md'), (0.25, 2));

    RepoMeta.saveReadAloudPosition(repo.path, 'a.md', 3);
    expect(RepoMeta.readReadAloudPosition(repo.path, 'a.md'), 3);

    RepoMeta.saveBookProgress(repo.path, 'book', 'ch1.md', fraction: 0.5);
    expect(RepoMeta.readBookProgress(repo.path, 'book'), 'ch1.md');

    RepoMeta.addBookmark(
      repo.path,
      Bookmark(
        relativePath: 'a.md',
        fraction: 0.25,
        title: 'A',
        createdAt: DateTime(2026, 1, 1),
      ),
    );
    expect(RepoMeta.readBookmarks(repo.path), hasLength(1));
  });

  test(
    'starred helpers filter malformed entries and recover from bad types',
    () {
      writeMeta({
        'starred': ['ok.md', 42, null],
      });
      expect(RepoMeta.starredFiles(repo.path), ['ok.md']);
      expect(RepoMeta.toggleStar(repo.path, 'new.md'), isTrue);
      expect(RepoMeta.starredFiles(repo.path), ['new.md', 'ok.md']);

      writeMeta({'starred': 'not-a-list'});
      expect(RepoMeta.starredFiles(repo.path), isEmpty);
      expect(RepoMeta.toggleStar(repo.path, 'a.md'), isTrue);
      expect(RepoMeta.starredFiles(repo.path), ['a.md']);
    },
  );

  test('recents helpers skip malformed entries and recover from bad types', () {
    final recentsFile = File(
      '${reposRoot.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}recents.json',
    )..parent.createSync(recursive: true);
    recentsFile.writeAsStringSync(
      jsonEncode({
        'recents': [
          123,
          'source\tnote.md\t2026-01-01T00:00:00.000',
          {'bad': true},
        ],
      }),
    );

    final entries = RepoMeta.readRecentEntries(reposRoot.path);
    expect(entries, hasLength(1));
    expect(entries.single.repoName, 'source');
    expect(entries.single.relativePath, 'note.md');

    RepoMeta.pushRecent(repo.path, 'fresh.md');
    final updated = RepoMeta.readRecentEntries(reposRoot.path);
    expect(updated, hasLength(2));
    expect(updated.first.relativePath, 'fresh.md');

    recentsFile.writeAsStringSync(jsonEncode({'recents': 'not-a-list'}));
    expect(RepoMeta.readRecentEntries(reposRoot.path), isEmpty);
    RepoMeta.pushRecent(repo.path, 'fresh.md');
    expect(RepoMeta.readRecentEntries(reposRoot.path), hasLength(1));
  });
}
