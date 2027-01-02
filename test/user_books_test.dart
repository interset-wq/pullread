import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/user_books.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('user_books_test');
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  // 来源根 = tempDir/<name>，书单文件写到 tempDir/.meta/user_books/<name>.json
  String sourceRoot(String name) =>
      '${tempDir.path}${Platform.pathSeparator}$name';

  UserBook sampleBook(String id) => UserBook(
    id: id,
    title: '示例书',
    chapters: [
      const UserChapter(path: 'docs/a.md', title: 'A'),
      const UserChapter(path: 'docs/b.md', title: 'B'),
    ],
  );

  test('toSidebarMarkdown 生成 docsify 风格列表，depth 映射为缩进', () {
    final book = UserBook(
      id: '1',
      title: '书',
      chapters: [
        const UserChapter(path: 'README.md', title: '首页'),
        const UserChapter(path: 'guide/intro.md', title: '指南', depth: 1),
        const UserChapter(path: 'guide/adv.md', title: '进阶', depth: 1),
      ],
    );
    expect(book.toSidebarMarkdown(), '''
- [首页](README.md)
  - [指南](guide/intro.md)
  - [进阶](guide/adv.md)
''');
  });

  test('save 自动生成 sidebar 文件，删除书后清理', () {
    final root = sourceRoot('repo');
    UserBookStore.save(root, [sampleBook('1')]);
    final sidebar = UserBookStore.sidebarFileFor(root, '1');
    expect(sidebar.existsSync(), isTrue);
    expect(sidebar.readAsStringSync(), '''
- [A](docs/a.md)
- [B](docs/b.md)
''');

    UserBookStore.save(root, []);
    expect(sidebar.existsSync(), isFalse);
  });

  test('promoteHomeChapterFirst 把书根 README/index 置顶', () {
    final chapters = [
      const UserChapter(path: 'guide/a.md', title: 'A'),
      const UserChapter(path: 'README.md', title: 'README'),
      const UserChapter(path: 'guide/README.md', title: 'guide'),
    ];
    promoteHomeChapterFirst(chapters);
    expect(chapters.map((c) => c.path), [
      'README.md',
      'guide/a.md',
      'guide/README.md',
    ]);

    // 已经在第一位时保持原序
    final head = [
      const UserChapter(path: 'README.md', title: 'README'),
      const UserChapter(path: 'guide/a.md', title: 'A'),
    ];
    promoteHomeChapterFirst(head);
    expect(head.map((c) => c.path), ['README.md', 'guide/a.md']);

    // 没有书根 README 时不变
    final none = [const UserChapter(path: 'guide/a.md', title: 'A')];
    promoteHomeChapterFirst(none);
    expect(none.map((c) => c.path), ['guide/a.md']);
  });

  test('sidebar 文件随章节编辑同步更新', () {
    final root = sourceRoot('repo');
    UserBookStore.save(root, [sampleBook('1')]);
    UserBookStore.save(root, [
      UserBook(
        id: '1',
        title: '示例书',
        chapters: [
          const UserChapter(path: 'docs/b.md', title: 'B'),
          const UserChapter(path: 'docs/a.md', title: 'A', depth: 1),
        ],
      ),
    ]);
    expect(UserBookStore.sidebarFileFor(root, '1').readAsStringSync(), '''
- [B](docs/b.md)
  - [A](docs/a.md)
''');
  });

  test('save then read round-trips books and chapter order', () {
    final root = sourceRoot('repo');
    final book = sampleBook('1');
    UserBookStore.save(root, [book]);

    final books = UserBookStore.read(root);
    expect(books, hasLength(1));
    expect(books.first.title, '示例书');
    expect(books.first.chapters.map((c) => c.path).toList(), [
      'docs/a.md',
      'docs/b.md',
    ]);
    expect(books.first.chapters.map((c) => c.title).toList(), ['A', 'B']);
  });

  test('save replaces the previous book with the same content', () {
    final root = sourceRoot('repo');
    UserBookStore.save(root, [sampleBook('1')]);
    UserBookStore.save(root, [sampleBook('2')]);

    final books = UserBookStore.read(root);
    expect(books, hasLength(1));
    expect(books.first.id, '2');
  });

  test('origin marker round-trips and legacy books default to empty', () {
    final root = sourceRoot('origin');
    UserBookStore.save(root, [
      UserBook(
        id: 'ai',
        title: 'AI Index',
        origin: 'ai-index',
        chapters: const [UserChapter(path: 'docs/a.md', title: 'A')],
      ),
      UserBook(
        id: 'manual',
        title: 'Manual',
        chapters: const [UserChapter(path: 'docs/b.md', title: 'B')],
      ),
    ]);
    final books = UserBookStore.read(root);
    expect(books.firstWhere((b) => b.id == 'ai').isAiIndex, isTrue);
    expect(books.firstWhere((b) => b.id == 'manual').isAiIndex, isFalse);
    expect(books.firstWhere((b) => b.id == 'manual').origin, isEmpty);
  });

  test('read returns empty for missing store', () {
    expect(UserBookStore.read(sourceRoot('nothing')), isEmpty);
  });

  test('read survives a corrupted store file', () {
    final root = sourceRoot('broken');
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}user_books'
      '${Platform.pathSeparator}broken.json',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('{not json');

    expect(UserBookStore.read(root), isEmpty);
  });

  test('read drops entries without chapters but keeps valid ones', () {
    final root = sourceRoot('mixed');
    UserBookStore.save(root, [sampleBook('1')]);
    final file = UserBookStore.read(root); // 触发文件存在
    expect(file, isNotEmpty);

    // 直接写一个含空章节书单的文件
    final store = File(
      '${tempDir.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}user_books'
      '${Platform.pathSeparator}mixed.json',
    );
    store.writeAsStringSync(
      '{"version":1,"books":['
      '{"id":"1","title":"ok","root":"","chapters":[{"p":"docs/a.md","t":"A"}]},'
      '{"id":"2","title":"empty","root":"","chapters":[]}'
      ']}',
    );

    final books = UserBookStore.read(root);
    expect(books, hasLength(1));
    expect(books.first.id, '1');
  });

  test('chapter without path is dropped, title falls back to file name', () {
    final chapter = UserChapter.fromJson({'t': 'only title'});
    expect(chapter, isNull);

    final fallback = UserChapter.fromJson({'p': 'docs/readme.md'});
    expect(fallback, isNotNull);
    expect(fallback!.title, 'readme.md');
  });

  test('chapter paths are stored verbatim (%20 resolved at read time)', () {
    // 盲解码会破坏字面含 %20 的真实文件名；转义解析已移到
    // BookOutlineReader.read 对照真实文件进行（book_outline_test 覆盖）
    final chapter = UserChapter.fromJson({
      'p': 'docs/my%20file.md',
      't': 'my file',
    });
    expect(chapter, isNotNull);
    expect(chapter!.path, 'docs/my%20file.md');
  });

  test('chapter depth survives the JSON round-trip', () {
    final root = sourceRoot('repo');
    final book = UserBook(
      id: '1',
      title: '书',
      chapters: [
        const UserChapter(path: 'docs/a.md', title: 'A', depth: 1),
        const UserChapter(path: 'docs/b/c.md', title: 'C', depth: 2),
      ],
    );
    UserBookStore.save(root, [book]);

    final chapters = UserBookStore.read(root).first.chapters;
    expect(chapters[0].depth, 1);
    expect(chapters[1].depth, 2);
  });

  test('legacy chapters without depth read as depth 0', () {
    final chapter = UserChapter.fromJson({'p': 'docs/a.md', 't': 'A'});
    expect(chapter!.depth, 0);
  });

  test('duplicate chapter paths are dropped on read', () {
    final root = sourceRoot('dupes');
    UserBookStore.save(root, [
      UserBook(
        id: '1',
        title: '去重',
        chapters: const [
          UserChapter(path: 'docs/a.md', title: 'A'),
          UserChapter(path: './docs/a.md', title: 'A again'),
          UserChapter(path: 'docs/b.md', title: 'B'),
        ],
      ),
    ]);

    final chapters = UserBookStore.read(root).single.chapters;
    expect(chapters.map((c) => c.path), ['docs/a.md', 'docs/b.md']);
    expect(chapters.first.title, 'A');
  });

  test('save is atomic and leaves no temporary file behind', () {
    final root = sourceRoot('atomic');
    expect(UserBookStore.save(root, [sampleBook('1')]), isTrue);

    final storeFile = File(
      '${tempDir.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}user_books'
      '${Platform.pathSeparator}atomic.json',
    );
    expect(storeFile.existsSync(), isTrue);
    expect(File('${storeFile.path}.tmp').existsSync(), isFalse);
  });

  test('source roots with a trailing separator share the same store', () {
    final root = sourceRoot('repo');
    UserBookStore.save(root, [sampleBook('1')]);

    final withSeparator = '$root${Platform.pathSeparator}';
    expect(UserBookStore.read(withSeparator), hasLength(1));
  });
}
