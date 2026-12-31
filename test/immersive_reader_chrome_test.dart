import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_site.dart';
import 'package:pullread/src/notes/note_index.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/code_view.dart';
import 'package:pullread/src/ui/code_viewer.dart';
import 'package:pullread/src/ui/reader/reader_nav.dart';
import 'package:pullread/src/ui/reader/reading_chrome.dart';
import 'package:pullread/src/ui/reader/web_reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'support/fake_webview_platform.dart';
import 'support/bridge_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('reading chrome controller toggles, scrolls and exits full screen', () {
    final chrome = ReadingChromeController();
    addTearDown(chrome.dispose);

    expect(chrome.visible, isTrue);
    chrome.toggle();
    expect(chrome.hidden, isTrue);
    chrome.exitFullscreen();
    expect(chrome.visible, isTrue);

    chrome.handleScrollDelta(3);
    expect(chrome.visible, isTrue);
    chrome.handleScrollDelta(3);
    expect(chrome.hidden, isTrue);
    chrome.handleScrollDelta(-3);
    expect(chrome.hidden, isTrue);
    chrome.handleScrollDelta(-3);
    expect(chrome.visible, isTrue);

    chrome.handleScrollDirection(1);
    expect(chrome.hidden, isTrue);
    chrome.handleScrollDirection(-1);
    expect(chrome.visible, isTrue);

    chrome.hide();
    chrome.reset();
    expect(chrome.visible, isTrue);
  });

  test('auto-hide can be disabled to keep chrome permanently visible', () {
    final chrome = ReadingChromeController();
    addTearDown(chrome.dispose);

    expect(chrome.autoHideEnabled, isTrue);
    chrome.setAutoHide(false);
    expect(chrome.autoHideEnabled, isFalse);
    chrome.handleScrollDirection(1);
    chrome.handleScrollDelta(20);
    chrome.toggle();
    chrome.hide();
    expect(chrome.visible, isTrue);

    chrome.hide();
    chrome.setAutoHide(true);
    chrome.handleScrollDirection(1);
    expect(chrome.hidden, isTrue);
    chrome.setAutoHide(false);
    expect(chrome.visible, isTrue, reason: 'disabling restores hidden chrome');
  });

  test('reader.js reports content taps and scroll direction for chrome', () {
    final script = File('assets/reader/reader.js').readAsStringSync();
    expect(script, contains("post({ type: 'contentTap' })"));
    expect(script, contains('function isContentTapTarget'));
    expect(script, contains('payload.direction = direction'));
    expect(script, contains('atBottom:'));
    expect(script, contains('lastScrollDirection'));
    // Resize/reflow from hiding chrome must not be reported as a user scroll
    // direction, otherwise viewport height changes can oscillate forever.
    expect(script, contains('chromeDirectionSuppressedUntil'));
    expect(script, contains('layoutChanged'));
    expect(script, contains('manual: userInteracted && allowDirection'));
    expect(script, contains('避免 resize 引发的 scrollY 调整'));
    expect(script, contains('function setChromeInsets'));
    expect(script, contains('setChromeInsets: setChromeInsets'));
    expect(script, contains('window.scrollTo(0, Math.max(0, y + deltaTop))'));
    // Interactive/UI targets, selection toolbars and active selections must
    // not toggle full screen.
    expect(script, contains('event.defaultPrevented'));
    expect(script, contains('selectionToolbar && !selectionToolbar.hidden'));
    expect(
      script,
      contains('a, button, input, textarea, select, label, summary'),
    );
  });

  testWidgets(
    'note reader hides chrome while scrolling without a floating exit control',
    (tester) async {
      final repo = Directory.systemTemp.createTempSync(
        'pullread-immersive-note-',
      );
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } on Object {
          // Ignore Windows handle-lock errors.
        }
      });
      final file = File(p.join(repo.path, 'demo.md'))
        ..writeAsStringSync('# Hello\n\nbody text\n');
      final note = NoteFile(
        relativePath: 'demo.md',
        absolutePath: file.path,
        modified: file.statSync().modified,
        sizeBytes: file.lengthSync(),
      );
      final chrome = ReadingChromeController();
      addTearDown(chrome.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: WebReaderPage(
            note: note,
            repoRoot: repo.path,
            chromeController: chrome,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(AppBar), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reader-exit-fullscreen')),
        findsNothing,
      );

      // Equivalent to the scroll bridge reporting a downward user scroll.
      chrome.handleScrollDirection(1);
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(
        find.byKey(const ValueKey('reader-exit-fullscreen')),
        findsNothing,
      );
      expect(find.byTooltip('Exit full screen'), findsNothing);

      // Tap toggles full screen back on.
      chrome.toggle();
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reader-exit-fullscreen')),
        findsNothing,
      );

      // Enter full screen again and leave by restoring chrome (scroll up,
      // tap or system back) instead of a floating exit control.
      chrome.toggle();
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      chrome.exitFullscreen();
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reader-exit-fullscreen')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );

  testWidgets(
    'book Pages mode hides its header without a floating exit control',
    (tester) async {
      final parent = Directory.systemTemp.createTempSync(
        'pullread-immersive-book-',
      );
      addTearDown(() {
        try {
          if (parent.existsSync()) parent.deleteSync(recursive: true);
        } on Object {
          // Ignore Windows handle-lock errors.
        }
      });
      final repo = Directory(p.join(parent.path, 'book'))..createSync();
      File(p.join(repo.path, 'README.md'))
          .writeAsStringSync('# Home\n\n## Intro\n');
      File(p.join(repo.path, 'ch1.md'))
          .writeAsStringSync('# One\n\n## Section\n');
      final site = BookSite.fromOutline(
        outline: const BookOutline(
          rootPath: '',
          title: 'Deep Book',
          chapters: [BookChapter(title: 'Chapter One', path: 'ch1.md')],
          source: BookOutlineSource.summary,
        ),
        homePath: 'README.md',
      );
      final file = File(p.join(repo.path, site.initialPath));
      final note = NoteFile(
        relativePath: site.initialPath,
        absolutePath: file.path,
        modified: file.statSync().modified,
        sizeBytes: file.lengthSync(),
      );
      final chrome = ReadingChromeController();
      addTearDown(chrome.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: WebReaderPage(
            repoRoot: repo.path,
            note: note,
            book: site,
            chromeController: chrome,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byTooltip('Book contents'), findsOneWidget);

      chrome.toggle();
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byTooltip('Book contents'), findsNothing);
      expect(
        find.byKey(const ValueKey('reader-exit-fullscreen')),
        findsNothing,
      );

      chrome.exitFullscreen();
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byTooltip('Book contents'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reader-exit-fullscreen')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );

  testWidgets(
    'code viewer tap toggles full screen without a floating exit control',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync(
        'pullread-immersive-code-',
      );
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } on Object {
          // Ignore Windows handle-lock errors.
        }
      });
      final file = File(p.join(temp.path, 'sample.dart'))
        ..writeAsStringSync(
          List.generate(120, (i) => 'void method$i() {}').join('\n'),
        );

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: CodeViewerPage(path: file.path, fileName: 'sample.dart'),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byKey(const ValueKey('code-exit-fullscreen')), findsNothing);

      await tester.tap(find.byType(CodeView));
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byKey(const ValueKey('code-exit-fullscreen')), findsNothing);
      expect(find.byTooltip('Exit full screen'), findsNothing);

      // Tapping the code surface again restores the chrome.
      await tester.tap(find.byType(CodeView));
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byKey(const ValueKey('code-exit-fullscreen')), findsNothing);
    },
  );

  testWidgets(
    'code viewer hides chrome scrolling down and reveals scrolling up',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync(
        'pullread-immersive-scroll-',
      );
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } on Object {
          // Ignore Windows handle-lock errors.
        }
      });
      final file = File(p.join(temp.path, 'sample.dart'))
        ..writeAsStringSync(
          List.generate(120, (i) => 'void method$i() {}').join('\n'),
        );

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: CodeViewerPage(path: file.path, fileName: 'sample.dart'),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AppBar), findsOneWidget);
      await tester.drag(find.byType(CodeView), const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byKey(const ValueKey('code-exit-fullscreen')), findsNothing);

      await tester.drag(find.byType(CodeView), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byKey(const ValueKey('code-exit-fullscreen')), findsNothing);
    },
  );

  testWidgets(
    'note footer appears at the bottom even while the header stays hidden',
    (tester) async {
      final parent = Directory.systemTemp.createTempSync(
        'pullread-footer-bottom-',
      );
      addTearDown(() {
        try {
          parent.deleteSync(recursive: true);
        } on Object {
          // Ignore Windows handle-lock errors.
        }
      });
      final repo = Directory(p.join(parent.path, 'repo'))..createSync();
      final a = File(p.join(repo.path, 'a.md'))
        ..writeAsStringSync('# A\n\nbody a\n');
      final b = File(p.join(repo.path, 'b.md'))
        ..writeAsStringSync('# B\n\nbody b\n');
      final modified = DateTime(2026, 12, 27);
      final noteA = NoteFile(
        relativePath: 'a.md',
        absolutePath: a.path,
        modified: modified,
        sizeBytes: a.lengthSync(),
      );
      final noteB = NoteFile(
        relativePath: 'b.md',
        absolutePath: b.path,
        modified: modified,
        sizeBytes: b.lengthSync(),
      );
      final indexDir = Directory(p.join(parent.path, '.meta', 'index'))
        ..createSync(recursive: true);
      File(p.join(indexDir.path, 'repo.json'))
          .writeAsStringSync(NoteIndexCache.encode([noteA, noteB]));

      final fakeWebView = installFakeWebViewPlatform();
      final chrome = ReadingChromeController();
      addTearDown(chrome.dispose);

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: WebReaderPage(
              note: noteA,
              repoRoot: repo.path,
              chromeController: chrome,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump();
      final channel = fakeWebView.controllers.single.channels['Reader']!;
      void send(String event, Map<String, Object?> data) =>
          channel.onMessageReceived(
            JavaScriptMessage(message: bridgeEventMessage(event, data)),
          );
      channel.onMessageReceived(
        JavaScriptMessage(message: bridgeHelloMessage()),
      );

      send('ready', {'title': 'A', 'toc': []});
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(ReaderPrevNextNav), findsOneWidget);

      send('scroll', {
        'fraction': 0.4,
        'manual': true,
        'direction': 'down',
        'atBottom': false,
      });
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(ReaderPrevNextNav), findsNothing);

      send('scroll', {
        'fraction': 1.0,
        'manual': true,
        'direction': 'down',
        'atBottom': true,
      });
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(ReaderPrevNextNav), findsOneWidget);

      send('scroll', {
        'fraction': 0.9,
        'manual': true,
        'direction': 'up',
        'atBottom': false,
      });
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(ReaderPrevNextNav), findsOneWidget);

      send('scroll', {
        'fraction': 0.5,
        'manual': true,
        'direction': 'down',
        'atBottom': false,
      });
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(ReaderPrevNextNav), findsNothing);

      send('scroll', {
        'fraction': 1.0,
        'manual': true,
        'direction': 'down',
        'atBottom': true,
      });
      await tester.pump();
      await tester.pump();
      expect(find.byType(ReaderPrevNextNav), findsOneWidget);

      // Tapping the surface enters full screen and hides the footer again.
      send('contentTap', {});
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);
      send('contentTap', {});
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(ReaderPrevNextNav), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );
}
