import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/commit_history_page.dart';
import 'package:pullread/src/ui/repo_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Future<String> _initRepo(Directory repo) async {
  repo.createSync(recursive: true);
  await _git(['init', '-b', 'main'], repo);
  await _git(['config', 'user.email', 'author@example.com'], repo);
  await _git(['config', 'user.name', 'Tester'], repo);
  return repo.path;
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

void _write(Directory repo, String path, String content) {
  final file = File('${repo.path}${Platform.pathSeparator}$path');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

Widget _enApp(Widget home) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppStrings.supportedLocales,
  localizationsDelegates: AppStrings.localizationsDelegates,
  home: home,
);

Widget _zhApp(Widget home) => MaterialApp(
  locale: const Locale('zh', 'CN'),
  supportedLocales: AppStrings.supportedLocales,
  localizationsDelegates: AppStrings.localizationsDelegates,
  home: home,
);

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 400,
}) async {
  for (var i = 0; i < tries; i++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    root = Directory.systemTemp.createTempSync('commit-history-ui-');
    repo = Directory('${root.path}${Platform.pathSeparator}repo');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 文件句柄可能短暂占用
    }
  });

  testWidgets('browses commit list, detail, and file diff', (tester) async {
    late String shortSha;
    await tester.runAsync(() async {
      await _initRepo(repo);
      _write(repo, 'note.md', 'hello\n');
      await _commit(repo, 'Initial commit', date: '2026-01-01T10:00:00Z');
      _write(repo, 'note.md', 'hello\nworld\n');
      await _commit(
        repo,
        'Add world',
        body: 'Explain the change',
        date: '2026-01-02T10:00:00Z',
      );
      final headSha = (await Process.run('git', [
        'rev-parse',
        'HEAD',
      ], workingDirectory: repo.path)).stdout.toString().trim();
      shortSha = headSha.substring(0, 7);
    });

    await tester.pumpWidget(_enApp(CommitHistoryPage(repoRoot: repo.path)));
    await _waitFor(tester, () => find.text('Add world').evaluate().isNotEmpty);

    expect(find.text('Commits'), findsOneWidget);
    expect(find.text('main'), findsOneWidget);
    expect(find.text('Add world'), findsOneWidget);
    expect(find.text('Initial commit'), findsOneWidget);
    expect(find.textContaining('Tester ·'), findsWidgets);
    expect(find.text(shortSha), findsOneWidget);

    await tester.tap(find.text('Add world'));
    await tester.pump();
    await _waitFor(
      tester,
      () => find.text('Files changed: 1').evaluate().isNotEmpty,
    );
    expect(find.text('Commit details'), findsOneWidget);
    expect(find.text('Add world'), findsWidgets);
    expect(find.text('Explain the change'), findsOneWidget);
    expect(find.text('author@example.com'), findsOneWidget);
    expect(find.text('note.md'), findsOneWidget);
    expect(find.text('+1'), findsWidgets);

    await tester.tap(find.text('note.md'));
    await tester.pumpAndSettle();
    expect(find.text('note.md'), findsWidgets);
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('world'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
  });

  testWidgets('empty repository shows empty state', (tester) async {
    await tester.runAsync(() => _initRepo(repo));
    await tester.pumpWidget(_enApp(CommitHistoryPage(repoRoot: repo.path)));
    await _waitFor(
      tester,
      () => find.text('No commits yet').evaluate().isNotEmpty,
    );
    expect(find.text('No commits yet'), findsOneWidget);
  });

  testWidgets('non-git folder shows error with retry', (tester) async {
    repo.createSync(recursive: true);
    await tester.pumpWidget(_enApp(CommitHistoryPage(repoRoot: repo.path)));
    await _waitFor(
      tester,
      () => find.text('Could not load commit history').evaluate().isNotEmpty,
    );
    expect(find.text('Could not load commit history'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await _waitFor(
      tester,
      () => find.text('Could not load commit history').evaluate().isNotEmpty,
    );
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('repo page more menu opens commit history', (tester) async {
    await tester.runAsync(() async {
      await _initRepo(repo);
      _write(repo, 'note.md', '# Note\n');
      await _commit(repo, 'Repo initial commit');
    });

    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('提交历史'), findsOneWidget);

    await tester.tap(find.text('提交历史'));
    await tester.pump();
    await _waitFor(
      tester,
      () => find.text('Repo initial commit').evaluate().isNotEmpty,
    );
    expect(find.text('提交'), findsOneWidget);
    expect(find.text('Repo initial commit'), findsOneWidget);
  });

  testWidgets('local mirror hides commit history menu item', (tester) async {
    repo.createSync(recursive: true);
    _write(repo, '.pullread_local', '1');
    _write(repo, 'note.md', '# Note\n');

    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('提交历史'), findsNothing);
  });
}
