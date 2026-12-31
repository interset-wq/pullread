import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/copy_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget host() => MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: AppStrings.supportedLocales,
    localizationsDelegates: AppStrings.localizationsDelegates,
    home: const Scaffold(
      body: Center(child: CopyButton(code: 'sample')),
    ),
  );

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  });

  testWidgets('repeated copies extend the copied state from the last tap', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    expect(find.byTooltip('复制代码'), findsOneWidget);

    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(find.byTooltip('已复制'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(IconButton));
    await tester.pump();

    // 1.5s after the second tap: the first reset timer must not clear it.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.byTooltip('已复制'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byTooltip('复制代码'), findsOneWidget);
  });

  testWidgets('disposing while copied cancels the reset timer', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(find.byTooltip('已复制'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });
}
