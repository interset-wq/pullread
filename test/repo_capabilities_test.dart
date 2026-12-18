import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/repo_capabilities.dart';

/// 仓库能力检测：.gitmodules 子模块未初始化与 Git LFS 使用提示。
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('repo-capabilities-');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  test('parseGitmodules reads quoted entries, comments and CRLF', () {
    final entries = parseGitmodules(
      '# 注释\r\n'
      '[submodule "libs/a"]\r\n'
      '    path = "libs/a" # 行内注释\r\n'
      '    url = https://example.com/a.git\r\n'
      '\r\n'
      '[submodule "tools/b"]\r\n'
      '    path = tools/b\r\n'
      '    branch = dev\r\n'
      '[other "ignored"]\r\n'
      '    path = nope\r\n'
      '[submodule "missing-path"]\r\n'
      '    url = https://example.com/c.git\r\n',
    );
    expect(entries.length, 2);
    expect(entries[0].name, 'libs/a');
    expect(entries[0].path, 'libs/a');
    expect(entries[0].url, 'https://example.com/a.git');
    expect(entries[1].name, 'tools/b');
    expect(entries[1].path, 'tools/b');
    expect(entries[1].url, isNull);
  });

  test('usesGitLfs matches filter=lfs attribute lines only', () {
    expect(usesGitLfs('*.bin filter=lfs diff=lfs merge=lfs -text\n'), isTrue);
    expect(usesGitLfs('*.md text=auto\n*.psd -text\n'), isFalse);
    expect(usesGitLfs('# *.psd filter=lfs\n'), isFalse);
    expect(usesGitLfs('*.mp4 diff=lfs merge=lfs\n'), isFalse);
    expect(usesGitLfs('*.zip  filter = lfs \n'), isTrue);
  });

  test('detect reports absent and empty submodules plus LFS usage', () {
    File('${root.path}${Platform.pathSeparator}.gitmodules').writeAsStringSync(
      '[submodule "missing"]\n'
      '    path = libs/missing\n'
      '    url = https://example.com/missing.git\n'
      '[submodule "empty"]\n'
      '    path = libs/empty\n'
      '    url = https://example.com/empty.git\n'
      '[submodule "present"]\n'
      '    path = libs/present\n'
      '    url = https://example.com/present.git\n',
    );
    Directory(
      '${root.path}${Platform.pathSeparator}libs'
      '${Platform.pathSeparator}empty',
    ).createSync(recursive: true);
    final present = Directory(
      '${root.path}${Platform.pathSeparator}libs'
      '${Platform.pathSeparator}present',
    )..createSync(recursive: true);
    File('${present.path}${Platform.pathSeparator}readme.md')
        .writeAsStringSync('# sub');
    File('${root.path}${Platform.pathSeparator}.gitattributes')
        .writeAsStringSync('*.png filter=lfs diff=lfs merge=lfs -text\n');

    final caps = RepoCapabilities.detect(root.path);
    expect(caps.submodules.length, 3);
    expect(caps.uninitializedSubmodules, ['libs/missing', 'libs/empty']);
    expect(caps.usesLfs, isTrue);
    expect(caps.hasNotices, isTrue);
  });

  test('detect returns empty hints for plain repository', () {
    File('${root.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('# note');
    final caps = RepoCapabilities.detect(root.path);
    expect(caps.submodules, isEmpty);
    expect(caps.uninitializedSubmodules, isEmpty);
    expect(caps.usesLfs, isFalse);
    expect(caps.hasNotices, isFalse);
  });
}
