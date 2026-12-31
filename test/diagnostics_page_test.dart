import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/diagnostics/app_log.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/settings/diagnostics_page.dart';

void main() {
  setUp(() async {
    await AppLog.instance.clear();
  });

  testWidgets('shows log preview and clears after confirmation', (
    tester,
  ) async {
    AppLog.instance.warn('reader', '测试诊断日志');
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));

    expect(find.textContaining('测试诊断日志'), findsOneWidget);
    expect(find.textContaining('1 / ${AppLog.maxEntries}'), findsOneWidget);
    expect(find.text('Share log'), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear diagnostics log'), findsOneWidget);
    await tester.tap(find.text('Clear').last);
    await tester.pumpAndSettle();

    expect(find.text('No logs yet'), findsOneWidget);
    expect(find.textContaining('测试诊断日志'), findsNothing);
  });

  testWidgets('empty log page disables copy and clear actions', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    expect(find.text('No logs yet'), findsOneWidget);

    final copy = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Copy'),
    );
    final clear = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Clear'),
    );
    expect(copy.onPressed, isNull);
    expect(clear.onPressed, isNull);
  });

  testWidgets('diagnostics page follows the Chinese locale', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: DiagnosticsPage(),
      ),
    );
    expect(find.text('诊断日志'), findsOneWidget);
    expect(find.text('暂无日志'), findsOneWidget);
    expect(find.text('分享日志'), findsOneWidget);
  });
}
