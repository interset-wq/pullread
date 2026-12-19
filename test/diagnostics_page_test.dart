import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/diagnostics/app_log.dart';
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
    expect(find.textContaining('1 / ${AppLog.maxEntries} 条'), findsOneWidget);
    expect(find.text('分享日志'), findsOneWidget);

    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('清空诊断日志'), findsOneWidget);
    await tester.tap(find.text('清空').last);
    await tester.pumpAndSettle();

    expect(find.text('暂无日志'), findsOneWidget);
    expect(find.textContaining('测试诊断日志'), findsNothing);
  });

  testWidgets('empty log page disables copy and clear actions', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    expect(find.text('暂无日志'), findsOneWidget);

    final copy = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '复制'),
    );
    final clear = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '清空'),
    );
    expect(copy.onPressed, isNull);
    expect(clear.onPressed, isNull);
  });
}
