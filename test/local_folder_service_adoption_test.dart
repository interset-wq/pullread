import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/local/local_folder_service.dart';
import 'package:pullread/src/local/mirror_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

/// Adapter migration coverage: existing folder records, raw mirror layout,
/// legacy state files, pending conflict protection and source-parent policy.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory docs;
  late Directory src;
  late Directory mirror;

  setUp(() {
    root = Directory.systemTemp.createTempSync('local-adoption-');
    docs = Directory('${root.path}${Platform.pathSeparator}docs')
      ..createSync(recursive: true);
    src = Directory('${root.path}${Platform.pathSeparator}src')
      ..createSync(recursive: true);
    mirror = Directory(
      '${docs.path}${Platform.pathSeparator}local'
      '${Platform.pathSeparator}notes',
    );
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    SharedPreferences.setMockInitialValues({
      'localFolders': ['${src.path}||notes'],
    });
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  test('syncFolder keeps the raw mirror layout, marker and names', () async {
    File('${src.path}${Platform.pathSeparator}a.md').writeAsStringSync('v1');
    Directory('${src.path}${Platform.pathSeparator}sub').createSync();
    File('${src.path}${Platform.pathSeparator}sub${Platform.pathSeparator}b.md')
        .writeAsStringSync('b');
    File('${src.path}${Platform.pathSeparator}skip.tmp').writeAsStringSync('x');

    final folder = (await LocalFolderService.listFolders()).single;
    expect(folder.uri, src.path);
    expect(folder.name, 'notes');
    expect(await LocalFolderService.syncFolder(folder), 2);

    expect(
      (await LocalFolderService.mirrorDir('notes')).path,
      mirror.path,
      reason: '旧版记录按原始文件夹名定位镜像目录',
    );
    expect(LocalFolderService.isLocalMirror(mirror.path), isTrue);
    expect(
      File('${mirror.path}${Platform.pathSeparator}a.md').readAsStringSync(),
      'v1',
    );
    expect(
      File(
        '${mirror.path}${Platform.pathSeparator}sub'
        '${Platform.pathSeparator}b.md',
      ).readAsStringSync(),
      'b',
    );
    expect(
      File('${mirror.path}${Platform.pathSeparator}skip.tmp').existsSync(),
      isFalse,
    );
    expect(
      File('${mirror.path}${Platform.pathSeparator}.pullread_manifest.json')
          .existsSync(),
      isTrue,
    );
    expect((await LocalFolderService.matchMirror(mirror.path))?.name, 'notes');

    // 再次同步不清掉镜像标记，也没有新增拷贝。
    expect(await LocalFolderService.syncFolder(folder), 0);
    expect(LocalFolderService.isLocalMirror(mirror.path), isTrue);
    expect(await LocalFolderService.allPending(), isEmpty);
  });

  test(
    'legacy manifest and pending JSON stay readable by the adapter',
    () async {
      final sourceFile = File('${src.path}${Platform.pathSeparator}a.md')
        ..writeAsStringSync('source-old');
      final stat = sourceFile.statSync();
      final stamp =
          '{"s":${stat.size},"m":${stat.modified.millisecondsSinceEpoch}}';
      mirror.createSync(recursive: true);
      File('${mirror.path}${Platform.pathSeparator}.pullread_manifest.json')
          .writeAsStringSync('{"version":1,"files":{"a.md":$stamp}}');
      File('${mirror.path}${Platform.pathSeparator}.pullread_pending.json')
          .writeAsStringSync('{"version":1,"files":[{"p":"a.md","b":$stamp}]}');
      File('${mirror.path}${Platform.pathSeparator}a.md')
          .writeAsStringSync('mirror-edit');

      expect(LocalFolderService.pendingCount(mirror.path), 1);
      expect(
        LocalFolderService.pendingEdits(mirror.path).single.base,
        MirrorStamp(stat.size, stat.modified.millisecondsSinceEpoch),
      );

      final folder = LocalFolder(uri: src.path, name: 'notes');
      expect(await LocalFolderService.syncInto(folder, mirror), 0);
      expect(
        File('${mirror.path}${Platform.pathSeparator}a.md').readAsStringSync(),
        'mirror-edit',
        reason: '旧待写回记录同样不能被源侧旧内容覆盖',
      );
      expect(LocalFolderService.pendingCount(mirror.path), 1);

      final pending = await LocalFolderService.allPending();
      expect(pending, hasLength(1));
      expect(pending.single.$1.name, 'notes');
      expect(pending.single.$2.relativePath, 'a.md');
    },
  );

  test(
    'saveEdit keeps pending when the source parent directory vanished',
    () async {
      final folder = (await LocalFolderService.listFolders()).single;
      Directory('${src.path}${Platform.pathSeparator}sub').createSync();
      File(
        '${src.path}${Platform.pathSeparator}sub${Platform.pathSeparator}n.md',
      ).writeAsStringSync('n1');
      await LocalFolderService.syncFolder(folder);

      Directory('${src.path}${Platform.pathSeparator}sub')
          .deleteSync(recursive: true);

      final saved = await LocalFolderService.saveEditInMirror(
        mirrorRoot: mirror.path,
        relativePath: 'sub/n.md',
        bytes: 'n2'.codeUnits,
      );
      expect(saved.mirrorOk, isTrue);
      expect(saved.sourceOk, isFalse);
      expect(saved.pending, isTrue);
      expect(
        File(
          '${mirror.path}${Platform.pathSeparator}sub'
          '${Platform.pathSeparator}n.md',
        ).readAsStringSync(),
        'n2',
      );
      expect(
        Directory('${src.path}${Platform.pathSeparator}sub').existsSync(),
        isFalse,
        reason: '写回不替用户在源侧重建已删除目录',
      );
      expect(LocalFolderService.pendingCount(mirror.path), 1);

      expect(
        await LocalFolderService.writeBack(folder, 'sub/n.md', 'n3'.codeUnits),
        isFalse,
      );
      expect(
        Directory('${src.path}${Platform.pathSeparator}sub').existsSync(),
        isFalse,
      );
    },
  );

  test('conflict is preserved until an explicit forced retry', () async {
    final folder = (await LocalFolderService.listFolders()).single;
    final sourceFile = File('${src.path}${Platform.pathSeparator}n.md')
      ..writeAsStringSync('v1');
    await LocalFolderService.syncFolder(folder);

    final saved = await LocalFolderService.saveEditInMirror(
      mirrorRoot: mirror.path,
      relativePath: 'n.md',
      bytes: 'local'.codeUnits,
    );
    expect(saved.sourceOk, isTrue);
    expect(sourceFile.readAsStringSync(), 'local');

    File('${mirror.path}${Platform.pathSeparator}n.md')
        .writeAsStringSync('local2');
    LocalFolderService.markPending(mirror.path, 'n.md');
    sourceFile.writeAsStringSync('external changed');

    expect(await LocalFolderService.retryPending(folder), (0, 1));
    expect(sourceFile.readAsStringSync(), 'external changed');
    expect(
      File('${mirror.path}${Platform.pathSeparator}n.md').readAsStringSync(),
      'local2',
    );
    expect(
      LocalFolderService.pendingEdits(mirror.path).single.conflict,
      isTrue,
    );

    expect(await LocalFolderService.retryPending(folder, force: true), (1, 0));
    expect(sourceFile.readAsStringSync(), 'local2');
    expect(LocalFolderService.pendingCount(mirror.path), 0);
  });

  test(
    'removeFolder deletes the mirror and record but not the source',
    () async {
      final folder = (await LocalFolderService.listFolders()).single;
      File('${src.path}${Platform.pathSeparator}a.md')
          .writeAsStringSync('source');
      await LocalFolderService.syncFolder(folder);
      expect(mirror.existsSync(), isTrue);

      await LocalFolderService.removeFolder(folder);

      expect(mirror.existsSync(), isFalse);
      expect(await LocalFolderService.listFolders(), isEmpty);
      expect(LocalFolderService.isLocalMirror(mirror.path), isFalse);
      expect(
        File('${src.path}${Platform.pathSeparator}a.md').readAsStringSync(),
        'source',
      );
    },
  );

  test(
    'legacy records with bookmarks round-trip and survive other removal',
    () async {
      final other = Directory('${root.path}${Platform.pathSeparator}other')
        ..createSync();
      SharedPreferences.setMockInitialValues({
        'localFolders': [
          '${src.path}||notes||Ym9va21hcms=',
          '${other.path}||keep',
        ],
      });

      final folders = await LocalFolderService.listFolders();
      expect(folders, hasLength(2));
      expect(folders.first.bookmark, 'Ym9va21hcms=');
      expect(folders.last.bookmark, isNull);

      await LocalFolderService.removeFolder(folders.first);

      final remaining = await LocalFolderService.listFolders();
      expect(remaining.single.uri, other.path);
      expect(remaining.single.name, 'keep');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('localFolders'), ['${other.path}||keep']);
    },
  );

  test('raw legacy mirror names keep spaces and unicode', () async {
    final unicode = Directory('${root.path}${Platform.pathSeparator}笔记 资料')
      ..createSync();
    File('${unicode.path}${Platform.pathSeparator}a.md')
        .writeAsStringSync('v1');
    SharedPreferences.setMockInitialValues({
      'localFolders': ['${unicode.path}||笔记 资料'],
    });

    final folder = (await LocalFolderService.listFolders()).single;
    final expected = Directory(
      '${docs.path}${Platform.pathSeparator}local'
      '${Platform.pathSeparator}笔记 资料',
    );
    expect(await LocalFolderService.syncFolder(folder), 1);
    expect(expected.existsSync(), isTrue);
    expect(
      File('${expected.path}${Platform.pathSeparator}a.md').readAsStringSync(),
      'v1',
    );
    expect(LocalFolderService.isLocalMirror(expected.path), isTrue);
    expect(await LocalFolderService.allPending(), isEmpty);
  });

  test(
    'saveEditInMirror without a matching folder queues mirror-only edit',
    () async {
      final orphan = Directory(
        '${docs.path}${Platform.pathSeparator}local'
        '${Platform.pathSeparator}orphan',
      )..createSync(recursive: true);
      File('${orphan.path}${Platform.pathSeparator}a.md')
          .writeAsStringSync('v1');

      final saved = await LocalFolderService.saveEditInMirror(
        mirrorRoot: orphan.path,
        relativePath: 'a.md',
        bytes: 'v2'.codeUnits,
      );

      expect(saved.mirrorOk, isTrue);
      expect(saved.sourceOk, isFalse);
      expect(saved.pending, isTrue);
      expect(
        File('${orphan.path}${Platform.pathSeparator}a.md').readAsStringSync(),
        'v2',
      );
      expect(LocalFolderService.pendingCount(orphan.path), 1);
    },
  );

  test('strict rename rejects a source destination collision safely', () async {
    final folder = (await LocalFolderService.listFolders()).single;
    File('${src.path}${Platform.pathSeparator}a.md').writeAsStringSync('a');
    File('${src.path}${Platform.pathSeparator}b.md').writeAsStringSync('b');
    await LocalFolderService.syncFolder(folder);

    File('${src.path}${Platform.pathSeparator}c.md')
        .writeAsStringSync('external c');
    final result = await LocalFolderService.renameNote(
      folder: folder,
      mirrorRoot: mirror.path,
      fromRelativePath: 'a.md',
      toRelativePath: 'c.md',
    );

    expect(result.ok, isFalse);
    expect(
      File('${mirror.path}${Platform.pathSeparator}a.md').readAsStringSync(),
      'a',
    );
    expect(
      File('${mirror.path}${Platform.pathSeparator}c.md').existsSync(),
      isFalse,
    );
    expect(LocalFolderService.pendingCount(mirror.path), 0);
    expect(
      File('${src.path}${Platform.pathSeparator}a.md').existsSync(),
      isTrue,
    );
    expect(
      File('${src.path}${Platform.pathSeparator}c.md').readAsStringSync(),
      'external c',
    );
  });

  test('rename resolves a pending edit by writing the destination source file', () async {
    final folder = (await LocalFolderService.listFolders()).single;
    Directory('${src.path}${Platform.pathSeparator}sub').createSync();
    File('${src.path}${Platform.pathSeparator}sub${Platform.pathSeparator}a.md')
        .writeAsStringSync('old');
    await LocalFolderService.syncFolder(folder);
    final saved = await LocalFolderService.saveEditInMirror(
      mirrorRoot: mirror.path,
      relativePath: 'sub/a.md',
      bytes: 'edited'.codeUnits,
    );
    expect(saved.sourceOk, isTrue);
    File(
      '${mirror.path}${Platform.pathSeparator}sub${Platform.pathSeparator}a.md',
    ).writeAsStringSync('local edit');
    LocalFolderService.markPending(mirror.path, 'sub/a.md');

    final renamed = await LocalFolderService.renameNote(
      folder: folder,
      mirrorRoot: mirror.path,
      fromRelativePath: 'sub/a.md',
      toRelativePath: 'sub/b.md',
    );
    expect(renamed.ok, isTrue);
    expect(
      File(
        '${src.path}${Platform.pathSeparator}sub${Platform.pathSeparator}b.md',
      ).readAsStringSync(),
      'local edit',
    );
    expect(
      File(
        '${src.path}${Platform.pathSeparator}sub${Platform.pathSeparator}a.md',
      ).existsSync(),
      isFalse,
    );
    expect(LocalFolderService.pendingCount(mirror.path), 0);
  });

  test('convertRepoToLocalFolder moves repo into managed local folder', () async {
    final reposRoot = Directory('${docs.path}${Platform.pathSeparator}repos')
      ..createSync(recursive: true);
    final repo = Directory('${reposRoot.path}${Platform.pathSeparator}demo')
      ..createSync(recursive: true);
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    File('${repo.path}${Platform.pathSeparator}README.md')
        .writeAsStringSync('# Demo');

    final folder = await LocalFolderService.convertRepoToLocalFolder(repo);

    expect(folder.name, 'demo');
    expect(folder.isManaged, isTrue);
    expect(repo.existsSync(), isFalse);
    final converted = Directory(
      '${docs.path}${Platform.pathSeparator}local${Platform.pathSeparator}demo',
    );
    expect(converted.existsSync(), isTrue);
    expect(
      Directory('${converted.path}${Platform.pathSeparator}.git').existsSync(),
      isFalse,
    );
    expect(
      File('${converted.path}${Platform.pathSeparator}README.md')
          .readAsStringSync(),
      '# Demo',
    );
    expect(LocalFolderService.isLocalMirror(converted.path), isTrue);
    final folders = await LocalFolderService.listFolders();
    expect(folders.any((f) => f.name == 'demo' && f.isManaged), isTrue);
  });
}
