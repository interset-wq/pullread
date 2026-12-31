import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/tag_overrides.dart';
import 'package:pullread/src/ui/tag_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('tag manager renames a tag through local overrides', (
    tester,
  ) async {
    final parent = Directory(
      'temp/tag-page-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    addTearDown(() {
      if (parent.existsSync()) parent.deleteSync(recursive: true);
    });
    final root = Directory('${parent.path}/repo')..createSync();
    final note = File('${root.path}/a.md')
      ..writeAsStringSync('---\ntags: [flutter]\n---\n正文');

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: TagPage(roots: [root]),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();
    expect(find.text('flutter 1'), findsOneWidget);

    await tester.tap(find.byTooltip('管理标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'mobile');
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('mobile 1'), findsOneWidget);
    expect(find.text('flutter 1'), findsNothing);
    expect(TagOverrides.load(root).apply(['flutter']), ['mobile']);
    expect(note.readAsStringSync(), contains('tags: [flutter]'));
  });
}
