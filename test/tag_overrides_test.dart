import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/notes/tag_index.dart';
import 'package:pullread/src/notes/tag_overrides.dart';
import 'package:pullread/src/ui/reader/reader_controller.dart';

void main() {
  late Directory parent;
  late Directory root;

  setUp(() {
    parent = Directory(
      'temp/tag-overrides-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    root = Directory('${parent.path}${Platform.pathSeparator}repo')
      ..createSync();
  });

  tearDown(() {
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });

  File write(String name, String content) {
    final file = File('${root.path}${Platform.pathSeparator}$name');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    return file;
  }

  test('renames, merges and deletes tags in .meta without touching files', () {
    final file = write('a.md', '---\ntags: [flutter, 笔记, 移动]\n---\n正文');

    var rules = TagOverrides.load(root).rename('flutter', 'mobile');
    expect(TagOverrides.save(root, rules), isTrue);
    var files = TagIndex.scanSync(roots: [root]);
    expect(files.single.tags.toSet(), {'mobile', '笔记', '移动'});
    expect(file.readAsStringSync(), contains('tags: [flutter, 笔记, 移动]'));

    rules = TagOverrides.load(root).rename('mobile', 'app');
    expect(TagOverrides.save(root, rules), isTrue);
    files = TagIndex.scanSync(roots: [root]);
    expect(files.single.tags.toSet(), {'app', '笔记', '移动'});

    rules = TagOverrides.load(root).rename('移动', '笔记');
    expect(TagOverrides.save(root, rules), isTrue);
    files = TagIndex.scanSync(roots: [root]);
    expect(files.single.tags.toSet(), {'app', '笔记'});

    rules = TagOverrides.load(root).deleteTag('笔记');
    expect(TagOverrides.save(root, rules), isTrue);
    files = TagIndex.scanSync(roots: [root]);
    expect(files.single.tags, ['app']);

    final meta = File(
      '${parent.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}tag_overrides'
      '${Platform.pathSeparator}repo.json',
    );
    expect(meta.existsSync(), isTrue);
  });

  test('deleting a renamed target hides tags previously renamed into it', () {
    final rules = TagOverrides.empty
        .rename('old', 'mid')
        .rename('mid', 'new')
        .deleteTag('new');
    expect(rules.apply(['old', 'mid', 'new', 'keep']), ['keep']);
  });

  test('renaming to a previously deleted tag revives the target', () {
    final rules = TagOverrides.empty
        .deleteTag('target')
        .rename('other', 'target');
    expect(rules.apply(['other', 'target']), ['target']);
  });

  test('corrupt or missing override files fall back to original tags', () {
    final meta = File(
      '${parent.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}tag_overrides'
      '${Platform.pathSeparator}repo.json',
    )..parent.createSync(recursive: true);
    meta.writeAsStringSync('{bad json');
    write('a.md', '---\ntags: [flutter]\n---\n正文');
    expect(TagIndex.scanSync(roots: [root]).single.tags, ['flutter']);
  });

  test('save with empty rules removes the override file', () {
    final rules = TagOverrides.empty.rename('a', 'b');
    expect(TagOverrides.save(root, rules), isTrue);
    expect(TagOverrides.save(root, TagOverrides.empty), isTrue);
    final meta = File(
      '${parent.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}tag_overrides'
      '${Platform.pathSeparator}repo.json',
    );
    expect(meta.existsSync(), isFalse);
  });

  test('reader metadata uses overridden and deleted tags', () async {
    final file = write('a.md', '---\ntags: [flutter, old]\n---\n正文');
    final rules = TagOverrides.empty
        .rename('flutter', 'mobile')
        .deleteTag('old');
    expect(TagOverrides.save(root, rules), isTrue);
    final stat = file.statSync();
    final controller = ReaderController(
      note: NoteFile(
        relativePath: 'a.md',
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
      repoRoot: root.path,
    );
    await controller.load();
    expect(controller.tags, ['mobile']);
    expect(controller.metadata['tags'], ['mobile']);
  });

  test('saved override JSON stays readable and escapes nothing unexpected', () {
    final rules = TagOverrides.empty.rename('old', '新');
    expect(TagOverrides.save(root, rules), isTrue);
    final meta = File(
      '${parent.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}tag_overrides'
      '${Platform.pathSeparator}repo.json',
    );
    final decoded = jsonDecode(meta.readAsStringSync()) as Map<String, dynamic>;
    expect(decoded['rules'], {'old': '新'});
  });
}
