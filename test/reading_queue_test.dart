import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/git/repo_meta.dart';

void main() {
  late Directory root;
  late Directory repo;

  setUp(() {
    root = Directory.systemTemp.createTempSync('reading-queue-');
    repo = Directory(p.join(root.path, 'notes'))..createSync(recursive: true);
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('toggles entries, keeps other meta fields and removes them', () {
    expect(RepoMeta.isInReadingQueue(repo.path, 'a.md'), isFalse);
    RepoMeta.toggleStar(repo.path, 'star.md');

    expect(
      RepoMeta.toggleReadingQueue(repo.path, 'docs\\a.md', title: ' 第一篇 '),
      isTrue,
    );
    expect(RepoMeta.toggleReadingQueue(repo.path, 'b.md'), isTrue);
    expect(RepoMeta.isInReadingQueue(repo.path, 'docs/a.md'), isTrue);
    expect(RepoMeta.isStarred(repo.path, 'star.md'), isTrue);

    final items = RepoMeta.readReadingQueue(repo.path);
    expect(items, hasLength(2));
    expect(
      items.firstWhere((item) => item.relativePath == 'docs/a.md').title,
      '第一篇',
    );
    expect(
      items.firstWhere((item) => item.relativePath == 'b.md').title,
      'b.md',
    );

    expect(RepoMeta.toggleReadingQueue(repo.path, 'b.md'), isFalse);
    expect(
      RepoMeta.readReadingQueue(repo.path).single.relativePath,
      'docs/a.md',
    );

    expect(RepoMeta.removeReadingQueue(repo.path, 'docs/a.md'), isTrue);
    expect(RepoMeta.removeReadingQueue(repo.path, 'docs/a.md'), isFalse);
    expect(RepoMeta.readReadingQueue(repo.path), isEmpty);
    expect(RepoMeta.isStarred(repo.path, 'star.md'), isTrue);
  });

  test('caps queue at 100 newest entries', () {
    for (var i = 0; i < 104; i++) {
      RepoMeta.toggleReadingQueue(repo.path, 'note-$i.md');
    }
    final items = RepoMeta.readReadingQueue(repo.path);
    expect(items, hasLength(100));
    expect(items.any((item) => item.relativePath == 'note-0.md'), isFalse);
    expect(items.any((item) => item.relativePath == 'note-103.md'), isTrue);
  });

  test('reads corrupt, duplicate and unsorted entries defensively', () {
    final metaDir = Directory(p.join(root.path, '.meta'))..createSync();
    final meta = File(p.join(metaDir.path, 'notes.json'));
    meta.writeAsStringSync(
      jsonEncode({
        'readingQueue': [
          {'p': 'old.md', 't': 'Old', 'ts': '2026-12-20T10:00:00Z'},
          'broken',
          {'p': '', 't': 'No path'},
          {'p': 'dup.md', 't': 'First', 'ts': '2026-12-21T10:00:00Z'},
          {'p': 'dup.md', 't': 'Dup', 'ts': '2026-12-22T10:00:00Z'},
          {'p': 'nested/new.md', 'ts': '2026-12-22T11:00:00Z'},
        ],
      }),
    );

    final items = RepoMeta.readReadingQueue(repo.path);
    expect(items.map((item) => item.relativePath), [
      'nested/new.md',
      'dup.md',
      'old.md',
    ]);
    expect(items.first.title, 'new.md', reason: '缺少标题时回退文件名');
    expect(items[1].title, 'First');
  });
}
