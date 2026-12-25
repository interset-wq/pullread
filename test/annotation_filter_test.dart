import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/annotations/annotation.dart';
import 'package:pullread/src/annotations/annotation_search.dart';

void main() {
  Annotation annotation({
    String quote = 'Quote text',
    String note = '',
    String path = 'docs/note.md',
    String? heading,
  }) {
    final stamp = DateTime(2026, 12, 25);
    return Annotation(
      id: 'a1',
      relativePath: path,
      quote: quote,
      note: note,
      heading: heading,
      createdAt: stamp,
      updatedAt: stamp,
    );
  }

  test('empty query matches everything', () {
    final item = annotation();
    expect(annotationMatchesQuery(item, ''), isTrue);
    expect(annotationMatchesQuery(item, '   '), isTrue);
    expect(filterAnnotations([item], '  '), [item]);
  });

  test('matches quote, note, heading, path and source case-insensitively', () {
    final item = annotation(
      quote: 'Flutter Riverpod',
      note: '离线笔记',
      heading: '移动开发',
      path: 'docs/guides/state.md',
    );
    expect(annotationMatchesQuery(item, 'flutter'), isTrue);
    expect(annotationMatchesQuery(item, 'RIVERPOD'), isTrue);
    expect(annotationMatchesQuery(item, '离线笔记'), isTrue);
    expect(annotationMatchesQuery(item, '移动开发'), isTrue);
    expect(annotationMatchesQuery(item, 'guides/state'), isTrue);
    expect(
      annotationMatchesQuery(item, 'Notes-Repo', sourceName: 'notes-repo'),
      isTrue,
    );
    expect(annotationMatchesQuery(item, 'missing'), isFalse);
  });

  test('whitespace-separated terms use AND semantics across fields', () {
    final a = annotation(quote: 'Flutter state', note: '团队约定');
    final b = annotation(quote: 'Flutter widgets', note: '布局');
    final out = filterAnnotations([a, b], 'flutter 团队');
    expect(out, [a]);
  });

  test('filter preserves order and can use source name callback', () {
    final a = annotation(path: 'a.md');
    final b = annotation(path: 'b.md');
    expect(filterAnnotations([a, b], 'md'), [a, b]);
    expect(
      filterAnnotations(
        [a, b],
        'second',
        sourceNameOf: (item) =>
            item.relativePath == 'b.md' ? 'second' : 'first',
      ),
      [b],
    );
  });
}
