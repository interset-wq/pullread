import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_locale.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/backup/meta_backup.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _zipWithUnixSymlink(String name, String target) {
  final archive = Archive();
  archive.add(
    ArchiveFile.bytes('manifest.json', utf8.encode(_manifest(metaFiles: 1))),
  );
  archive.add(ArchiveFile.bytes('settings.json', utf8.encode('{}')));
  final link = ArchiveFile.bytes(name, utf8.encode(target))..mode = 0xa1ff;
  archive.add(link);
  final bytes = Uint8List.fromList(ZipEncoder().encodeBytes(archive));
  for (var i = 0; i + 10 <= bytes.length; i++) {
    if (bytes[i] == 0x50 &&
        bytes[i + 1] == 0x4b &&
        bytes[i + 2] == 0x01 &&
        bytes[i + 3] == 0x02) {
      bytes[i + 4] = 20; // version made by low byte
      bytes[i + 5] = 3; // UNIX, so the decoder detects symlinks.
    }
  }
  return bytes;
}

Uint8List _zip(Map<String, Object?> entries) {
  final archive = Archive();
  for (final entry in entries.entries) {
    final value = entry.value;
    if (value is ArchiveFile) {
      archive.add(value);
    } else if (value is String) {
      archive.add(ArchiveFile.bytes(entry.key, utf8.encode(value)));
    } else if (value is List<int>) {
      archive.add(ArchiveFile.bytes(entry.key, value));
    }
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

String _manifest({int version = 1, int metaFiles = 0, Object? format}) =>
    jsonEncode({
      'format': format ?? 'pullread-backup',
      'version': version,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'metaFiles': metaFiles,
    });

Uint8List _validBackup({
  Map<String, Object?>? settings,
  Map<String, Object?>? meta,
  int version = 1,
  int? metaFiles,
}) {
  final metaEntries = meta ?? {'meta/repos/math/progress.json': '{"ok":1}'};
  return _zip({
    'manifest.json': _manifest(
      version: version,
      metaFiles: metaFiles ?? metaEntries.length,
    ),
    'settings.json': jsonEncode(settings ?? <String, Object?>{}),
    ...metaEntries,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;

  Directory metaDir(String scope) =>
      Directory(p.joinAll([docs.path, scope, '.meta']));

  File writeMeta(String scope, String rel, String content) {
    final file = File(p.joinAll([metaDir(scope).path, ...rel.split('/')]));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    return file;
  }

  Map<String, String> readMeta(String scope) {
    final root = metaDir(scope);
    if (!root.existsSync()) return const {};
    final out = <String, String>{};
    for (final entity in root.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      out[p.relative(entity.path, from: root.path)] = entity.readAsStringSync();
    }
    return out;
  }

  setUp(() {
    docs = Directory.systemTemp.createTempSync('meta-backup-test-');
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppPrefs.resetForTest();
  });

  tearDown(() {
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // Windows handle cleanup
    }
  });

  test('导出包含 repos/local 元数据和白名单设置，不含本地文件夹授权', () async {
    writeMeta('repos', 'math/progress.json', '{"page":3}');
    writeMeta('repos', 'math/annotations.json', '[]');
    writeMeta('local', 'note/bookmarks.json', '{"items":[]}');
    SharedPreferences.setMockInitialValues({
      'themeMode': 'dark',
      'lineHeight': 1.9,
      'ignoreRules': ['node_modules', 'build'],
      'fontIndex': 4,
      'localFolders': ['file:///tmp/secret||私密'],
      'unrelatedKey': 'not exported',
    });

    final result = await MetaBackup.exportToFile(
      docsRoot: docs.path,
      now: DateTime.utc(2026, 12, 20, 8, 30),
    );

    expect(result.fileName, 'pullread-backup-20261220-083000-000.zip');
    expect(result.metaFileCount, 3);
    expect(File(result.path).existsSync(), isTrue);
    expect(result.sizeBytes, File(result.path).lengthSync());

    final archive = ZipDecoder().decodeBytes(
      File(result.path).readAsBytesSync(),
    );
    final names = archive.files.map((f) => f.name).toSet();
    expect(names, containsAll(['manifest.json', 'settings.json']));
    expect(names, contains('meta/repos/math/progress.json'));
    expect(names, contains('meta/repos/math/annotations.json'));
    expect(names, contains('meta/local/note/bookmarks.json'));

    final manifest = jsonDecode(
      utf8.decode(archive.findFile('manifest.json')!.readBytes()!),
    ) as Map;
    expect(manifest['format'], 'pullread-backup');
    expect(manifest['version'], 1);
    expect(manifest['metaFiles'], 3);
    expect(manifest['createdAt'], '2026-12-20T08:30:00.000Z');

    final settings = jsonDecode(
      utf8.decode(archive.findFile('settings.json')!.readBytes()!),
    ) as Map;
    expect(settings['themeMode'], 'dark');
    expect(settings['lineHeight'], 1.9);
    expect(settings['ignoreRules'], ['node_modules', 'build']);
    expect(settings['fontIndex'], 4);
    expect(settings.containsKey('localFolders'), isFalse);
    expect(settings.containsKey('unrelatedKey'), isFalse);
  });

  test('白名单中的每个设置键都能导出并恢复', () async {
    final sample = <String, Object>{
      'themeMode': 'dark',
      'appLanguage': 'simplifiedChinese',
      'fontIndex': 2,
      'gitPlatform': 'gitlab',
      'defaultOwner': 'owner',
      'codeFont': 'JetBrains Mono',
      'keepScreenOn': true,
      'codeLineNumbers': true,
      'codeFoldThreshold': 50,
      'lineHeight': 1.6,
      'pageMargin': 16.0,
      'codeFoldEnabled': true,
      'appIcon': 'book',
      'swipePaging': true,
      'wideTable': true,
      'readerChapterPaging': true,
      'ignoreDefaults': false,
      'ignoreRules': ['node_modules'],
      'detailsExpanded': true,
      'silentPull': false,
      'syncFrequency': 'daily',
      'treeMode': false,
      'searchHistory': ['flutter'],
      'savedSearches': [
        jsonEncode({'name': 'Notes', 'query': 'flutter'}),
      ],
      'dirTags': true,
      'tocNumbering': true,
      'paperLight': 'sepia',
      'paperDark': 'soft',
      'obsidianCompat': true,
      'tapFeedback': true,
      'hapticFeedback': true,
      'bodyFont': 'serif',
      'readerTextAlign': 'justify',
      'paragraphSpacing': 1.2,
      'paragraphIndent': 1.0,
      'textScaleMultiplier': 1.1,
      'autoBackupEnabled': true,
      'showRepoBooks': true,
      'showBooksTab': false,
      'readAloudRate': 1.5,
      'autoHideChrome': false,
    };
    expect(sample.keys.toSet(), AppPrefs.kBackupPreferenceKeys);

    SharedPreferences.setMockInitialValues(sample);
    final exported = await MetaBackup.readBackupSettings();
    expect(exported.keys.toSet(), AppPrefs.kBackupPreferenceKeys);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await AppPrefs.load();
    expect(prefs.appLanguage, AppLanguage.system);

    await MetaBackup.importBytes(
      docsRoot: docs.path,
      bytes: _validBackup(settings: exported),
      prefs: prefs,
    );

    expect(prefs.appLanguage, AppLanguage.simplifiedChinese);
    expect(prefs.showRepoBooks, isTrue);
    expect(prefs.showBooksTab, isFalse);
    expect(prefs.readAloudRate, 1.5);
    expect(prefs.autoHideChrome, isFalse);
    expect(prefs.readerChapterPaging, isTrue);
    expect(prefs.savedSearches.single.name, 'Notes');
    expect(prefs.savedSearches.single.query, 'flutter');
    expect(prefs.mode, ThemeMode.dark);
    expect(prefs.platform.name, 'gitlab');
  });

  test('导入合并覆盖同名文件、保留本地额外文件并先做安全快照', () async {
    writeMeta('repos', 'math/progress.json', '{"old":true}');
    writeMeta('repos', 'math/keep.json', '{"keep":true}');
    SharedPreferences.setMockInitialValues({
      'themeMode': 'light',
      'lineHeight': 1.5,
      'localFolders': ['file:///keep||授权保留'],
    });
    final prefs = await AppPrefs.load();
    expect(prefs.mode, ThemeMode.light);

    final backup = _validBackup(
      settings: {
        'themeMode': 'dark',
        'lineHeight': 1.9,
        'localFolders': ['file:///evil||不应导入'],
        'autoBackupEnabled': true,
      },
      meta: {
        'meta/repos/math/progress.json': '{"new":true}',
        'meta/local/note/bookmarks.json': '{"bookmarks":[]}',
      },
    );

    var notified = 0;
    prefs.addListener(() => notified++);

    final result = await MetaBackup.importBytes(
      docsRoot: docs.path,
      bytes: backup,
      prefs: prefs,
      now: DateTime.utc(2026, 12, 20, 9),
    );

    expect(result.metaFileCount, 2);
    expect(result.settingsCount, 3, reason: 'localFolders 不在白名单内');
    expect(result.sourceCreatedAt, DateTime.utc(2026, 12, 1, 10));
    expect(result.safetyBackupPath, isNotEmpty);
    expect(File(result.safetyBackupPath).existsSync(), isTrue);
    expect(notified, greaterThan(0));

    expect(readMeta('repos'), {
      'math/progress.json': '{"new":true}',
      'math/keep.json': '{"keep":true}',
    });
    expect(readMeta('local'), {'note/bookmarks.json': '{"bookmarks":[]}'});

    // 设置写入 SharedPreferences 并原位刷新 AppPrefs。
    expect(prefs.mode, ThemeMode.dark);
    expect(prefs.lineHeight, 1.9);
    expect(prefs.autoBackupEnabled, isTrue);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getStringList('localFolders'), ['file:///keep||授权保留']);

    // 安全快照保存的是导入前的数据，而不是导入后的数据。
    final snapshot = ZipDecoder().decodeBytes(
      File(result.safetyBackupPath).readAsBytesSync(),
    );
    final oldProgress = utf8.decode(
      snapshot.findFile('meta/repos/math/progress.json')!.readBytes()!,
    );
    expect(oldProgress, '{"old":true}');
    final snapshotSettings = jsonDecode(
      utf8.decode(snapshot.findFile('settings.json')!.readBytes()!),
    ) as Map;
    expect(snapshotSettings['themeMode'], 'light');
  });

  test('损坏、非法路径、符号链接与不匹配版本均被拒绝且不改动数据', () async {
    writeMeta('repos', 'math/progress.json', '{"safe":true}');

    Future<void> expectRejected(Uint8List bytes, String fragment) async {
      await expectLater(
        MetaBackup.importBytes(
          docsRoot: docs.path,
          bytes: bytes,
          prefs: await AppPrefs.load(),
          strings: AppStrings.zh,
        ),
        throwsA(
          isA<BackupException>().having(
            (e) => e.message,
            'message',
            contains(fragment),
          ),
        ),
      );
      expect(readMeta('repos'), {'math/progress.json': '{"safe":true}'});
    }

    await expectRejected(Uint8List.fromList([1, 2, 3]), 'ZIP');
    await expectRejected(Uint8List(0), '为空');
    await expectRejected(_validBackup(version: 99), '更新版本');
    await expectRejected(_validBackup(metaFiles: 5), '数量不一致');
    await expectRejected(
      _zip({
        'manifest.json': _manifest(metaFiles: 1),
        'settings.json': '{}',
        'meta/repos/../../escape.json': '{}',
      }),
      '非法路径',
    );
    await expectRejected(
      _zipWithUnixSymlink('meta/repos/link.json', '/etc/passwd'),
      '符号链接',
    );
    await expectRejected(
      _zip({
        'manifest.json': _manifest(format: 'other'),
        'settings.json': '{}',
      }),
      '不是 PullRead 备份',
    );
    await expectRejected(
      _zip({
        'manifest.json': _manifest(metaFiles: 1),
        'settings.json': '{bad json',
        'meta/repos/a.json': '{}',
      }),
      'JSON',
    );

    // 非法路径并没有逃逸到文档目录外。
    expect(File(p.join(docs.path, 'escape.json')).existsSync(), isFalse);
  });

  test('自动备份按周触发并按保留份数轮转', () async {
    writeMeta('repos', 'math/progress.json', '{"page":1}');
    SharedPreferences.setMockInitialValues({'autoBackupEnabled': true});
    final prefs = await AppPrefs.load();
    expect(prefs.autoBackupEnabled, isTrue);

    final firstAt = DateTime.utc(2026, 12, 20, 10);
    final first = await MetaBackup.maybeRunAutoBackup(
      docsRoot: docs.path,
      prefs: prefs,
      now: firstAt,
    );
    expect(first, isNotNull);
    expect(first!.path, contains('auto-20261220-100000-000.zip'));
    expect(MetaBackup.lastAutoBackupAt(docs.path), firstAt);

    // 一周内再次调用不生成新备份。
    final early = await MetaBackup.maybeRunAutoBackup(
      docsRoot: docs.path,
      prefs: prefs,
      now: firstAt.add(const Duration(days: 6, hours: 23)),
    );
    expect(early, isNull);

    // 每周生成，超过 5 份时保留最新 5 份。
    for (var i = 1; i <= 6; i++) {
      final r = await MetaBackup.maybeRunAutoBackup(
        docsRoot: docs.path,
        prefs: prefs,
        now: firstAt.add(Duration(days: 7 * i)),
      );
      expect(r, isNotNull);
    }
    final localDir = Directory(p.join(docs.path, 'backups', 'local'));
    final zips =
        localDir
            .listSync()
            .whereType<File>()
            .map((f) => p.basename(f.path))
            .toList()
          ..sort();
    expect(zips.length, MetaBackup.autoKeep);
    expect(zips.first, contains('20270103-100000'));
    expect(zips.last, contains('20270131-100000'));
    expect(
      MetaBackup.lastAutoBackupAt(docs.path),
      firstAt.add(const Duration(days: 42)),
    );
  });

  test(
    'latestBackupAt reports the newest manual or automatic backup',
    () async {
      expect(MetaBackup.latestBackupAt(docs.path), isNull);

      final exportedAt = DateTime.utc(2026, 12, 20, 10);
      await MetaBackup.exportToFile(docsRoot: docs.path, now: exportedAt);
      expect(MetaBackup.latestBackupAt(docs.path), exportedAt);
      expect(MetaBackup.lastAutoBackupAt(docs.path), isNull);

      SharedPreferences.setMockInitialValues({'autoBackupEnabled': true});
      final prefs = await AppPrefs.load();
      final autoAt = exportedAt.add(const Duration(days: 1));
      final auto = await MetaBackup.maybeRunAutoBackup(
        docsRoot: docs.path,
        prefs: prefs,
        now: autoAt,
      );
      expect(auto, isNotNull);
      expect(MetaBackup.latestBackupAt(docs.path), autoAt);

      final laterExport = autoAt.add(const Duration(hours: 2));
      await MetaBackup.exportToFile(docsRoot: docs.path, now: laterExport);
      expect(MetaBackup.latestBackupAt(docs.path), laterExport);
    },
  );

  test('关闭自动备份开关时不生成文件', () async {
    SharedPreferences.setMockInitialValues({'autoBackupEnabled': false});
    final prefs = await AppPrefs.load();
    final result = await MetaBackup.maybeRunAutoBackup(
      docsRoot: docs.path,
      prefs: prefs,
    );
    expect(result, isNull);
    expect(Directory(p.join(docs.path, 'backups')).existsSync(), isFalse);
  });

  test('手动导出保留最近 2 份并规避同名文件', () async {
    writeMeta('repos', 'math/progress.json', '{"a":1}');
    final now = DateTime.utc(2026, 12, 20, 1);
    final r1 = await MetaBackup.exportToFile(docsRoot: docs.path, now: now);
    final r2 = await MetaBackup.exportToFile(docsRoot: docs.path, now: now);
    final r3 = await MetaBackup.exportToFile(docsRoot: docs.path, now: now);
    expect(r2.fileName, contains('-1.zip'));
    expect(r3.fileName, contains('-2.zip'));
    expect(r1.fileName, 'pullread-backup-20261220-010000-000.zip');

    final dir = Directory(p.join(docs.path, 'backups', 'export'));
    final names =
        dir.listSync().whereType<File>().map((f) => p.basename(f.path)).toList()
          ..sort();
    // 按名称逆序删除：保留 r1 与 -1（字典序上 -2 被淘汰）。
    expect(names.length, MetaBackup.exportKeep);
  });

  test('目标元数据目录为符号链接时整体拒绝导入，首个文件也不写入', () async {
    final outside = Directory(p.join(docs.path, 'outside'))..createSync();
    metaDir('repos').createSync(recursive: true);
    final link = Link(p.join(metaDir('repos').path, 'math'));
    try {
      link.createSync(outside.path);
    } on Object {
      // 某些平台不支持创建符号链接，跳过该场景。
      return;
    }
    final backup = _validBackup(
      meta: {
        'meta/repos/aaa/first.json': '{"new":true}',
        'meta/repos/math/second.json': '{"escape":true}',
      },
    );
    await expectLater(
      MetaBackup.importBytes(
        docsRoot: docs.path,
        bytes: backup,
        prefs: await AppPrefs.load(),
        strings: AppStrings.zh,
      ),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('符号链接'),
        ),
      ),
    );
    // 预检失败发生在写任何文件之前。
    expect(
      File(p.join(metaDir('repos').path, 'aaa', 'first.json')).existsSync(),
      isFalse,
    );
    expect(File(p.join(outside.path, 'second.json')).existsSync(), isFalse);
  });

  test('导出跳过符号链接，不泄露链接目标内容', () async {
    writeMeta('repos', 'math/progress.json', '{"ok":1}');
    final outside = File(p.join(docs.path, 'secret.txt'))
      ..writeAsStringSync('TOP_SECRET');
    final link = Link(p.join(metaDir('repos').path, 'link.txt'));
    try {
      link.createSync(outside.path);
    } on Object {
      // 某些平台不支持创建符号链接，跳过该场景。
      return;
    }

    final result = await MetaBackup.exportToFile(docsRoot: docs.path);
    final archive = ZipDecoder().decodeBytes(
      File(result.path).readAsBytesSync(),
    );
    expect(archive.files.any((f) => f.name.contains('link.txt')), isFalse);
    expect(result.metaFileCount, 1);
  });
}
