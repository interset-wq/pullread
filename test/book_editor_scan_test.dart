import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/books/book_editor_page.dart';

NoteFile _note(String relativePath) => NoteFile(
  relativePath: relativePath,
  absolutePath: relativePath,
  modified: DateTime(2026),
  sizeBytes: 1,
);

void main() {
  test('README chapters use the parent directory as title', () {
    final chapters = BookEditorPage.scanChapters([
      _note('docs/chapter1/README.md'),
      _note('docs/chapter2/README.md'),
      _note('docs/chapter2/guide.md'),
    ], null);

    expect(chapters.map((c) => c.path), [
      'docs/chapter1/README.md',
      'docs/chapter2/guide.md',
      'docs/chapter2/README.md',
    ]);
    expect(chapters.map((c) => c.title), ['chapter1', 'guide', 'chapter2']);
    expect(chapters.map((c) => c.depth), [1, 1, 1]);
  });

  test('manual chapter titles also expand README to its parent', () {
    expect(
      BookEditorPage.chapterTitleForPath('docs/chapter1/README.md'),
      'chapter1',
    );
    expect(
      BookEditorPage.chapterTitleForPath('docs/chapter1/guide.md'),
      'guide',
    );
  });

  test('whole-repo scan keeps Markdown only and natural order', () {
    final chapters = BookEditorPage.scanChapters([
      _note('chapter10.md'),
      _note('chapter2.md'),
      _note('assets/logo.png'),
    ], '');

    expect(chapters.map((c) => c.path), ['chapter2.md', 'chapter10.md']);
    expect(chapters.map((c) => c.depth), [0, 0]);
  });

  test('docs first draft maps subdirectory depth for tree indent', () {
    final chapters = BookEditorPage.scanChapters([
      _note('docs/intro.md'),
      _note('docs/part1/ch1.md'),
      _note('docs/part1/ch2/README.md'),
    ], '');

    expect(chapters.map((c) => c.depth), [1, 2, 3]);
    expect(chapters.map((c) => c.title), ['intro', 'ch1', 'ch2']);
  });
}
