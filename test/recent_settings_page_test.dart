import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/settings/recent_settings_page.dart';
import 'package:pullread/src/ui/settings/settings_page.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  late Directory reposRoot;
  late Directory repo;
  late Directory localMirror;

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
    docs = Directory.systemTemp.createTempSync('recent-settings-');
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

    for (var i = 1; i <= 7; i++) {
      writeFile(repo, '${i.toString().padLeft(2, '0')}-笔记$i.md');
    }
    writeFile(localMirror, 'local-note.md');

    final now = DateTime(2026, 11, 10, 9);
    final repoRecents = <String>[
      'math\tmissing.md\t${now.toIso8601String()}',
      'math\t02-笔记2.md\t${now.subtract(const Duration(hours: 1)).toIso8601String()}',
      'math\t01-笔记1.md\t${now.subtract(const Duration(hours: 2)).toIso8601String()}',
      for (var i = 3; i <= 7; i++)
        'math\t${i.toString().padLeft(2, '0')}-笔记$i.md\t'
            '${now.subtract(Duration(hours: i)).toIso8601String()}',
    ];
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}recents.json',
      ),
      {'recents': repoRecents},
    );
    writeJson(
      File(
        '${docs.path}${Platform.pathSeparator}local'
        '${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}recents.json',
      ),
      {
        'recents': [
          '本地笔记\tlocal-note.md\t${now.subtract(const Duration(hours: 3)).toIso8601String()}',
        ],
      },
    );

    SharedPreferences.setMockInitialValues({
      'localFolders': ['file:///tmp/local||本地笔记'],
    });
    AppPrefs.resetForTest();
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
  });

  tearDown(() {
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // 忽略 Windows 句柄占用
    }
  });

  testWidgets('最近阅读页按条数上限汇总仓库与本地来源', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: RecentSettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('Recent Reading'), findsOneWidget);
    expect(find.text('Show'), findsNothing);
    expect(find.byType(Slider), findsNothing);
    expect(find.text('最近阅读条数'), findsNothing);
    // 最新的是已删除的 missing.md（被过滤），其余按时间倒序全部展示。
    expect(find.text('missing.md'), findsNothing);
    expect(find.text('02-笔记2.md'), findsOneWidget);
    expect(find.text('01-笔记1.md'), findsOneWidget);
    expect(find.text('local-note.md'), findsOneWidget);
    expect(find.text('03-笔记3.md'), findsOneWidget);
    expect(find.textContaining('Local · 本地笔记'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('07-笔记7.md'), 200);
    expect(find.text('07-笔记7.md'), findsOneWidget);
  });

  testWidgets('最近阅读固定上限 30 条', (tester) async {
    final now = DateTime(2026, 11, 10, 12);
    final entries = <String>[];
    for (var i = 1; i <= 35; i++) {
      final name = '${i.toString().padLeft(2, '0')}-笔记$i.md';
      writeFile(repo, name);
      entries.insert(
        0,
        'math\t$name\t${now.subtract(Duration(minutes: i)).toIso8601String()}',
      );
    }
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}recents.json',
      ),
      {'recents': entries},
    );
    writeJson(
      File(
        '${docs.path}${Platform.pathSeparator}local'
        '${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}recents.json',
      ),
      {'recents': const <String>[]},
    );

    await tester.pumpWidget(const MaterialApp(home: RecentSettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('01-笔记1.md'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('30-笔记30.md'), 400);
    expect(find.text('30-笔记30.md'), findsOneWidget);
    expect(find.text('31-笔记31.md'), findsNothing);
  });

  testWidgets('设置 tab 的最近阅读入口打开列表', (tester) async {
    SharedPreferences.setMockInitialValues({
      'localFolders': ['file:///tmp/local||本地笔记'],
    });
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: SettingsPage(prefs: prefs)));
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Recent Reading'), findsOneWidget);

    await tester.tap(find.text('Recent Reading'));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(find.text('02-笔记2.md'), findsOneWidget);
    expect(find.textContaining('Local · 本地笔记'), findsOneWidget);
  });

  testWidgets('没有阅读记录时显示空状态', (tester) async {
    File(
      '${reposRoot.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}recents.json',
    ).deleteSync();
    File(
      '${docs.path}${Platform.pathSeparator}local'
      '${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}recents.json',
    ).deleteSync();
    await tester.pumpWidget(const MaterialApp(home: RecentSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(find.text('No reading history yet'), findsOneWidget);
  });

  testWidgets('recent reading page follows the Chinese locale', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: RecentSettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('最近阅读'), findsOneWidget);
    expect(find.textContaining('本地 · 本地笔记'), findsOneWidget);
  });
}
