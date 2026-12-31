import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/share/file_share.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/reading_chrome.dart';
import 'package:pullread/src/ui/reader/web_reader_page.dart';
import 'package:share_plus/share_plus.dart';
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
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.white,
      );
      final appBarTexts = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.byType(Text),
            ),
          )
          .toList();
      expect(appBarTexts.where((text) => text.maxLines == 2), hasLength(1));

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

  testWidgets('note reader menu shares the original note file', (tester) async {
    ShareParams? captured;
    FileShare.setInvokerForTest((params) async {
      captured = params;
      return const ShareResult('ok', ShareResultStatus.success);
    });
    addTearDown(() => FileShare.setInvokerForTest(null));
    final repo = Directory.systemTemp.createTempSync('pullread-reader-share-');
    addTearDown(() {
      try {
        repo.deleteSync(recursive: true);
      } on Object {
        // Ignore Windows handle-lock errors.
      }
    });
    final notePath = p.join(repo.path, 'demo.md');
    File(notePath).writeAsStringSync('# Hello\n\nbody\n');
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: WebReaderPage(
          note: NoteFile(
            relativePath: 'demo.md',
            absolutePath: notePath,
            modified: DateTime(2026, 12, 27),
            sizeBytes: 16,
          ),
          repoRoot: repo.path,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.ensureVisible(find.text('Share file'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Share file'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(captured, isNotNull);
    final shared = captured!.files!.single;
    expect(shared.path, notePath);
    expect(shared.name, 'demo.md');
    expect(shared.mimeType, 'text/markdown');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  });

  testWidgets(
    'hidden reader chrome keeps status bar and page background matched',
    (tester) async {
      const darkPage = Color(0xFF0D1117);
      final repo = Directory.systemTemp.createTempSync(
        'pullread-reader-dark-chrome-',
      );
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } on Object {
          // Ignore Windows handle-lock errors.
        }
      });
      File(p.join(repo.path, 'demo.md'))
          .writeAsStringSync('# Hello\n\nbody text\n');
      final chrome = ReadingChromeController();
      addTearDown(chrome.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF1F6F54),
              brightness: Brightness.dark,
            ),
          ),
          home: WebReaderPage(
            note: NoteFile(
              relativePath: 'demo.md',
              absolutePath: p.join(repo.path, 'demo.md'),
              modified: DateTime(2026, 12, 27),
              sizeBytes: 24,
            ),
            repoRoot: repo.path,
            chromeController: chrome,
          ),
        ),
      );
      await tester.pump();

      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        darkPage,
      );
      expect(
        tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
        darkPage,
      );
      final visibleRegion = tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
          );
      expect(visibleRegion.value.statusBarColor, Colors.transparent);
      expect(visibleRegion.value.statusBarIconBrightness, Brightness.light);

      chrome.hide();
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        darkPage,
      );
      final hiddenRegion = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
      );
      expect(hiddenRegion.value.statusBarColor, Colors.transparent);
      expect(hiddenRegion.value.statusBarIconBrightness, Brightness.light);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );
}
