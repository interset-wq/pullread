import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/annotations/annotation.dart';
import 'package:pullread/src/annotations/annotation_export.dart';
import 'package:pullread/src/annotations/annotation_store.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';

void main() {
  late Directory root;
  late Directory repoA;
  late Directory repoB;

  setUp(() {
    root = Directory.systemTemp.createTempSync('annotations-store-');
    repoA = Directory(p.join(root.path, 'repo-a'))..createSync();
    repoB = Directory(p.join(root.path, 'repo-b'))..createSync();
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  Annotation sample({
    String id = 'a1',
    String path = 'notes/readme.md',
    String quote = '离线阅读',
    String note = '',
    AnnotationColor color = AnnotationColor.yellow,
  }) {
    return Annotation(
      id: id,
      relativePath: path,
      quote: quote,
      prefix: '这里是',
      suffix: '的开端',
      blockPath: const [2, 0],
      startOffset: 3,
      endOffset: 7,
      endBlockPath: const [2, 0],
      endBlockOffset: 7,
      heading: '第一章',
      headingIndex: 1,
      fraction: 0.25,
      note: note,
      color: color,
      createdAt: DateTime(2026, 12, 19, 10),
      updatedAt: DateTime(2026, 12, 19, 10, 5),
    );
  }

  test('persists annotations in shared .meta/annotations.json with schema', () {
    final annotation = sample(note: '要记住');
    AnnotationStore.add(repoA.path, annotation);
    AnnotationStore.add(repoB.path, sample(id: 'b1', quote: '另一仓库'));

    final file = AnnotationStore.fileFor(repoA.path);
    expect(file.path, p.join(root.path, '.meta', 'annotations.json'));
    final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(decoded['version'], AnnotationStore.schemaVersion);
    expect((decoded['repos'] as Map).keys, containsAll(['repo-a', 'repo-b']));

    final loaded = AnnotationStore.read(repoA.path).single;
    expect(loaded.id, annotation.id);
    expect(loaded.relativePath, annotation.relativePath);
    expect(loaded.quote, annotation.quote);
    expect(loaded.prefix, '这里是');
    expect(loaded.suffix, '的开端');
    expect(loaded.blockPath, [2, 0]);
    expect(loaded.startOffset, 3);
    expect(loaded.endOffset, 7);
    expect(loaded.endBlockPath, [2, 0]);
    expect(loaded.endBlockOffset, 7);
    expect(loaded.heading, '第一章');
    expect(loaded.headingIndex, 1);
    expect(loaded.fraction, 0.25);
    expect(loaded.note, '要记住');
    expect(loaded.color, AnnotationColor.yellow);
    expect(loaded.createdAt, annotation.createdAt);
    expect(loaded.updatedAt, annotation.updatedAt);

    expect(AnnotationStore.read(repoB.path).single.quote, '另一仓库');
  });

  test('filters by path and supports update/remove/clear', () {
    AnnotationStore.add(repoA.path, sample(id: 'a1'));
    AnnotationStore.add(
      repoA.path,
      sample(id: 'a2', path: 'other.md', quote: '第二篇'),
    );

    expect(AnnotationStore.readForPath(repoA.path, 'notes/readme.md'), [
      isA<Annotation>().having((a) => a.id, 'id', 'a1'),
    ]);

    final updated = sample(
      id: 'a2',
      path: 'other.md',
      quote: '第二篇',
      note: '改过',
      color: AnnotationColor.green,
    ).copyWith(updatedAt: DateTime(2026, 12, 20));
    expect(AnnotationStore.update(repoA.path, updated), isTrue);
    final loaded = AnnotationStore.findById(repoA.path, 'a2')!;
    expect(loaded.note, '改过');
    expect(loaded.color, AnnotationColor.green);

    expect(AnnotationStore.remove(repoA.path, 'a1'), isTrue);
    expect(AnnotationStore.remove(repoA.path, 'missing'), isFalse);
    expect(AnnotationStore.read(repoA.path).map((a) => a.id), ['a2']);

    AnnotationStore.clear(repoA.path);
    expect(AnnotationStore.read(repoA.path), isEmpty);
  });

  test('skips corrupt entries and recovers from corrupt files', () {
    final file = AnnotationStore.fileFor(repoA.path);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      jsonEncode({
        'version': 1,
        'repos': {
          'repo-a': {
            'annotations': [
              {'id': 'bad', 'path': '', 'quote': 'x'},
              {'id': 'ok', 'path': 'a.md', 'quote': '保留'},
            ],
          },
        },
      }),
    );
    expect(AnnotationStore.read(repoA.path).map((a) => a.id), ['ok']);

    file.writeAsStringSync('{not json');
    expect(AnnotationStore.read(repoA.path), isEmpty);
    AnnotationStore.add(repoA.path, sample(id: 'a9'));
    expect(AnnotationStore.read(repoA.path).single.id, 'a9');
  });

  test('exports Markdown and versioned JSON', () {
    final annotations = [
      sample(note: '我的想法', color: AnnotationColor.blue),
      sample(id: 'a2', path: 'other.md', quote: '第二段\n跨行引文'),
    ];
    final markdown = annotationExportMarkdown(
      annotations,
      title: '读书笔记',
      exportedAt: DateTime(2026, 12, 20, 8, 30),
      strings: AppStrings.zh,
    );
    expect(markdown, contains('# PullRead 批注 · 读书笔记'));
    expect(markdown, contains('2 条批注'));
    expect(markdown, contains('## `notes/readme.md`'));
    expect(markdown, contains('### 第一章'));
    expect(markdown, contains('> 离线阅读'));
    expect(markdown, contains('**批注：** 我的想法'));
    expect(markdown, contains('蓝色高亮'));
    expect(markdown, contains('> 第二段\n> 跨行引文'));

    final json = annotationExportJson(
      annotations,
      source: 'repo-a',
      exportedAt: DateTime(2026, 12, 20, 8, 30),
    );
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(decoded['version'], 1);
    expect(decoded['source'], 'repo-a');
    expect(decoded['exportedAt'], '2026-12-20T08:30:00.000');
    final list = decoded['annotations'] as List;
    expect(list, hasLength(2));
    expect((list.first as Map)['color'], 'blue');
    expect((list.first as Map)['quote'], '离线阅读');
  });

  test('bookmark excerpt is optional, persisted and updatable', () {
    final created = DateTime(2026, 12, 19, 12, 30, 15, 123, 456);
    RepoMeta.addBookmark(
      repoA.path,
      Bookmark(
        relativePath: 'notes/readme.md',
        fraction: 0.4,
        title: '第一章',
        createdAt: created,
      ),
    );
    expect(RepoMeta.readBookmarks(repoA.path).single.excerpt, isNull);

    expect(
      RepoMeta.updateBookmarkExcerpt(
        repoA.path,
        'notes/readme.md',
        created,
        '视口附近的一段正文',
      ),
      isTrue,
    );
    expect(RepoMeta.readBookmarks(repoA.path).single.excerpt, '视口附近的一段正文');
    expect(
      RepoMeta.updateBookmarkExcerpt(
        repoA.path,
        'notes/readme.md',
        created.add(const Duration(seconds: 1)),
        '不匹配',
      ),
      isFalse,
    );
  });
}
