import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/tag_picker_sheet.dart';

void main() {
  testWidgets('picker toggles known tags and adds a new one', (tester) async {
    List<String>? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showTagPickerSheet(
                  context,
                  selected: const ['alpha'],
                  available: const ['beta'],
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);
    expect(find.text('尚无标签'), findsNothing);
    await tester.tap(find.text('beta'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('tag-picker-add')),
      '#gamma',
    );
    await tester.tap(find.byKey(const ValueKey('tag-picker-add-button')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tag-picker-save')));
    await tester.pumpAndSettle();

    expect(result, ['alpha', 'beta', 'gamma']);
  });
}
