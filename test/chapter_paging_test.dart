import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/note_index.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/reader_nav.dart';
import 'package:pullread/src/ui/reader/web_reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'support/bridge_messages.dart';
import 'support/fake_webview_platform.dart';

Widget _enApp(Widget home) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppStrings.supportedLocales,
  localizationsDelegates: AppStrings.localizationsDelegates,
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('chapter paging helpers', () {
    test('finds ## sections and maps scroll headings to chapters', () {
      final indexes = chapterHeadingIndexes([1, 2, 3, 2, 4, 2]);
      expect(indexes, [1, 3, 5]);
      expect(currentChapterPosition(indexes, -1), -1);
      expect(currentChapterPosition(indexes, 0), -1);
      expect(currentChapterPosition(indexes, 1), 0);
      expect(currentChapterPosition(indexes, 2), 0);
      expect(currentChapterPosition(indexes, 3), 1);
      expect(currentChapterPosition(indexes, 4), 1);
      expect(currentChapterPosition(indexes, 5), 2);
      expect(currentChapterPosition(indexes, 99), 2);
      expect(currentChapterPosition(const [], 2), -1);
    });

    test('previous and next positions stop at the article boundaries', () {
      expect(previousChapterPosition(-1), isNull);
      expect(previousChapterPosition(0), isNull);
      expect(previousChapterPosition(1), 0);
      expect(nextChapterPosition(3, -1), 0);
      expect(nextChapterPosition(3, 0), 1);
      expect(nextChapterPosition(3, 2), isNull);
      expect(nextChapterPosition(0, -1), isNull);
    });
  });

  test('per-article chapter paging override is persisted in repo meta', () {
    final parent = Directory.systemTemp.createTempSync(
      'pullread-chapter-meta-',
    );
    addTearDown(() {
      try {
        parent.deleteSync(recursive: true);
      } on Object {
        // Ignore Windows handle-lock errors.
      }
    });
    final repo = Directory(p.join(parent.path, 'repo'))..createSync();
    expect(RepoMeta.readChapterPagingOverride(repo.path, 'a.md'), isNull);
    RepoMeta.setChapterPagingOverride(repo.path, 'a.md', true);
    expect(RepoMeta.readChapterPagingOverride(repo.path, 'a.md'), isTrue);
    expect(RepoMeta.readChapterPagingOverride(repo.path, 'b.md'), isNull);
    RepoMeta.setChapterPagingOverride(repo.path, 'a.md', false);
    expect(RepoMeta.readChapterPagingOverride(repo.path, 'a.md'), isFalse);
    RepoMeta.setChapterPagingOverride(repo.path, 'a.md', null);
    expect(RepoMeta.readChapterPagingOverride(repo.path, 'a.md'), isNull);
  });

  testWidgets('ReaderChapterNav disables endpoints and selects neighbours', (
    tester,
  ) async {
    int? selected;
    await tester.pumpWidget(
      _enApp(
        Scaffold(
          body: ReaderChapterNav(
            titles: const ['One', 'Two', 'Three'],
            previousIndex: null,
            nextIndex: 0,
            onSelect: (value) => selected = value,
          ),
        ),
      ),
    );
    expect(find.text('Already at the first chapter'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    final prev = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Already at the first chapter'),
    );
    expect(prev.onPressed, isNull);

    await tester.tap(find.text('One'));
    expect(selected, 0);

    await tester.pumpWidget(
      _enApp(
        Scaffold(
          body: ReaderChapterNav(
            titles: const ['One', 'Two', 'Three'],
            previousIndex: 1,
            nextIndex: null,
            onSelect: (value) => selected = value,
          ),
        ),
      ),
    );
    expect(find.text('Already at the last chapter'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);
    await tester.tap(find.text('Two'));
    expect(selected, 1);
  });

  testWidgets('footer uses ## headings as chapters when the setting is on', (
    tester,
  ) async {
    final parent = Directory.systemTemp.createTempSync(
      'pullread-chapter-paging-',
    );
    addTearDown(() {
      AppPrefs.resetForTest();
      try {
        parent.deleteSync(recursive: true);
      } on Object {
        // Ignore Windows handle-lock errors.
      }
    });
    final repo = Directory(p.join(parent.path, 'repo'))..createSync();
    final a = File(p.join(repo.path, 'a.md'))
      ..writeAsStringSync(
        '# A\n\nintro\n\n## One\n\nbody 1\n\n## Two\n\nbody 2\n',
      );
    final b = File(p.join(repo.path, 'b.md'))
      ..writeAsStringSync('# B\n\nbody b\n');
    final modified = DateTime(2026, 12, 31);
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

    SharedPreferences.setMockInitialValues({'readerChapterPaging': true});
    AppPrefs.resetForTest();
    await tester.runAsync(() => AppPrefs.load());

    final fakeWebView = installFakeWebViewPlatform();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        _enApp(WebReaderPage(note: noteA, repoRoot: repo.path)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump();
    final controller = fakeWebView.controllers.single;
    final channel = controller.channels['Reader']!;
    void send(String event, Map<String, Object?> data) =>
        channel.onMessageReceived(
          JavaScriptMessage(message: bridgeEventMessage(event, data)),
        );
    channel.onMessageReceived(JavaScriptMessage(message: bridgeHelloMessage()));
    send('ready', {
      'title': 'A',
      'toc': [
        {'id': 'a', 'level': 1, 'text': 'A'},
        {'id': 'one', 'level': 2, 'text': 'One'},
        {'id': 'two', 'level': 2, 'text': 'Two'},
      ],
    });
    await tester.pump();
    await tester.pump();

    expect(find.byType(ReaderChapterNav), findsOneWidget);
    expect(find.byType(ReaderPrevNextNav), findsNothing);
    expect(find.text('Already at the first chapter'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);

    await tester.tap(find.text('One'));
    await tester.pump();
    expect(
      controller.evaluatedScripts.any(
        (script) => script.contains('window.reader.scrollToId("one")'),
      ),
      isTrue,
    );

    send('scroll', {'fraction': 0.5, 'heading': 1});
    await tester.pump();
    await tester.pump();
    expect(find.text('Already at the first chapter'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);

    send('scroll', {'fraction': 0.9, 'heading': 2});
    await tester.pump();
    await tester.pump();
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Already at the last chapter'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  });
  testWidgets('top-right menu toggles chapter paging for this article only', (
    tester,
  ) async {
    final parent = Directory.systemTemp.createTempSync(
      'pullread-chapter-menu-',
    );
    addTearDown(() {
      AppPrefs.resetForTest();
      try {
        parent.deleteSync(recursive: true);
      } on Object {
        // Ignore Windows handle-lock errors.
      }
    });
    final repo = Directory(p.join(parent.path, 'repo'))..createSync();
    final a = File(p.join(repo.path, 'a.md'))
      ..writeAsStringSync(
        '# A\n\nintro\n\n## One\n\nbody 1\n\n## Two\n\nbody 2\n',
      );
    final b = File(p.join(repo.path, 'b.md'))
      ..writeAsStringSync('# B\n\nbody b\n');
    final modified = DateTime(2026, 12, 31);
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

    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    await tester.runAsync(() => AppPrefs.load());

    final fakeWebView = installFakeWebViewPlatform();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        _enApp(WebReaderPage(note: noteA, repoRoot: repo.path)),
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
    channel.onMessageReceived(JavaScriptMessage(message: bridgeHelloMessage()));
    send('ready', {
      'title': 'A',
      'toc': [
        {'id': 'a', 'level': 1, 'text': 'A'},
        {'id': 'one', 'level': 2, 'text': 'One'},
        {'id': 'two', 'level': 2, 'text': 'Two'},
      ],
    });
    await tester.pump();
    await tester.pump();

    expect(find.byType(ReaderPrevNextNav), findsOneWidget);
    expect(find.byType(ReaderChapterNav), findsNothing);

    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Chapter paging for this article'), findsOneWidget);
    await tester.tap(find.text('Chapter paging for this article'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(ReaderChapterNav), findsOneWidget);
    expect(find.byType(ReaderPrevNextNav), findsNothing);
    expect(RepoMeta.readChapterPagingOverride(repo.path, 'a.md'), isTrue);
    expect(RepoMeta.readChapterPagingOverride(repo.path, 'b.md'), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  });
}
