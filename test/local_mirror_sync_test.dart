import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/local/local_folder_service.dart';

/// 本地文件夹镜像的回归测试（桌面路径实现，可跑在 Windows/Linux CI）。
///
/// 重点不是「拷贝对不对」，而是两条不变量：
/// 1. 编辑器保存过但写回失败的文件，重镜像时不能被源侧旧内容覆盖；
/// 2. 源侧删除的文件，镜像里也要删除。
void main() {
  late Directory root;
  late Directory src;
  late Directory mirror;
  late LocalFolder folder;

  setUp(() {
    root = Directory(
      'temp/mirror-sync-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    src = Directory('${root.path}/src')..createSync(recursive: true);
    mirror = Directory('${root.path}/mirror')..createSync(recursive: true);
    folder = LocalFolder(uri: src.path, name: 'mirror');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('首次镜像全量拷贝，未变化的文件不重复拷贝', () async {
    File('${src.path}/a.md').writeAsStringSync('v1');
    Directory('${src.path}/sub').createSync();
    File('${src.path}/sub/b.md').writeAsStringSync('b');

    expect(await LocalFolderService.syncInto(folder, mirror), 2);
    expect(File('${mirror.path}/a.md').readAsStringSync(), 'v1');
    expect(File('${mirror.path}/sub/b.md').readAsStringSync(), 'b');

    // 第二次没有任何源侧变化：0 次写入
    expect(await LocalFolderService.syncInto(folder, mirror), 0);
  });

  test('源文件变化时只重拷变化的那一个', () async {
    File('${src.path}/a.md').writeAsStringSync('v1');
    File('${src.path}/b.md').writeAsStringSync('b');
    await LocalFolderService.syncInto(folder, mirror);

    File('${src.path}/a.md').writeAsStringSync('v2 changed');
    expect(await LocalFolderService.syncInto(folder, mirror), 1);
    expect(File('${mirror.path}/a.md').readAsStringSync(), 'v2 changed');
  });

  test('待写回的编辑在重镜像时不被源侧旧内容覆盖', () async {
    File('${src.path}/a.md').writeAsStringSync('v1');
    await LocalFolderService.syncInto(folder, mirror);

    // 模拟编辑器保存：先落镜像，写回原文件夹失败 → 记录待写回
    File('${mirror.path}/a.md').writeAsStringSync('edited in app');
    LocalFolderService.markPending(mirror.path, 'a.md');
    expect(LocalFolderService.pendingCount(mirror.path), 1);

    // 源侧此时仍是旧内容（写回失败），再次打开会触发一次同步
    File('${src.path}/a.md').writeAsStringSync('v1');
    await LocalFolderService.syncInto(folder, mirror);

    expect(
      File('${mirror.path}/a.md').readAsStringSync(),
      'edited in app',
      reason: '未写回的修改是唯一副本，不能被覆盖',
    );
    expect(LocalFolderService.pendingCount(mirror.path), 1);
  });

  test('源侧删除的文件从镜像移除，待写回的不删', () async {
    File('${src.path}/keep.md').writeAsStringSync('keep');
    File('${src.path}/drop.md').writeAsStringSync('drop');
    File('${src.path}/pending.md').writeAsStringSync('old');
    await LocalFolderService.syncInto(folder, mirror);

    File('${mirror.path}/pending.md').writeAsStringSync('edited');
    LocalFolderService.markPending(mirror.path, 'pending.md');

    File('${src.path}/drop.md').deleteSync();
    File('${src.path}/pending.md').deleteSync();

    await LocalFolderService.syncInto(folder, mirror);

    expect(File('${mirror.path}/drop.md').existsSync(), isFalse);
    expect(File('${mirror.path}/keep.md').existsSync(), isTrue);
    expect(
      File('${mirror.path}/pending.md').readAsStringSync(),
      'edited',
      reason: '源侧删除不应连带删掉未写回的编辑',
    );
  });

  test('写回成功清除记录后，同步恢复正常覆盖', () async {
    File('${src.path}/a.md').writeAsStringSync('v1');
    await LocalFolderService.syncInto(folder, mirror);

    File('${mirror.path}/a.md').writeAsStringSync('edited');
    LocalFolderService.markPending(mirror.path, 'a.md');
    LocalFolderService.clearPending(mirror.path, 'a.md');
    expect(LocalFolderService.pendingCount(mirror.path), 0);

    File('${src.path}/a.md').writeAsStringSync('v2 from pc');
    await LocalFolderService.syncInto(folder, mirror);
    expect(File('${mirror.path}/a.md').readAsStringSync(), 'v2 from pc');
  });

  group('不可读源目录保护镜像', () {
    Future<bool> chmod(String path, String mode) async {
      if (Platform.isWindows) return false;
      final result = await Process.run('chmod', [mode, path]);
      return result.exitCode == 0;
    }

    test('源目录失去权限时保留镜像且不抛错', () async {
      File('${src.path}/a.md').writeAsStringSync('a');
      Directory('${src.path}/sub').createSync();
      File('${src.path}/sub/b.md').writeAsStringSync('b');
      await LocalFolderService.syncInto(folder, mirror);

      expect(await chmod(src.path, '000'), isTrue);
      try {
        try {
          src.listSync(recursive: true);
          return; // 特权环境（root）忽略权限位，跳过断言
        } on Object {
          // 权限生效
        }
        expect(await LocalFolderService.syncInto(folder, mirror), 0);
        expect(File('${mirror.path}/a.md').readAsStringSync(), 'a');
        expect(File('${mirror.path}/sub/b.md').readAsStringSync(), 'b');
        expect(LocalFolderService.isLocalMirror(mirror.path), isTrue);
      } finally {
        await chmod(src.path, '755');
      }
    });

    test('单个源文件不可读时跳过并保留旧镜像', () async {
      final source = File('${src.path}/a.md')..writeAsStringSync('old');
      await LocalFolderService.syncInto(folder, mirror);

      source.writeAsStringSync('new content on disk');
      expect(await chmod(source.path, '000'), isTrue);
      try {
        try {
          source.readAsBytesSync();
          return; // 特权环境忽略权限位
        } on Object {
          // 权限生效
        }
        expect(await LocalFolderService.syncInto(folder, mirror), 0);
        expect(File('${mirror.path}/a.md').readAsStringSync(), 'old');
      } finally {
        await chmod(source.path, '644');
      }

      // 恢复可读后下次同步补上新内容
      expect(await LocalFolderService.syncInto(folder, mirror), 1);
      expect(
        File('${mirror.path}/a.md').readAsStringSync(),
        'new content on disk',
      );
    });
  });

  group('本地笔记新建/重命名', () {
    test('文件名规范化补 .md 并拒绝非法输入', () {
      expect(LocalFolderService.normalizeNoteFileName('新笔记'), '新笔记.md');
      expect(LocalFolderService.normalizeNoteFileName('a.MD'), 'a.MD');
      expect(LocalFolderService.normalizeNoteFileName(' 目录/笔记 '), isNull);
      expect(LocalFolderService.normalizeNoteFileName('.hidden'), isNull);
      expect(LocalFolderService.normalizeNoteFileName('a:b'), isNull);
      expect(LocalFolderService.normalizeNoteFileName(''), isNull);
      expect(
        LocalFolderService.normalizeRelativeNotePath('sub\\a.md'),
        'sub/a.md',
      );
      expect(LocalFolderService.normalizeRelativeNotePath('../a.md'), isNull);
      expect(LocalFolderService.normalizeRelativeNotePath('/a.md'), isNull);
    });

    test('新建笔记同时写入镜像与原文件夹', () async {
      final result = await LocalFolderService.createNote(
        folder: folder,
        mirrorRoot: mirror.path,
        relativePath: 'sub/新笔记.md',
        bytes: 'hello'.codeUnits,
      );
      expect(result.ok, isTrue);
      expect(result.pending, isFalse);
      expect(File('${mirror.path}/sub/新笔记.md').readAsStringSync(), 'hello');
      expect(File('${src.path}/sub/新笔记.md').readAsStringSync(), 'hello');

      final dup = await LocalFolderService.createNote(
        folder: folder,
        mirrorRoot: mirror.path,
        relativePath: 'sub/新笔记.md',
      );
      expect(dup.ok, isFalse);
      expect(dup.error, contains('same name'));
    });

    test('没有授权时新建保留镜像并记入待写回', () async {
      final result = await LocalFolderService.createNote(
        folder: null,
        mirrorRoot: mirror.path,
        relativePath: 'pending.md',
        bytes: 'offline'.codeUnits,
      );
      expect(result.mirrorOk, isTrue);
      expect(result.sourceOk, isFalse);
      expect(result.pending, isTrue);
      expect(LocalFolderService.pendingCount(mirror.path), 1);
      expect(File('${mirror.path}/pending.md').readAsStringSync(), 'offline');
    });

    test('重命名同时改镜像与原文件夹并更新清单', () async {
      File('${src.path}/old.md').writeAsStringSync('v1');
      await LocalFolderService.syncInto(folder, mirror);

      final result = await LocalFolderService.renameNote(
        folder: folder,
        mirrorRoot: mirror.path,
        fromRelativePath: 'old.md',
        toRelativePath: '新名字.md',
      );
      expect(result.ok, isTrue);
      expect(File('${mirror.path}/old.md').existsSync(), isFalse);
      expect(File('${src.path}/old.md').existsSync(), isFalse);
      expect(File('${mirror.path}/新名字.md').readAsStringSync(), 'v1');
      expect(File('${src.path}/新名字.md').readAsStringSync(), 'v1');

      // 清单已更新：再次同步不应把旧名字从源侧重新写回镜像。
      expect(await LocalFolderService.syncInto(folder, mirror), 0);
      expect(File('${mirror.path}/old.md').existsSync(), isFalse);
    });

    test('待写回的新笔记重命名后写到源侧新路径', () async {
      await LocalFolderService.createNote(
        folder: null,
        mirrorRoot: mirror.path,
        relativePath: 'draft.md',
        bytes: 'draft body'.codeUnits,
      );
      expect(LocalFolderService.pendingCount(mirror.path), 1);

      final result = await LocalFolderService.renameNote(
        folder: folder,
        mirrorRoot: mirror.path,
        fromRelativePath: 'draft.md',
        toRelativePath: 'final.md',
      );
      expect(result.ok, isTrue);
      expect(LocalFolderService.pendingCount(mirror.path), 0);
      expect(File('${src.path}/draft.md').existsSync(), isFalse);
      expect(File('${src.path}/final.md').readAsStringSync(), 'draft body');
      expect(File('${mirror.path}/final.md').readAsStringSync(), 'draft body');
    });

    test('原文件夹重命名失败时回滚镜像改名', () async {
      // 镜像里有、原文件夹没有：重命名源侧失败，镜像应保持旧名字。
      File('${mirror.path}/orphan.md').writeAsStringSync('mirror only');
      final result = await LocalFolderService.renameNote(
        folder: folder,
        mirrorRoot: mirror.path,
        fromRelativePath: 'orphan.md',
        toRelativePath: 'renamed.md',
      );
      expect(result.ok, isFalse);
      expect(File('${mirror.path}/orphan.md').existsSync(), isTrue);
      expect(File('${mirror.path}/renamed.md').existsSync(), isFalse);
      expect(
        File('${mirror.path}/orphan.md').readAsStringSync(),
        'mirror only',
      );
    });

    test('重命名拒绝跨目录与同名冲突', () async {
      File('${src.path}/a.md').writeAsStringSync('a');
      Directory('${src.path}/sub').createSync();
      File('${src.path}/sub/b.md').writeAsStringSync('b');
      await LocalFolderService.syncInto(folder, mirror);

      final cross = await LocalFolderService.renameNote(
        folder: folder,
        mirrorRoot: mirror.path,
        fromRelativePath: 'a.md',
        toRelativePath: 'sub/a.md',
      );
      expect(cross.ok, isFalse);
      expect(cross.error, contains('within the same folder'));

      final conflict = await LocalFolderService.renameNote(
        folder: folder,
        mirrorRoot: mirror.path,
        fromRelativePath: 'a.md',
        toRelativePath: 'sub/b.md',
      );
      expect(conflict.ok, isFalse);
    });
  });

  group('LocalFolder 持久化', () {
    test('旧记录（无书签）仍可解码，编码保持两段', () {
      final f = LocalFolder.decode('/docs/notes||notes');
      expect(f.uri, '/docs/notes');
      expect(f.name, 'notes');
      expect(f.bookmark, isNull);
      expect(f.encode(), '/docs/notes||notes');
    });

    test('iOS 书签随记录编码、解码', () {
      const bookmark = 'Ym9va21hcms+/=';
      final f = LocalFolder(
        uri: '/private/var/mobile/notes',
        name: 'notes-2',
        bookmark: bookmark,
      );
      expect(f.encode(), '/private/var/mobile/notes||notes-2||$bookmark');

      final decoded = LocalFolder.decode(f.encode());
      expect(decoded.uri, '/private/var/mobile/notes');
      expect(decoded.name, 'notes-2');
      expect(decoded.bookmark, bookmark);
    });

    test('空书签段视作无书签（旧版写回的三段格式）', () {
      final f = LocalFolder.decode('/a/b||b||');
      expect(f.bookmark, isNull);
      expect(f.encode(), '/a/b||b');
    });
  });
}
