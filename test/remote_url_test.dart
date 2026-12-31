import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/repo_auth.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/git/sync_service.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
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

Future<void> _initRepo(Directory repo) async {
  repo.createSync(recursive: true);
  await _git(['init', '-b', 'main'], repo);
  await _git(['config', 'user.email', 'author@example.com'], repo);
  await _git(['config', 'user.name', 'Tester'], repo);
  File('${repo.path}${Platform.pathSeparator}note.md')
      .writeAsStringSync('# Note\n');
  await _git(['add', '-A'], repo);
  await _git(['commit', '-m', 'Initial commit'], repo);
}

Future<String> _originUrl(Directory repo) async {
  final result = await Process.run(
    'git',
    ['remote', 'get-url', 'origin'],
    workingDirectory: repo.path,
    includeParentEnvironment: true,
  );
  if (result.exitCode != 0) return '';
  return result.stdout.toString().trim();
}

Widget _enApp(Widget home) => MaterialApp(
  locale: const Locale('en'),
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

  group('remote URL storage', () {
    late Directory root;
    late Directory repo;

    setUp(() {
      root = Directory.systemTemp.createTempSync('remote-url-test-');
      repo = Directory('${root.path}${Platform.pathSeparator}repo');
    });

    tearDown(() {
      try {
        if (root.existsSync()) root.deleteSync(recursive: true);
      } on Object {
        // Windows 文件句柄可能短暂占用
      }
    });

    test('reads, updates and normalizes the origin URL', () async {
      await _initRepo(repo);
      await _git([
        'remote',
        'add',
        'origin',
        'https://github.com/owner/repo.git',
      ], repo);
      RepoMeta.writeClone(
        repo.path,
        url: 'https://github.com/owner/repo.git',
        branch: 'main',
      );

      expect(
        GitSyncService.readRemoteUrl(repo.path),
        'https://github.com/owner/repo.git',
      );

      const mirror = 'https://mirror.example.com/owner/repo.git';
      GitSyncService.setRemoteUrl(repoDir: repo, url: '  $mirror  ');
      expect(GitSyncService.readRemoteUrl(repo.path), mirror);
      expect(await _originUrl(repo), mirror);

      // SCP-style SSH input is stored normalized for libgit2.
      GitSyncService.setRemoteUrl(
        repoDir: repo,
        url: 'git@github.com:owner/repo.git',
      );
      expect(
        GitSyncService.readRemoteUrl(repo.path),
        'ssh://git@github.com/owner/repo.git',
      );

      RepoMeta.setUrl(repo.path, mirror);
      final meta = RepoMeta.read(repo.path);
      expect(meta?.url, mirror);
      expect(meta?.source, 'mirror.example.com/owner/repo');
    });

    test('creates origin when a repository has no remotes', () async {
      await _initRepo(repo);
      expect(GitSyncService.readRemoteUrl(repo.path), '');

      GitSyncService.setRemoteUrl(
        repoDir: repo,
        url: 'https://mirror.example.com/owner/repo.git',
      );
      expect(
        GitSyncService.readRemoteUrl(repo.path),
        'https://mirror.example.com/owner/repo.git',
      );
      expect(GitSyncService.readRemoteUrl(root.path), '');
    });

    test('rejects empty URLs and ignores credentials from another host', () {
      expect(
        () => GitSyncService.setRemoteUrl(repoDir: repo, url: '   '),
        throwsArgumentError,
      );
      const githubCredential = GitCredential(
        host: 'github.com',
        username: 'x-access-token',
        secret: 'token',
      );
      expect(
        credentialMatchesUrl(
          githubCredential,
          'https://github.com/owner/repo.git',
        ),
        isTrue,
      );
      expect(
        credentialMatchesUrl(
          githubCredential,
          'https://mirror.example.com/owner/repo.git',
        ),
        isFalse,
      );
      expect(
        credentialMatchesUrl(githubCredential, 'git@github.com:owner/repo.git'),
        isTrue,
      );
    });
  });

  group('remote URL dialog', () {
    late Directory root;
    late Directory repo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AppPrefs.resetForTest();
      root = Directory.systemTemp.createTempSync('remote-url-ui-');
      repo = Directory('${root.path}${Platform.pathSeparator}repo');
    });

    tearDown(() {
      try {
        if (root.existsSync()) root.deleteSync(recursive: true);
      } on Object {
        // Windows 文件句柄可能短暂占用
      }
    });

    testWidgets('repo page shows, validates and updates the origin URL', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await _initRepo(repo);
        await _git([
          'remote',
          'add',
          'origin',
          'https://github.com/owner/repo.git',
        ], repo);
        RepoMeta.writeClone(
          repo.path,
          url: 'https://github.com/owner/repo.git',
          branch: 'main',
        );
      });

      await tester.pumpWidget(_enApp(RepoPage(repoDir: repo)));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Remote address'), findsOneWidget);

      await tester.tap(find.text('Remote address'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Origin URL'), findsOneWidget);
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(field).controller?.text,
        'https://github.com/owner/repo.git',
      );

      await tester.enterText(field, 'not a repository url');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      expect(
        find.text('Enter a valid http(s) or SSH repository URL.'),
        findsOneWidget,
      );
      expect(
        await tester.runAsync(() => _originUrl(repo)),
        'https://github.com/owner/repo.git',
      );

      const mirror = 'https://mirror.example.com/owner/repo.git';
      await tester.enterText(field, mirror);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await _waitFor(
        tester,
        () => find.text('Remote address updated').evaluate().isNotEmpty,
      );
      expect(await tester.runAsync(() => _originUrl(repo)), mirror);
      expect(GitSyncService.readRemoteUrl(repo.path), mirror);
      expect(RepoMeta.read(repo.path)?.url, mirror);
    });

    testWidgets('local mirror hides the remote address menu item', (
      tester,
    ) async {
      repo.createSync(recursive: true);
      File('${repo.path}${Platform.pathSeparator}.pullread_local')
          .writeAsStringSync('1');
      File('${repo.path}${Platform.pathSeparator}note.md')
          .writeAsStringSync('# Note\n');

      await tester.pumpWidget(_enApp(RepoPage(repoDir: repo)));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Remote address'), findsNothing);
    });
  });
}
