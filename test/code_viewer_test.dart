import 'dart:io';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_settings.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/share/file_share.dart';
import 'package:pullread/src/ui/code_viewer.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 代码查看器：大纲跳转 / 文内查找 / 自动换行。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late File file;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AiSettings.resetForTest();
    temp = Directory.systemTemp.createTempSync('code-viewer');
    final buffer = StringBuffer()
      ..writeln('class Alpha {}')
      ..writeln()
      ..writeln('// 占位注释')
      ..writeln()
      ..writeln('class Beta {');
    for (var i = 0; i < 30; i++) {
      buffer.writeln('  void method$i() {}');
    }
    buffer
      ..writeln('}')
      ..writeln()
      ..writeln('void tailFunction() {}');
    file = File('${temp.path}${Platform.pathSeparator}sample.dart')
      ..writeAsStringSync(buffer.toString());
  });

  tearDown(() {
    AiSettings.resetForTest();
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: CodeViewerPage(path: file.path, fileName: 'sample.dart'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('shares the original code file', (tester) async {
    ShareParams? captured;
    FileShare.setInvokerForTest((params) async {
      captured = params;
      return const ShareResult('ok', ShareResultStatus.success);
    });
    addTearDown(() => FileShare.setInvokerForTest(null));

    await pumpPage(tester);
    await tester.tap(find.byTooltip('分享文件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(captured, isNotNull);
    final shared = captured!.files!.single;
    expect(shared.path, file.path);
    expect(shared.name, 'sample.dart');
    expect(shared.mimeType, 'text/plain');
    expect(captured!.fileNameOverrides, ['sample.dart']);
  });

  testWidgets('outline jumps to a symbol near the end', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byTooltip('大纲'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    // Beta 在第 5 行：跳过去后滚动位置应约等于 (5-1) × 行高
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();

    // 面包屑行是横向 Scrollable，这里要的是代码区的纵向滚动
    final scrollable = tester.state<ScrollableState>(
      find
          .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
          .first,
    );
    final expected = 16.0 + 4 * 19.5;
    expect(scrollable.position.pixels, greaterThan(0), reason: '点大纲条目应滚到对应行');
    expect(scrollable.position.pixels, closeTo(expected, 40));
  });

  testWidgets('find bar counts and steps through matches', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byTooltip('查找'));
    await tester.pumpAndSettle();
    expect(find.text('在代码中查找'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'tailFunction');
    await tester.pump();
    expect(find.text('1/1'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '不存在的符号');
    await tester.pump();
    expect(find.text('无匹配'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    expect(find.text('在代码中查找'), findsNothing);
  });

  testWidgets('find options support case, whole word and regex', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.tap(find.byTooltip('查找'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).first;

    await tester.enterText(field, 'method1');
    await tester.pump();
    expect(find.text('1/11'), findsOneWidget);

    await tester.tap(find.byTooltip('全词匹配'));
    await tester.pump();
    expect(find.text('1/1'), findsOneWidget);

    await tester.tap(find.byTooltip('全词匹配'));
    await tester.enterText(field, 'ALPHA');
    await tester.pump();
    expect(find.text('1/1'), findsOneWidget);
    await tester.tap(find.byTooltip('区分大小写'));
    await tester.pump();
    expect(find.text('无匹配'), findsOneWidget);

    await tester.tap(find.byTooltip('使用正则表达式'));
    await tester.enterText(field, '(');
    await tester.pump();
    expect(find.text('正则表达式无效'), findsOneWidget);
  });

  testWidgets('go to line validates range and jumps to the line', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.tap(find.byTooltip('跳转到行'));
    await tester.pumpAndSettle();
    expect(find.text('行号'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '999');
    await tester.tap(find.text('跳转'));
    await tester.pump();
    expect(find.text('请输入 1–39 之间的行号'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '15');
    await tester.tap(find.text('跳转'));
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(
      find
          .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
          .first,
    );
    expect(
      scrollable.position.pixels,
      closeTo(16.0 + 14 * 19.5, 60),
      reason: '跳转到第 15 行应滚动到对应位置',
    );
  });

  testWidgets('wrap toggle switches line wrapping mode', (tester) async {
    await pumpPage(tester);

    expect(find.byTooltip('自动换行'), findsOneWidget);
    await tester.tap(find.byTooltip('自动换行'));
    await tester.pump();
    expect(find.byTooltip('关闭自动换行'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭自动换行'));
    await tester.pump();
    expect(find.byTooltip('自动换行'), findsOneWidget);
  });

  testWidgets('decodes GBK source instead of failing', (tester) async {
    final gbkFile = File('${temp.path}${Platform.pathSeparator}gbk.dart')
      ..writeAsBytesSync(gbk.encode('class 中文 {}\nvoid main() {}\n'));

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: CodeViewerPage(path: gbkFile.path, fileName: 'gbk.dart'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    final rich = tester.widget<RichText>(
      find.descendant(
        of: find.byType(HighlightView),
        matching: find.byType(RichText),
      ),
    );
    expect(rich.text.toPlainText(), contains('中文'));
  });

  testWidgets('chip row shows language dot, line count and size', (
    tester,
  ) async {
    await pumpPage(tester);

    // 规范 2.1：语言圆点 chip + 行数 chip + 体积 chip + 唯一复制钮
    expect(find.text('dart'), findsOneWidget);
    expect(find.textContaining('行'), findsOneWidget);
    expect(find.byTooltip('复制代码'), findsOneWidget);
  });

  testWidgets('format chip shows encoding and line endings and can reopen', (
    tester,
  ) async {
    final crlf = File('${temp.path}${Platform.pathSeparator}crlf.dart')
      ..writeAsBytesSync('void main() {\r\n  print("hi");\r\n}\r\n'.codeUnits);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: CodeViewerPage(path: crlf.path, fileName: 'crlf.dart'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('UTF-8 · CRLF'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('code-format-chip')));
    await tester.pumpAndSettle();
    expect(find.text('文件信息与编码'), findsOneWidget);
    expect(find.text('UTF-8'), findsWidgets);
    expect(find.text('CRLF'), findsWidgets);

    await tester.ensureVisible(
      find.byKey(const ValueKey('reopen-encoding-gbk')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reopen-encoding-gbk')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      if (find.text('GBK · CRLF').evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('GBK · CRLF'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('code-format-chip')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('reopen-encoding-auto')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reopen-encoding-auto')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      if (find.text('UTF-8 · CRLF').evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('UTF-8 · CRLF'), findsOneWidget);
  });

  testWidgets('selection shows the floating light toolbar with 3 actions', (
    tester,
  ) async {
    await pumpPage(tester);

    // 长按代码区进入选择态：底部浮出白卡工具条（复制/分享/取消）
    final codeCenter = tester.getCenter(find.byType(HighlightView));
    await tester.longPressAt(codeCenter);
    await tester.pump();

    expect(find.byTooltip('复制选中行'), findsOneWidget);
    expect(find.byTooltip('分享选中行'), findsOneWidget);
    expect(find.byTooltip('取消选区'), findsOneWidget);

    // 取消后工具条消失
    await tester.tap(find.byTooltip('取消选区'));
    await tester.pump();
    expect(find.byTooltip('复制选中行'), findsNothing);
  });

  testWidgets('wide layout shows the symbol sidebar with T/F prefixes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await pumpPage(tester);

    // 规范 2.3：≥1000dp 大纲侧栏常驻（T/F 前缀），AppBar 大纲钮消失
    expect(find.byTooltip('大纲'), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('T'), findsWidgets);
    expect(find.text('F'), findsWidgets);
  });

  testWidgets('AI explain action stays opt-in with settings hint', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.byTooltip('用 AI 解释此文件'), findsOneWidget);
    await tester.tap(find.byTooltip('用 AI 解释此文件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('AI 助手已关闭。请在「设置 → AI 助手」中开启。'), findsOneWidget);
    expect(find.text('打开设置'), findsOneWidget);
  });
}
