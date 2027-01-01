import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/main.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/brand_splash.dart';
import 'package:pullread/src/ui/tap_feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 把 path_provider 指向测试自己的临时目录。
///
/// 不注入的话，Linux 上的 `path_provider_linux` 会真的去解析 `~/Documents`
/// 并在里面建 `repos` 目录；而且这类真实 IO 在 widget test 的 fake async
/// 里不保证能完成，首页会永远停在 [BrandSplash]。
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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    docs = Directory.systemTemp.createTempSync('pullread-home-');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
  });

  tearDown(() {
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });

  testWidgets('app builds home page', (tester) async {
    await tester.pumpWidget(const ReaderApp());
    // 首屏仓库列表走 fake path_provider，几帧内就绪；这里仍按固定帧数
    // 推进（覆盖启动闪屏动画时长），避免 pumpAndSettle 撞上图片解码等
    // 不确定的异步任务。
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // 头部品牌已由文字改为 logo；标签/更新收进「更多」菜单；
    // 设置只保留底部 footer tab 入口，不再重复出现在「更多」菜单。
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(TapFeedbackRegion), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Tags'), findsOneWidget);
  });

  testWidgets('启动闪屏播放完整入场动画后再进入首页', (tester) async {
    await tester.pumpWidget(const ReaderApp());
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(BrandSplash), findsOneWidget);
    expect(find.byType(Scaffold), findsNothing);

    // Logo animation has finished but the wordmark reveal/hold has not.
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump();
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('系统关闭动画时启动闪屏不额外等待', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const ReaderApp());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('隐藏书架标签页时底部导航仍可切换其他标签页', (tester) async {
    SharedPreferences.setMockInitialValues({'showBooksTab': false});
    AppPrefs.resetForTest();
    await tester.pumpWidget(const ReaderApp());
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('Bookshelf'), findsNothing);
    expect(find.text('Tabs'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Tabs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(AppBar, 'Tabs'), findsOneWidget);
  });

  testWidgets('书架与多开 tab 显示页面标题', (tester) async {
    await tester.pumpWidget(const ReaderApp());
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.text('Bookshelf'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(AppBar, 'Bookshelf'), findsOneWidget);

    await tester.tap(find.text('Tabs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(AppBar, 'Tabs'), findsOneWidget);
    expect(find.byTooltip('Exit tabs'), findsOneWidget);
  });
}
