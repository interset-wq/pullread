import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_epub.dart';

void main() {
  late Directory temp;
  late Directory repo;

  void writeBytes(String relative, List<int> bytes) {
    final file = File(p.joinAll([repo.path, ...relative.split('/')]));
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
  }

  void writeText(String relative, String content) {
    writeBytes(relative, utf8.encode(content));
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-epub-');
    repo = Directory(p.join(temp.path, 'repo'))..createSync();
    writeBytes('cover.png', const [137, 80, 78, 71, 1, 2, 3]);
    writeBytes('book/pic.png', const [137, 80, 78, 71, 4, 5, 6]);
    writeBytes('outside.png', const [137, 80, 78, 71, 9, 9, 9]);
    writeText('book/ch1.md', '''---
title: ignored front matter
---
# Hello & <World>

Text with **bold** and <span>raw</span><br>line.

![pic](pic.png)
![missing](missing.png)
![outside](../../outside.png)

[Next](ch2.md#sec)
[Site](https://example.com/?a=1&b=2)

```dart
final x = 1 < 2;
```

- [x] done
''');
    writeText(
      'book/ch2.md',
      '# Chapter Two\n\n## Section\n\nBack to [first](ch1.md).\n',
    );
  });

  tearDown(() {
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Best-effort cleanup on platforms with delayed handles.
    }
  });

  Future<EpubExportResult> buildBook({
    List<BookChapter>? chapters,
    String? coverPath = 'cover.png',
  }) {
    return BookEpubExporter.build(
      repoRoot: repo.path,
      rootPath: 'book',
      title: 'A & <Book>',
      author: 'Jane <Doe>',
      description: 'Notes & diagrams',
      coverPath: coverPath,
      chapters:
          chapters ??
          const [
            BookChapter(title: 'First & One', path: 'book/ch1.md', depth: 0),
            BookChapter(title: 'Second <Two>', path: 'book/ch2.md', depth: 1),
            BookChapter(title: 'Missing', path: 'book/missing.md', depth: 1),
          ],
      language: 'en',
      contentsLabel: 'My Contents',
      firstChapterLabel: 'Start reading',
      modified: DateTime.utc(2026, 12, 26, 9, 30, 15),
    );
  }

  test(
    'builds a valid EPUB zip with metadata, navigation and assets',
    () async {
      final result = await buildBook();
      expect(result.fileName, 'A & Book.epub');
      expect(result.chapterCount, 2);
      expect(result.imageCount, 2);
      expect(result.bytes.sublist(0, 2), [0x50, 0x4b]);

      // EPUB requires the first entry to be an uncompressed "mimetype".
      expect((result.bytes[8] | (result.bytes[9] << 8)), 0);
      expect(utf8.decode(result.bytes.sublist(30, 38)), 'mimetype');
      expect(utf8.decode(result.bytes.sublist(38, 58)), 'application/epub+zip');

      final archive = ZipDecoder().decodeBytes(result.bytes);
      expect(archive.files.first.name, 'mimetype');
      expect(archive.files.first.compression, CompressionType.none);
      String read(String name) => utf8.decode(archive.findFile(name)!.content);

      expect(archive.findFile('META-INF/container.xml'), isNotNull);
      expect(
        read('META-INF/container.xml'),
        contains('full-path="OEBPS/content.opf"'),
      );
      final opf = read('OEBPS/content.opf');
      expect(opf, contains('<dc:title>A &amp; &lt;Book&gt;</dc:title>'));
      expect(opf, contains('<dc:creator>Jane &lt;Doe&gt;</dc:creator>'));
      expect(
        opf,
        contains('<dc:description>Notes &amp; diagrams</dc:description>'),
      );
      expect(
        opf,
        contains(
          '<meta property="dcterms:modified">2026-12-26T09:30:15Z</meta>',
        ),
      );
      expect(opf, contains('properties="cover-image"'));
      expect(opf, contains('id="cover-page"'));
      expect(opf, isNot(contains('missing.md')));
      expect(opf, isNot(contains('chapter-3')));

      final nav = read('OEBPS/nav.xhtml');
      expect(nav, contains('My Contents'));
      expect(nav, contains('Start reading'));
      expect(nav, contains('First &amp; One'));
      expect(nav, contains('Second &lt;Two&gt;'));
      expect(nav, contains('chapter-1.xhtml'));
      expect(nav, contains('chapter-2.xhtml'));
      expect(nav, contains('<ol'));
      expect(nav, contains('</ol>'));

      final ncx = read('OEBPS/toc.ncx');
      expect(ncx, contains('<text>First &amp; One</text>'));
      expect(ncx, contains('<content src="chapter-2.xhtml"/>'));
      expect(read('OEBPS/cover.xhtml'), contains('class="cover"'));
    },
  );

  test('renders well-formed chapter XHTML and rewrites local links', () async {
    final result = await buildBook();
    final archive = ZipDecoder().decodeBytes(result.bytes);
    String read(String name) => utf8.decode(archive.findFile(name)!.content);

    final first = read('OEBPS/chapter-1.xhtml');
    expect(
      first,
      contains('<h1 id="hello--ltworldgt">Hello &amp; &lt;World&gt;</h1>'),
    );
    expect(first, isNot(contains('ignored front matter')));
    expect(first, contains('<strong>bold</strong>'));
    expect(first, contains('&lt;span&gt;raw&lt;/span&gt;'));
    expect(first, isNot(contains('<span>raw</span>')));
    expect(first, contains('<br />'));
    expect(first, contains('<img src="images/image-2.png" alt="pic" />'));
    expect(first, contains('class="missing-image"'));
    expect(first, contains('>missing</span>'));
    expect(first, contains('>outside</span>'));
    expect(first, contains('href="chapter-2.xhtml#sec"'));
    expect(first, contains('href="https://example.com/?a=1&amp;b=2"'));
    expect(first, contains('<input type="checkbox"'));
    expect(first, contains(' />'));
    expect(first, contains('<code class="language-dart">final x = 1 &lt; 2;'));
    expect(first, contains('<li class="task-list-item">'));

    final second = read('OEBPS/chapter-2.xhtml');
    expect(second, contains('<h2 id="section">Section</h2>'));
    expect(second, contains('href="chapter-1.xhtml"'));

    expect(archive.findFile('OEBPS/images/image-1.png')!.content, [
      137,
      80,
      78,
      71,
      1,
      2,
      3,
    ]);
    final image = archive.findFile('OEBPS/images/image-2.png');
    expect(image, isNotNull);
    expect(image!.content, [137, 80, 78, 71, 4, 5, 6]);
    expect(
      archive.files.where((file) => file.name.startsWith('OEBPS/images/')),
      hasLength(2),
    );
  });

  test('skips escaping image paths and unreachable chapters', () async {
    writeText(
      'book/ch1.md',
      '# Escapes\n\n![outside](../../outside.png)\n![missing](nope.png)\n',
    );
    final result = await buildBook(
      chapters: const [
        BookChapter(title: 'Escape', path: 'book/ch1.md'),
        BookChapter(title: 'Gone', path: 'book/gone.md'),
      ],
      coverPath: null,
    );
    expect(result.chapterCount, 1);
    expect(result.imageCount, 0);
    final archive = ZipDecoder().decodeBytes(result.bytes);
    final chapter = utf8.decode(
      archive.findFile('OEBPS/chapter-1.xhtml')!.content,
    );
    expect(chapter, isNot(contains('images/')));
    expect(chapter, contains('>outside</span>'));
    expect(chapter, contains('>missing</span>'));
    expect(
      archive.files.where((f) => f.name.startsWith('OEBPS/images/')),
      isEmpty,
    );
  });

  test('rejects books without readable chapters', () async {
    await expectLater(
      buildBook(
        chapters: const [BookChapter(title: 'Missing', path: 'book/none.md')],
      ),
      throwsA(isA<EpubExportException>()),
    );
    await expectLater(
      buildBook(chapters: const []),
      throwsA(isA<EpubExportException>()),
    );
  });

  test('file names are sanitized for sharing', () {
    expect(BookEpubExporter.fileNameFor('  A/B: "Notes"?  '), 'A B Notes.epub');
    expect(BookEpubExporter.fileNameFor('....'), 'book.epub');
    expect(BookEpubExporter.fileNameFor('...'), 'book.epub');
    expect(BookEpubExporter.fileNameFor(''), 'book.epub');
    expect(BookEpubExporter.fileNameFor('x' * 120), '${'x' * 80}.epub');
  });
}
