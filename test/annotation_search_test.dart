import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/annotations/annotation.dart';
import 'package:pullread/src/annotations/annotation_store.dart';
import 'package:pullread/src/search/repo_search.dart';

void main() {
  late Directory root;
  late Directory repo;

  setUp(() {
    root = Directory.systemTemp.createTempSync('annotation-search-');
    repo = Directory(p.join(root.path, 'notes'))..createSync(recursive: true);
    File(p.join(repo.path, 'note.md')).writeAsStringSync('正文没有那个词');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  void addAnnotation({String quote = '正文没有那个词', String note = ''}) {
    AnnotationStore.add(
      repo.path,
      Annotation(
        id: Annotation.newId(),
        relativePath: 'note.md',
        quote: quote,
        note: note,
        heading: '第一章',
        createdAt: DateTime(2026, 12, 19),
        updatedAt: DateTime(2026, 12, 19),
      ),
    );
  }

  test('正文没命中但批注引用/笔记命中时仍返回该文件', () {
    addAnnotation(quote: '离线批注关键词', note: '写下的想法');
    final results = RepoSearchService.searchSync(
      repoRoot: repo.path,
      query: '批注关键词',
    );
    expect(results, hasLength(1));
    expect(results.single.relativePath, 'note.md');
    expect(results.single.snippets.any((s) => s.fromAnnotation), isTrue);
  });

  test('正文与批注都命中时合并摘要与命中数', () {
    File(p.join(repo.path, 'note.md')).writeAsStringSync('正文也有关键词');
    addAnnotation(quote: '批注关键词');
    final results = RepoSearchService.searchSync(
      repoRoot: repo.path,
      query: '关键词',
    );
    expect(results, hasLength(1));
    expect(results.single.matches, 2);
    expect(results.single.snippets.any((s) => !s.fromAnnotation), isTrue);
    expect(results.single.snippets.any((s) => s.fromAnnotation), isTrue);
  });

  test('仅标题模式不混入批注命中', () {
    addAnnotation(quote: '仅笔记里的关键词');
    final results = RepoSearchService.searchSync(
      repoRoot: repo.path,
      query: '关键词',
      titleOnly: true,
    );
    expect(results, isEmpty);
  });
}
