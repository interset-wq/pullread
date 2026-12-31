import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/share/file_share.dart';
import 'package:pullread/src/ui/markdown_editor.dart';
import 'package:pullread/src/ui/repo_page.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 把 path_provider 指向测试自己的临时目录，让镜像目录落在可清理的 temp 下。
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

/// 本地文件夹镜像页：新建笔记（镜像 + 原文件夹）与长按重命名。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory docs;
  late Directory source;
  late Directory mirror;

  setUp(() {
    root = Directory.systemTemp.createTempSync('local-notes-ui-');
    docs = Directory('${root.path}${Platform.pathSeparator}docs')
      ..createSync(recursive: true);
    source = Directory('${root.path}${Platform.pathSeparator}source')
      ..createSync(recursive: true);
    mirror = Directory(
      '${docs.path}${Platform.pathSeparator}local'
      '${Platform.pathSeparator}notes',
    )..createSync(recursive: true);
    File('${mirror.path}${Platform.pathSeparator}.pullread_local')
        .writeAsStringSync('1');
    File('${mirror.path}${Platform.pathSeparator}old.md')
        .writeAsStringSync('# 旧标题\n\n正文');
    File('${source.path}${Platform.pathSeparator}old.md')
        .writeAsStringSync('# 旧标题\n\n正文');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    SharedPreferences.setMockInitialValues({
      'localFolders': ['${source.path}||notes'],
    });
  });

  tearDown(() {
    FileShare.setInvokerForTest(null);
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  Future<void> pumpRepo(WidgetTester tester, Directory repo) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: RepoPage(repoDir: repo),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
  }

  /// 轮询等待真实 IO/后台扫描落定（pumpAndSettle 会被页面进度动画卡住）。
  Future<void> waitFor(
    WidgetTester tester,
    bool Function() condition, {
    int tries = 300,
  }) async {
    for (var i = 0; i < tries; i++) {
      if (condition()) return;
      // 包内镜像操作有多次真实异步文件 IO，每次 runAsync 只推进若干
      // 微任务；缩短间隔并放宽次数，避免测试提前超时。
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('more menu creates a note in both mirror and source', (
    tester,
  ) async {
    await pumpRepo(tester, mirror);
    expect(find.text('old.md'), findsWidgets);

    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('新建笔记'), findsOneWidget);
    await tester.tap(find.text('新建笔记'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogField, '新笔记');
    await tester.tap(find.widgetWithText(FilledButton, '创建'));
    await waitFor(
      tester,
      () => find.byType(MarkdownEditorPage).evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      File('${mirror.path}${Platform.pathSeparator}新笔记.md').readAsStringSync(),
      '# 新笔记\n\n',
    );
    expect(
      File('${source.path}${Platform.pathSeparator}新笔记.md').readAsStringSync(),
      '# 新笔记\n\n',
    );
    expect(find.byType(MarkdownEditorPage), findsOneWidget);
  });

  testWidgets('new note dialog rejects invalid names', (tester) async {
    await pumpRepo(tester, mirror);
    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('新建笔记'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogField, 'bad/name');
    await tester.tap(find.widgetWithText(FilledButton, '创建'));
    await tester.pump();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('请输入有效的文件名'), findsOneWidget);
  });

  testWidgets('long press renames a local note in mirror and source', (
    tester,
  ) async {
    await pumpRepo(tester, mirror);

    await tester.longPress(find.text('old.md').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('分享文件'), findsOneWidget);
    expect(find.text('重命名笔记'), findsOneWidget);
    await tester.tap(find.text('重命名笔记'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('重命名笔记'), findsOneWidget);
    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogField, '新名字');
    await tester.tap(find.widgetWithText(FilledButton, '重命名'));
    await waitFor(
      tester,
      () =>
          File('${mirror.path}${Platform.pathSeparator}新名字.md').existsSync() &&
          File('${source.path}${Platform.pathSeparator}新名字.md').existsSync(),
    );
    await tester.pump();

    expect(
      File('${mirror.path}${Platform.pathSeparator}old.md').existsSync(),
      isFalse,
    );
    expect(
      File('${mirror.path}${Platform.pathSeparator}新名字.md').readAsStringSync(),
      '# 旧标题\n\n正文',
    );
    expect(
      File('${source.path}${Platform.pathSeparator}old.md').existsSync(),
      isFalse,
    );
    expect(
      File('${source.path}${Platform.pathSeparator}新名字.md').readAsStringSync(),
      '# 旧标题\n\n正文',
    );
    await waitFor(
      tester,
      () => find.textContaining('已重命名为 新名字.md').evaluate().isNotEmpty,
    );
    await tester.pump();
    expect(find.textContaining('已重命名为 新名字.md'), findsWidgets);
  });

  testWidgets('plain folder has no local-note actions', (tester) async {
    final plain = Directory('${root.path}${Platform.pathSeparator}plain')
      ..createSync(recursive: true);
    File('${plain.path}${Platform.pathSeparator}readme.md')
        .writeAsStringSync('# readme\n');
    await pumpRepo(tester, plain);

    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('新建笔记'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.longPress(find.text('readme.md').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('分享文件'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('long press shares a file from the repository page', (
    tester,
  ) async {
    ShareParams? captured;
    FileShare.setInvokerForTest((params) async {
      captured = params;
      return const ShareResult('ok', ShareResultStatus.success);
    });
    await pumpRepo(tester, mirror);

    await tester.longPress(find.text('old.md').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('分享文件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final shared = captured!.files!.single;
    expect(shared.path, '${mirror.path}${Platform.pathSeparator}old.md');
    expect(shared.name, 'old.md');
    expect(shared.mimeType, 'text/markdown');
  });
}
