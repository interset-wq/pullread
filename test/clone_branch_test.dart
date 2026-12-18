import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/sync_service.dart';

/// 克隆前选择分支：列出远端分支（本地 bare 仓库，不访问网络）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late Directory work;
  late String remotePath;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('clone-branch');
    work = Directory('${temp.path}${Platform.pathSeparator}work')..createSync();
    remotePath = '${temp.path}${Platform.pathSeparator}remote.git';
    await _git(['init', '-b', 'main'], work);
    await _git(['config', 'user.email', 't@example.com'], work);
    await _git(['config', 'user.name', 'tester'], work);
    File('${work.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('# n');
    await _git(['add', '.'], work);
    await _git(['commit', '-m', 'first'], work);
    await _git(['branch', 'feature'], work);
    await _git(['branch', 'Zeta'], work);
    await _git(['init', '--bare', remotePath], temp);
    await _git(['remote', 'add', 'origin', remotePath], work);
    await _git(['push', '--all', 'origin'], work);
    await _git([
      'symbolic-ref',
      'HEAD',
      'refs/heads/main',
    ], Directory(remotePath));
  });

  tearDown(() {
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄未释放时忽略
    }
  });

  test('lists remote branches sorted and without HEAD', () async {
    final branches = await GitSyncService().listRemoteBranches(url: remotePath);
    expect(branches, isNot(contains('HEAD')));
    expect(branches.toSet(), {'main', 'feature', 'Zeta'});
    // 大小写不敏感升序：feature < main < Zeta
    expect(branches, ['feature', 'main', 'Zeta']);
  });

  test('rejects blank or unreachable remote urls with SyncException', () async {
    await expectLater(
      GitSyncService().listRemoteBranches(url: '  '),
      throwsA(isA<SyncException>()),
    );
    await expectLater(
      GitSyncService().listRemoteBranches(
        url: '${temp.path}${Platform.pathSeparator}missing.git',
      ),
      throwsA(isA<SyncException>()),
    );
  });
}

Future<void> _git(List<String> args, Directory cwd) async {
  final result = await Process.run(
    'git',
    args,
    workingDirectory: cwd.path,
    stdoutEncoding: const SystemEncoding(),
    stderrEncoding: const SystemEncoding(),
  );
  if (result.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${result.stderr}');
  }
}
