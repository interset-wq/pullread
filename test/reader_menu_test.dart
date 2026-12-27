import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/web_reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    await AppPrefs.load();
  });

  tearDown(() {
    AppPrefs.resetForTest();
  });

  testWidgets(
    'note reader menu merges appearance settings and avoids duplicates',
    (tester) async {
      final repo = Directory.systemTemp.createTempSync('pullread-reader-menu-');
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } on Object {
          // Ignore Windows handle-lock errors.
        }
      });
      File(p.join(repo.path, 'demo.md'))
          .writeAsStringSync('# Hello\n\n## Section\n\nbody text\n');

      await tester.pumpWidget(
        MaterialApp(
          home: WebReaderPage(
            note: NoteFile(
              relativePath: 'demo.md',
              absolutePath: p.join(repo.path, 'demo.md'),
              modified: DateTime(2026, 12, 27),
              sizeBytes: 32,
            ),
            repoRoot: repo.path,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Web render'), findsNothing);

      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final values = [
        for (final item in tester.widgetList<PopupMenuItem<String>>(
          find.byType(PopupMenuItem<String>),
        ))
          item.value,
      ];
      expect(values, contains('appearance'));
      expect(values, contains('find'));
      expect(values, contains('raw'));
      expect(values, contains('reload'));
      // TOC lives on the app bar in note mode, and font/typography live in
      // the appearance sheet instead of duplicated top-level menu entries.
      expect(values, isNot(contains('pageToc')));
      expect(values, isNot(contains('bookToc')));
      expect(values, isNot(contains('font')));
      expect(values, isNot(contains('typography')));
      // App bar / system back already handles leaving the reader.
      expect(values, isNot(contains('close')));
      expect(find.text('Typography'), findsNothing);
      expect(find.text('Back'), findsNothing);

      await tester.tap(find.text('Reading appearance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Reading appearance'), findsOneWidget);
      expect(find.text('Font size'), findsOneWidget);
      expect(find.text('Line height'), findsOneWidget);
      expect(find.text('Page margin'), findsOneWidget);
      expect(find.text('Typography & layout'), findsOneWidget);

      await tester.tap(find.text('Typography & layout'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Typography'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );
}
