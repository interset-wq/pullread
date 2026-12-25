import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/git/repo_meta.dart';

void main() {
  late Directory root;
  late Directory repo;

  setUp(() {
    root = Directory.systemTemp.createTempSync('collections-');
    repo = Directory(p.join(root.path, 'notes'))..createSync(recursive: true);
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('adds, toggles and removes collections while keeping other meta', () {
    RepoMeta.toggleStar(repo.path, 'star.md');

    expect(
      RepoMeta.addToCollection(
        repo.path,
        '  Reading   list ',
        r'docs\a.md',
        title: ' 第一篇 ',
      ),
      isTrue,
    );
    expect(RepoMeta.addToCollection(repo.path, 'reading list', 'b.md'), isTrue);
    expect(
      RepoMeta.addToCollection(repo.path, 'Reading list', 'b.md'),
      isFalse,
    );
    expect(RepoMeta.isStarred(repo.path, 'star.md'), isTrue);

    final collections = RepoMeta.readCollections(repo.path);
    expect(collections.keys, ['Reading list']);
    final items = collections['Reading list']!;
    expect(items, hasLength(2));
    expect(
      items.firstWhere((item) => item.relativePath == 'docs/a.md').title,
      '第一篇',
    );
    expect(
      items.firstWhere((item) => item.relativePath == 'b.md').title,
      'b.md',
    );
    expect(
      RepoMeta.isInCollection(repo.path, 'READING LIST', 'docs/a.md'),
      isTrue,
    );

    expect(
      RepoMeta.toggleInCollection(repo.path, 'reading list', 'b.md'),
      isFalse,
    );
    expect(RepoMeta.isInCollection(repo.path, 'reading list', 'b.md'), isFalse);
    expect(
      RepoMeta.readCollections(repo.path)['Reading list']!.single.relativePath,
      'docs/a.md',
    );

    expect(
      RepoMeta.removeFromCollection(repo.path, 'Reading list', 'docs/a.md'),
      isTrue,
    );
    expect(
      RepoMeta.removeFromCollection(repo.path, 'Reading list', 'docs/a.md'),
      isFalse,
    );
    expect(RepoMeta.readCollections(repo.path), isEmpty);
    expect(RepoMeta.isStarred(repo.path, 'star.md'), isTrue);
  });

  test('removes a whole collection and caps collection count', () {
    expect(RepoMeta.addToCollection(repo.path, 'one', 'a.md'), isTrue);
    expect(RepoMeta.addToCollection(repo.path, 'two', 'b.md'), isTrue);
    expect(RepoMeta.removeCollection(repo.path, 'ONE'), isTrue);
    expect(RepoMeta.collectionNames(repo.path), ['two']);

    for (var i = 0; i < 55; i++) {
      RepoMeta.addToCollection(repo.path, 'c$i', 'note-$i.md');
    }
    expect(RepoMeta.collectionNames(repo.path), hasLength(50));
    expect(RepoMeta.collectionNames(repo.path), contains('two'));
  });

  test('reads corrupt, duplicate and unsorted entries defensively', () {
    final metaDir = Directory(p.join(root.path, '.meta'))..createSync();
    final meta = File(p.join(metaDir.path, 'notes.json'));
    meta.writeAsStringSync(
      jsonEncode({
        'collections': {
          '  ': [
            {'p': 'ignored.md'},
          ],
          ' Reading ': [
            'broken',
            {'p': ''},
            {'p': 'old.md', 't': 'Old', 'ts': '2026-12-20T10:00:00Z'},
            {'p': 'dup.md', 't': 'First', 'ts': '2026-12-21T10:00:00Z'},
            {'p': 'dup.md', 't': 'Dup', 'ts': '2026-12-22T10:00:00Z'},
            {'p': 'nested/new.md', 'ts': '2026-12-22T11:00:00Z'},
          ],
          'empty': [],
        },
      }),
    );

    final collections = RepoMeta.readCollections(repo.path);
    expect(collections.keys, ['Reading']);
    final items = collections['Reading']!;
    expect(items.map((item) => item.relativePath), [
      'nested/new.md',
      'dup.md',
      'old.md',
    ]);
    expect(items.first.title, 'new.md');
    expect(items[1].title, 'First');
  });
}
