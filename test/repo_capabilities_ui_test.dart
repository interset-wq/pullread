import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/repo_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 仓库页能力提示条：未初始化子模块与 Git LFS。
Widget _zhApp(Widget home) => MaterialApp(
  locale: const Locale('zh', 'CN'),
  supportedLocales: AppStrings.supportedLocales,
  localizationsDelegates: AppStrings.localizationsDelegates,
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('repo-capabilities-ui-');
    repo = Directory('${root.path}${Platform.pathSeparator}repo')
      ..createSync(recursive: true);
    File('${repo.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('# note\n');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  testWidgets('shows submodule and LFS hints at the repo root', (tester) async {
    File('${repo.path}${Platform.pathSeparator}.gitmodules').writeAsStringSync(
      '[submodule "libs/a"]\n'
      '    path = libs/a\n'
      '    url = https://example.com/a.git\n',
    );
    File('${repo.path}${Platform.pathSeparator}.gitattributes')
        .writeAsStringSync('*.bin filter=lfs diff=lfs merge=lfs -text\n');

    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('repo-submodule-hint')), findsOneWidget);
    expect(find.textContaining('未初始化的子模块'), findsOneWidget);
    expect(find.textContaining('libs/a'), findsOneWidget);
    expect(find.byKey(const ValueKey('repo-lfs-hint')), findsOneWidget);
    expect(find.textContaining('Git LFS'), findsOneWidget);
  });

  testWidgets('tapping capability hints opens actionable guidance', (
    tester,
  ) async {
    File('${repo.path}${Platform.pathSeparator}.gitmodules').writeAsStringSync(
      '[submodule "libs/a"]\n'
      '    path = libs/a\n'
      '    url = https://example.com/a.git\n',
    );
    File('${repo.path}${Platform.pathSeparator}.gitattributes')
        .writeAsStringSync('*.bin filter=lfs diff=lfs merge=lfs -text\n');

    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const ValueKey('repo-submodule-hint')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('子模块未初始化'), findsOneWidget);
    expect(find.textContaining('这个仓库声明了 1 个未下载的子模块'), findsOneWidget);
    expect(
      find.textContaining('libs/a → https://example.com/a.git'),
      findsOneWidget,
    );
    expect(
      find.text('git submodule update --init --recursive'),
      findsOneWidget,
    );
    expect(find.text('复制命令'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const ValueKey('repo-lfs-hint')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Git LFS 内容未下载'), findsOneWidget);
    expect(find.textContaining('不会把指针误当成正文'), findsOneWidget);
    expect(find.text('git lfs install && git lfs pull'), findsOneWidget);
    expect(find.text('复制命令'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Git LFS 内容未下载'), findsNothing);
  });

  testWidgets('plain folder root shows no capability hints', (tester) async {
    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('repo-submodule-hint')), findsNothing);
    expect(find.byKey(const ValueKey('repo-lfs-hint')), findsNothing);
  });
}
