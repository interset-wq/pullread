import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/settings/file_display_settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
  });

  Future<AppPrefs> pumpPage(WidgetTester tester, Locale locale) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: FileDisplaySettingsPage(prefs: prefs),
      ),
    );
    await tester.pumpAndSettle();
    return prefs;
  }

  testWidgets('renders the file display settings in English', (tester) async {
    await pumpPage(tester, const Locale('en'));

    expect(find.text('File Display'), findsOneWidget);
    expect(find.text('Hidden items'), findsOneWidget);
    expect(find.text('Hide default ignored items'), findsOneWidget);
    expect(find.text('Dot-prefixed files and folders'), findsOneWidget);
    expect(find.text('Custom ignore rules'), findsOneWidget);
    expect(find.text('None added'), findsOneWidget);
    expect(find.text('隐藏项'), findsNothing);

    await tester.tap(find.text('Custom ignore rules'));
    await tester.pumpAndSettle();

    expect(find.text('File or folder name, e.g. dist'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(
      find.text(
        'Each rule matches exactly one file or folder name; press Enter to '
        'add, tap × on a chip to remove, duplicates are skipped.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('renders the file display settings in Simplified Chinese', (
    tester,
  ) async {
    await pumpPage(tester, const Locale('zh', 'CN'));

    expect(find.text('文件显示'), findsOneWidget);
    expect(find.text('隐藏项'), findsOneWidget);
    expect(find.text('隐藏默认忽略项'), findsOneWidget);
    expect(find.text('点开头的文件与目录'), findsOneWidget);
    expect(find.text('自定义隐藏规则'), findsOneWidget);
    expect(find.text('未添加'), findsOneWidget);
    expect(find.text('Hidden items'), findsNothing);

    await tester.tap(find.text('自定义隐藏规则'));
    await tester.pumpAndSettle();

    expect(find.text('输入文件或目录名，如 dist'), findsOneWidget);
    expect(find.text('添加'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'dist');
    await tester.pump();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    expect(find.text('1 条'), findsOneWidget);
  });

  testWidgets('adds and removes rules with singular and plural counts', (
    tester,
  ) async {
    final prefs = await pumpPage(tester, const Locale('en'));

    await tester.tap(find.text('Custom ignore rules'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'dist');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(prefs.ignoreRules, ['dist']);
    expect(find.text('1 rule'), findsOneWidget);
    expect(find.text('None added'), findsNothing);
    expect(find.widgetWithText(Chip, 'dist'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'build');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(prefs.ignoreRules, ['dist', 'build']);
    expect(find.text('2 rules'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    expect(prefs.ignoreRules, ['build']);
    expect(find.text('1 rule'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'dist'), findsNothing);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(prefs.ignoreRules, isEmpty);
    expect(find.text('None added'), findsOneWidget);
  });
}
