import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/notes/front_matter_edit.dart';
import 'package:pullread/src/notes/note_scanner.dart';

void main() {
  test('adds front matter when the note has none', () {
    expect(
      setFrontMatterTags('# Title\n\nBody', ['flutter', '笔记']),
      '---\ntags: [flutter, 笔记]\n---\n# Title\n\nBody',
    );
    expect(setFrontMatterTags('# Title', const []), '# Title');
  });

  test('replaces inline tag field and preserves other fields', () {
    const source =
        '---\ntitle: Guide\ntags: [old, more]\ndate: 2026-12-25\n---\nBody\n';
    expect(
      setFrontMatterTags(source, ['new', 'x']),
      '---\ntitle: Guide\ntags: [new, x]\ndate: 2026-12-25\n---\nBody\n',
    );
  });

  test('replaces block tag lists and preserves order of other fields', () {
    const source =
        '---\ntitle: Guide\ntags:\n  - old\n  - second\ndraft: true\n---\nBody';
    expect(
      setFrontMatterTags(source, ['flutter']),
      '---\ntitle: Guide\ntags: [flutter]\ndraft: true\n---\nBody',
    );
  });

  test('clears tags while keeping remaining front matter', () {
    const source = '---\ntitle: Guide\ntag: old\n---\nBody';
    expect(
      setFrontMatterTags(source, const []),
      '---\ntitle: Guide\n---\nBody',
    );
  });

  test('removes the front matter block when only tags were present', () {
    expect(
      setFrontMatterTags('---\ntags: [a]\n---\nBody\n', const []),
      'Body\n',
    );
  });

  test('keeps CRLF line endings', () {
    const source = '---\r\ntitle: A\r\ntags: old\r\n---\r\nBody\r\n';
    expect(
      setFrontMatterTags(source, ['a', 'b']),
      '---\r\ntitle: A\r\ntags: [a, b]\r\n---\r\nBody\r\n',
    );
  });

  test('round-trips tags with commas and quotes through FrontMatter', () {
    final next = setFrontMatterTags('# Title\n', [
      'plain',
      'a,b',
      'with space',
      '中文，标签',
    ]);
    final parsed = FrontMatter.parse(next);
    expect(parsed.tags, ['plain', 'a,b', 'with space', '中文，标签']);
  });

  test('deduplicates tags and strips leading hash signs', () {
    final next = setFrontMatterTags('# Title', ['#flutter', 'flutter', ' x ']);
    expect(next, '---\ntags: [flutter, x]\n---\n# Title');
  });
}
