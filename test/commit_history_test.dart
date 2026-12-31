import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/commit_history.dart';

Future<void> _git(
  List<String> args,
  Directory cwd, {
  Map<String, String>? environment,
}) async {
  final result = await Process.run(
    'git',
    args,
    workingDirectory: cwd.path,
    environment: environment,
    includeParentEnvironment: true,
  );
  if (result.exitCode != 0) {
    fail('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

Future<void> _initRepo(Directory repo) async {
  repo.createSync(recursive: true);
  await _git(['init', '-b', 'main'], repo);
  await _git(['config', 'user.email', 'author@example.com'], repo);
  await _git(['config', 'user.name', 'Tester'], repo);
}

Future<void> _commit(
  Directory repo,
  String message, {
  String? body,
  String date = '2026-01-01T10:00:00Z',
}) async {
  await _git(['add', '-A'], repo);
  final args = ['commit', '-m', message];
  if (body != null) args.addAll(['-m', body]);
  await _git(
    args,
    repo,
    environment: {'GIT_AUTHOR_DATE': date, 'GIT_COMMITTER_DATE': date},
  );
}

void _write(Directory repo, String path, List<int> bytes) {
  final file = File('${repo.path}${Platform.pathSeparator}$path');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repo;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('commit-history-');
    repo = Directory('${root.path}${Platform.pathSeparator}repo');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 文件句柄可能短暂占用
    }
  });

  test('empty repository returns no commits', () async {
    await _initRepo(repo);
    final slice = CommitHistoryReader.readCommits(repo.path);
    expect(slice.commits, isEmpty);
    expect(slice.hasMore, isFalse);
    expect(slice.currentBranch, isNull);
  });

  test('reads commits newest first, paginates, and reports branch', () async {
    await _initRepo(repo);
    _write(repo, 'note.md', '# One\n'.codeUnits);
    await _commit(repo, 'First commit', date: '2026-01-01T10:00:00Z');
    _write(repo, 'note.md', '# One\nupdated\n'.codeUnits);
    await _commit(repo, 'Second commit', date: '2026-01-02T10:00:00Z');
    _write(repo, 'third.md', 'three\n'.codeUnits);
    await _commit(repo, 'Third commit', date: '2026-01-03T10:00:00Z');

    final page = CommitHistoryReader.readCommits(repo.path, limit: 2);
    expect(page.currentBranch, 'main');
    expect(page.commits.map((c) => c.summary), [
      'Third commit',
      'Second commit',
    ]);
    expect(page.hasMore, isTrue);
    expect(page.commits.first.authorName, 'Tester');
    expect(page.commits.first.authorEmail, 'author@example.com');
    expect(page.commits.first.shortSha, hasLength(7));
    expect(page.commits.first.time.toUtc().year, 2026);
    expect(page.commits.first.time.toUtc().month, 1);
    expect(page.commits.first.time.toUtc().day, 3);
    expect(page.commits.first.parentCount, 1);

    final second = CommitHistoryReader.readCommits(
      repo.path,
      limit: 2,
      skip: 2,
    );
    expect(second.commits.map((c) => c.summary), ['First commit']);
    expect(second.commits.single.parentCount, 0);
    expect(second.hasMore, isFalse);

    await _git(['checkout', '--detach', 'HEAD'], repo);
    final detached = CommitHistoryReader.readCommits(repo.path, limit: 1);
    expect(detached.currentBranch, isNull);
    expect(detached.commits, hasLength(1));
  });

  test('commit detail reports metadata, statuses and diffs', () async {
    await _initRepo(repo);
    _write(repo, 'note.md', '# One\nline\n'.codeUnits);
    await _commit(
      repo,
      'Initial import',
      body: 'Root commit body',
      date: '2026-01-01T10:00:00Z',
    );
    _write(repo, 'note.md', '# One\nline changed\n'.codeUnits);
    _write(repo, 'added.txt', 'added\n'.codeUnits);
    await _commit(repo, 'Modify and add', date: '2026-01-02T10:00:00Z');
    await _git(['rm', 'added.txt'], repo);
    await _commit(repo, 'Delete file', date: '2026-01-03T10:00:00Z');
    await _git(['mv', 'note.md', 'guide.md'], repo);
    await _commit(repo, 'Rename file', date: '2026-01-04T10:00:00Z');
    _write(repo, 'blob.bin', [0, 1, 2, 3, 0, 255, 65]);
    await _commit(repo, 'Add binary', date: '2026-01-05T10:00:00Z');

    final slice = CommitHistoryReader.readCommits(repo.path, limit: 10);
    final bySummary = {for (final c in slice.commits) c.summary: c};

    final rootDetail = CommitHistoryReader.readCommitDetail(
      repo.path,
      bySummary['Initial import']!.sha,
    );
    expect(rootDetail.summary, 'Initial import');
    expect(rootDetail.body, 'Root commit body');
    expect(rootDetail.authorName, 'Tester');
    expect(rootDetail.authorEmail, 'author@example.com');
    expect(rootDetail.parents, isEmpty);
    expect(rootDetail.isMerge, isFalse);
    expect(rootDetail.totalFiles, 1);
    expect(rootDetail.files.single.status, CommitFileStatus.added);
    expect(rootDetail.files.single.path, 'note.md');
    expect(rootDetail.files.single.additions, 2);
    expect(rootDetail.files.single.diff, contains('+# One'));
    expect(rootDetail.files.single.diffTruncated, isFalse);

    final modifyDetail = CommitHistoryReader.readCommitDetail(
      repo.path,
      bySummary['Modify and add']!.sha,
    );
    expect(modifyDetail.totalFiles, 2);
    final modified = modifyDetail.files.firstWhere((f) => f.path == 'note.md');
    final added = modifyDetail.files.firstWhere((f) => f.path == 'added.txt');
    expect(modified.status, CommitFileStatus.modified);
    expect(modified.additions, 1);
    expect(modified.deletions, 1);
    expect(modified.diff, contains('+line changed'));
    expect(modified.diff, contains('-line'));
    expect(added.status, CommitFileStatus.added);
    expect(added.diff, contains('+added'));
    expect(modifyDetail.additions, 2);
    expect(modifyDetail.deletions, 1);

    final deleteDetail = CommitHistoryReader.readCommitDetail(
      repo.path,
      bySummary['Delete file']!.sha,
    );
    expect(deleteDetail.files.single.status, CommitFileStatus.deleted);
    expect(deleteDetail.files.single.path, 'added.txt');
    expect(deleteDetail.files.single.deletions, 1);

    final renameDetail = CommitHistoryReader.readCommitDetail(
      repo.path,
      bySummary['Rename file']!.sha,
    );
    final renamed = renameDetail.files.single;
    expect(renamed.status, CommitFileStatus.renamed);
    expect(renamed.path, 'guide.md');
    expect(renamed.oldPath, 'note.md');

    final binaryDetail = CommitHistoryReader.readCommitDetail(
      repo.path,
      bySummary['Add binary']!.sha,
    );
    final binary = binaryDetail.files.single;
    expect(binary.path, 'blob.bin');
    expect(binary.binary, isTrue);
    expect(binary.diff, isEmpty);
    expect(binary.hasDiff, isFalse);
  });

  test(
    'merge commit lists parents and diffs against the first parent',
    () async {
      await _initRepo(repo);
      _write(repo, 'base.md', 'base\n'.codeUnits);
      await _commit(repo, 'Base', date: '2026-01-01T10:00:00Z');
      await _git(['checkout', '-b', 'feature'], repo);
      _write(repo, 'feature.md', 'feature\n'.codeUnits);
      await _commit(repo, 'Feature work', date: '2026-01-02T10:00:00Z');
      await _git(['checkout', 'main'], repo);
      _write(repo, 'main.md', 'main\n'.codeUnits);
      await _commit(repo, 'Main work', date: '2026-01-03T10:00:00Z');
      await _git(
        ['merge', '--no-ff', 'feature', '-m', 'Merge feature'],
        repo,
        environment: {
          'GIT_AUTHOR_DATE': '2026-01-04T10:00:00Z',
          'GIT_COMMITTER_DATE': '2026-01-04T10:00:00Z',
        },
      );

      final slice = CommitHistoryReader.readCommits(repo.path, limit: 10);
      final merge = slice.commits.firstWhere((c) => c.isMerge);
      expect(merge.parentCount, 2);
      expect(merge.summary, 'Merge feature');

      final detail = CommitHistoryReader.readCommitDetail(repo.path, merge.sha);
      expect(detail.isMerge, isTrue);
      expect(detail.parents, hasLength(2));
      expect(detail.files.map((f) => f.path), contains('feature.md'));
      expect(detail.files.map((f) => f.path), isNot(contains('main.md')));
    },
  );

  test('isolate helpers load history and detail', () async {
    await _initRepo(repo);
    _write(repo, 'a.md', 'a\n'.codeUnits);
    await _commit(repo, 'Only commit');

    final slice = await loadCommitHistory(repo.path);
    expect(slice.commits.single.summary, 'Only commit');
    final detail = await loadCommitDetail(repo.path, slice.commits.single.sha);
    expect(detail.files.single.path, 'a.md');
  });

  test('invalid commit sha throws', () async {
    await _initRepo(repo);
    _write(repo, 'a.md', 'a\n'.codeUnits);
    await _commit(repo, 'Only commit');
    expect(
      () => CommitHistoryReader.readCommitDetail(repo.path, 'not-a-sha'),
      throwsA(anything),
    );
  });
}
