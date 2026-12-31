import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/storage_page.dart';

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

  testWidgets('元数据统计同时覆盖 repos/.meta 与 local/.meta 且不重复计数', (tester) async {
    final docs = Directory.systemTemp.createTempSync('storage-page-test-');
    addTearDown(() {
      try {
        if (docs.existsSync()) docs.deleteSync(recursive: true);
      } on Object {
        // Windows 清理失败忽略
      }
    });
    PathProviderPlatform.instance = _FakePathProvider(docs.path);

    void write(String relative, List<int> bytes) {
      final file = File(p.joinAll([docs.path, ...relative.split('/')]));
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes);
    }

    // 内容 1KB（仓库）+ 2KB（本地），元数据 1KB（repos）+ 3KB（local）。
    write('repos/math/note.md', List.filled(1024, 1));
    write('local/books/note.md', List.filled(2048, 2));
    write('repos/.meta/progress.json', List.filled(1024, 3));
    write('local/.meta/recents.json', List.filled(3072, 4));
    write('imgcache/a.img', List.filled(4096, 5));

    await tester.pumpWidget(const MaterialApp(home: StoragePage()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();

    expect(find.text('Repositories'), findsOneWidget);
    // 仓库内容 1KB，不包含同目录下 .meta 的 1KB；本地镜像内容 2KB。
    expect(find.text('1.0 KB'), findsOneWidget, reason: '仓库内容');
    expect(find.text('2.0 KB'), findsOneWidget, reason: '本地镜像内容');
    expect(find.text('4.0 KB'), findsNWidgets(2), reason: '元数据之和与图片缓存');
    // 总占用 = 1 + 2 + 4 + 4 = 11 KB。
    expect(find.text('Total 11.0 KB'), findsOneWidget);
  });

  testWidgets('storage page follows the Chinese locale', (tester) async {
    final docs = Directory.systemTemp.createTempSync('storage-page-zh-');
    addTearDown(() {
      try {
        if (docs.existsSync()) docs.deleteSync(recursive: true);
      } on Object {
        // Windows 清理失败忽略
      }
    });
    PathProviderPlatform.instance = _FakePathProvider(docs.path);

    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: StoragePage(),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.text('存储占用'), findsOneWidget);
    expect(find.text('仓库'), findsOneWidget);
    expect(find.textContaining('总占用'), findsOneWidget);
  });
}
