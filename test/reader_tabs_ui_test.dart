import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/code_viewer.dart';
import 'package:pullread/src/ui/reader/reader_tab_controller.dart';
import 'package:pullread/src/ui/reader/reader_tabs_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory alpha;
  late Directory beta;

  void writeRepo(Directory repo, String fileName, String content) {
    repo.createSync(recursive: true);
    File('${repo.path}${Platform.pathSeparator}$fileName')
        .writeAsStringSync(content);
  }

  void resetController() {
    final controller = ReaderTabController.instance;
    while (controller.tabs.isNotEmpty) {
      controller.close(0);
    }
    controller.takeExitRequest();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('reader-tabs-ui-');
    alpha = Directory('${root.path}${Platform.pathSeparator}alpha');
    beta = Directory('${root.path}${Platform.pathSeparator}beta');
    writeRepo(alpha, 'alpha.dart', 'class Alpha {}\n');
    writeRepo(beta, 'beta.dart', 'class Beta {}\n');
    resetController();
  });

  tearDown(() {
    resetController();
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Ignore Windows handle-lock errors.
    }
  });

  Future<void> settleRepo(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('empty state starts a tab from the new-tab dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: ReaderTabsPage(sources: [alpha, beta])),
    );
    await tester.pump();

    expect(find.text('Tab reading'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Tab reading'), findsOneWidget);
    expect(find.byTooltip('Exit tabs'), findsOneWidget);
    expect(find.text('New tab'), findsOneWidget);

    await tester.tap(find.text('New tab'));
    await tester.pumpAndSettle();
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);

    await tester.tap(find.text('alpha'));
    await tester.pump();
    await settleRepo(tester);

    final controller = ReaderTabController.instance;
    expect(controller.tabs, [alpha.path]);
    expect(find.text('alpha.dart'), findsOneWidget);
    expect(find.byTooltip('All tabs'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('exit affordance requests leaving the tabs view', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: ReaderTabsPage(sources: const [])),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Exit tabs'));
    expect(ReaderTabController.instance.takeExitRequest(), isTrue);
  });

  testWidgets('overview selects and closes tabs with live updates', (
    tester,
  ) async {
    final controller = ReaderTabController.instance;
    controller.open(alpha.path);
    controller.open(beta.path);
    await tester.pumpWidget(
      MaterialApp(home: ReaderTabsPage(sources: [alpha, beta])),
    );
    await tester.pump();
    await settleRepo(tester);

    expect(controller.activeRepo, beta.path);
    expect(find.text('beta.dart'), findsOneWidget);
    expect(find.text('alpha.dart'), findsNothing);

    await tester.tap(find.byTooltip('All tabs'));
    await tester.pumpAndSettle();
    expect(find.text('All tabs (2)'), findsOneWidget);

    await tester.tap(find.text('alpha'));
    await tester.pump();
    await settleRepo(tester);
    expect(controller.activeRepo, alpha.path);
    expect(find.text('alpha.dart'), findsOneWidget);
    expect(find.text('beta.dart'), findsNothing);

    await tester.tap(find.byTooltip('All tabs'));
    await tester.pumpAndSettle();
    expect(find.text('All tabs (2)'), findsOneWidget);
    await tester.tap(find.byTooltip('Close this tab').last);
    await tester.pump();
    expect(controller.tabs, [alpha.path]);
    expect(find.text('All tabs (1)'), findsOneWidget);
    expect(find.text('beta'), findsNothing);

    await tester.pageBack();
    await tester.pump();
    await settleRepo(tester);
    expect(controller.activeRepo, alpha.path);
  });

  testWidgets('each tab keeps its own navigation stack across switches', (
    tester,
  ) async {
    final controller = ReaderTabController.instance;
    controller.open(alpha.path);
    controller.open(beta.path);
    await tester.pumpWidget(
      MaterialApp(home: ReaderTabsPage(sources: [alpha, beta])),
    );
    await tester.pump();
    await settleRepo(tester);

    await tester.tap(find.byTooltip('All tabs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('alpha'));
    await tester.pump();
    await settleRepo(tester);

    await tester.tap(find.text('alpha.dart'));
    await tester.pump();
    await settleRepo(tester);
    expect(find.byType(CodeViewerPage), findsOneWidget);

    await tester.tap(find.byTooltip('All tabs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('beta'));
    await tester.pump();
    await settleRepo(tester);
    expect(find.byType(CodeViewerPage), findsNothing);
    expect(find.text('beta.dart'), findsOneWidget);

    await tester.tap(find.byTooltip('All tabs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('alpha'));
    await tester.pump();
    await settleRepo(tester);
    expect(find.byType(CodeViewerPage), findsOneWidget);
  });

  testWidgets('embedded empty state renders Simplified Chinese labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(body: ReaderTabsPage(sources: [alpha], embedded: true)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('多开'), findsOneWidget);
    expect(find.text('新建标签'), findsOneWidget);
    expect(find.byTooltip('退出多开'), findsOneWidget);
  });
}
