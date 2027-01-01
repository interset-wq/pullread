import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/main.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/notes/note_index.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/home_feed.dart';
import 'package:pullread/src/ui/settings/repo_settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 首页改版验收：区块顺序、互斥切换、去重/截断、平板横屏少内容态。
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  late Directory reposRoot;
  late Directory repo;
  late Directory localMirror;

  const continueFile = '02-组件与生命周期.md';

  void writeFile(Directory root, String relativePath) {
    final file = File(
      '${root.path}${Platform.pathSeparator}'
      '${relativePath.replaceAll('/', Platform.pathSeparator)}',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('# $relativePath\n\n正文内容。');
  }

  void writeJson(File file, Map<String, Object?> data) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(data));
  }

  setUp(() {
    docs = Directory.systemTemp.createTempSync('home-redesign-');
    reposRoot = Directory('${docs.path}${Platform.pathSeparator}repos')
      ..createSync(recursive: true);
    repo = Directory('${reposRoot.path}${Platform.pathSeparator}math')
      ..createSync(recursive: true);
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    localMirror = Directory(
      '${docs.path}${Platform.pathSeparator}local'
      '${Platform.pathSeparator}本地笔记',
    )..createSync(recursive: true);
    File('${localMirror.path}${Platform.pathSeparator}.pullread_local')
        .writeAsStringSync('');

    final files = <String>[
      continueFile,
      for (var i = 1; i <= 8; i++) '${i.toString().padLeft(2, '0')}-笔记$i.md',
    ];
    for (final name in files) {
      writeFile(repo, name);
    }

    final now = DateTime(2026, 11, 10, 9);
    final recents = <String>[
      'math\t$continueFile\t${now.toIso8601String()}',
      for (var i = 1; i <= 8; i++)
        'math\t${i.toString().padLeft(2, '0')}-笔记$i.md\t'
            '${now.subtract(Duration(hours: i)).toIso8601String()}',
    ];
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}recents.json',
      ),
      {'recents': recents},
    );
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}math.json',
      ),
      {
        'url': 'https://atomgit.com/interset/math.git',
        'pinned': true,
        'syncedAt': now.toIso8601String(),
        'lastOpened': continueFile,
        'progress': {
          continueFile: {'f': 0.5, 'h': 2},
        },
      },
    );

    SharedPreferences.setMockInitialValues({
      'localFolders': ['file:///tmp/local||本地笔记'],
    });
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    GitCredentialStore.setBackendForTest(MemoryCredentialBackend());
  });

  tearDown(() {
    GitCredentialStore.setBackendForTest(null);
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // 忽略 Windows 句柄占用
    }
  });

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(const ReaderApp());
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('手机：区块顺序、去重截断、仓库/本地互斥', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpHome(tester);

    // 首页只保留继续阅读与切换器；最近阅读已移入设置 tab。
    final continueY = tester.getTopLeft(find.textContaining('继续阅读').first).dy;
    final tabsY = tester.getTopLeft(find.text('仓库 · 1')).dy;
    expect(continueY, lessThan(tabsY));
    expect(find.text(continueFile), findsOneWidget);
    expect(find.text('最近阅读'), findsNothing);
    expect(find.byType(HomeRecentRow), findsNothing);

    // 仓库 Tab 只显示仓库，本地文件夹不出现；FAB 是仓库专用入口。
    expect(find.text('math'), findsOneWidget);
    expect(find.text('本地笔记'), findsNothing);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    // 置顶只在标题旁出现一次，行内没有垃圾桶/图钉按钮常驻。
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    // 手机宽度使用底部导航栏。
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    // 切到本地 Tab：仓库卡消失，出现虚线添加入口，FAB 隐藏。
    await tester.tap(find.text('本地文件夹 · 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('本地笔记'), findsOneWidget);
    expect(find.text('math'), findsNothing);
    expect(find.text('添加本地文件夹'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('平板横屏：双栏 + 单仓库热门目录', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final indexed = <NoteFile>[
      for (var i = 1; i <= 3; i++)
        NoteFile(
          relativePath: '01-入门/0$i-intro.md',
          absolutePath:
              '${repo.path}${Platform.pathSeparator}01-入门'
              '${Platform.pathSeparator}0$i-intro.md',
          modified: DateTime(2026, 11, i),
          sizeBytes: 100,
        ),
      for (var i = 1; i <= 2; i++)
        NoteFile(
          relativePath: '02-进阶/0$i-advanced.md',
          absolutePath:
              '${repo.path}${Platform.pathSeparator}02-进阶'
              '${Platform.pathSeparator}0$i-advanced.md',
          modified: DateTime(2026, 11, i),
          sizeBytes: 100,
        ),
    ];
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}index'
        '${Platform.pathSeparator}math.json',
      ),
      jsonDecode(NoteIndexCache.encode(indexed)) as Map<String, dynamic>,
    );

    await pumpHome(tester);

    // 横屏使用自绘左栏头部，不再有整宽的 AppBar。
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('最近阅读'), findsNothing);
    expect(find.byType(HomeRecentRow), findsNothing);
    expect(find.text('仓库内热门目录'), findsOneWidget);
    expect(find.text('01-入门'), findsOneWidget);
    expect(find.text('02-进阶'), findsOneWidget);
    // 单仓库是大卡 + 热门目录 + 轻引导卡，右栏不空。
    expect(find.byType(HomeRepoCard), findsOneWidget);
    expect(find.textContaining('添加一个仓库'), findsWidgets);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    // 宽屏使用侧边导航栏替代底部导航栏。
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('平板竖屏：使用侧边导航栏，内容单栏居中', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpHome(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    // 竖屏平板仍使用 AppBar + 单栏内容。
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testWidgets('clone dialog only edits address and branch', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('clone-branch-field')), findsOneWidget);
    expect(find.byTooltip('Choose remote branch'), findsOneWidget);
    for (final key in [
      'clone-ssh-key-field',
      'clone-ssh-passphrase-field',
      'clone-ssh-import-button',
      'clone-private-toggle',
      'clone-username-field',
      'clone-token-field',
      'clone-remember-toggle',
    ]) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      findsNWidgets(2),
    );

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), 'https://example.com/owner/notes.git');
    await tester.enterText(fields.at(1), 'bad name');
    await tester.tap(find.widgetWithText(FilledButton, 'Clone'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Invalid branch name'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('clone dialog uses the saved GitHub key with built-in 443', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    const sampleKey = '''
-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
QyNTUxOQAAACBfakekeymaterialfakekeymaterialfakekeymaterialfake
-----END OPENSSH PRIVATE KEY-----
''';
    await GitCredentialStore.remember(
      GitCredential.ssh(
        host: 'ssh.github.com',
        port: 443,
        username: 'git',
        privateKey: sampleKey,
      ),
      persist: true,
    );
    await pumpHome(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.first, 'git@github.com:owner/notes.git');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('clone-ssh-key-field')), findsNothing);
    expect(find.byKey(const ValueKey('clone-private-toggle')), findsNothing);
    expect(
      find.textContaining('Using saved SSH key: git@ssh.github.com:443'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('clone-open-settings')), findsNothing);
  });

  testWidgets('clone dialog shows saved HTTPS credential status', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await GitCredentialStore.remember(
      const GitCredential(
        host: 'github.com',
        username: 'x-access-token',
        secret: 'token',
      ),
      persist: true,
    );
    await pumpHome(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.first, 'https://github.com/owner/notes.git');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Using saved credential: x-access-token@github.com'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('clone-token-field')), findsNothing);
  });

  testWidgets('clone dialog reports a missing SSH key and opens settings', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await pumpHome(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.first, 'git@gitlab.com:owner/notes.git');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No saved SSH key for gitlab.com'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('clone-open-settings')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('clone-open-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(RepoSettingsPage), findsOneWidget);
  });
}
