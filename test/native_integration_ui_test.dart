import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/main.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/platforms/native_integration.dart';
import 'package:pullread/src/ui/books/books_home_page.dart';
import 'package:pullread/src/ui/global_search_page.dart';
import 'package:pullread/src/ui/reader/book_reader_page.dart';
import 'package:pullread/src/ui/updates_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(NativeIntegration.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory docs;

  void writeJson(File file, Map<String, Object?> data) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(data));
  }

  setUp(() {
    docs = Directory.systemTemp.createTempSync('native-integration-ui-');
    final reposRoot = Directory('${docs.path}${Platform.pathSeparator}repos')
      ..createSync(recursive: true);
    final repo = Directory('${reposRoot.path}${Platform.pathSeparator}math')
      ..createSync(recursive: true);
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    File('${repo.path}${Platform.pathSeparator}02-note.md')
        .writeAsStringSync('# Note\n\nbody\n');
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}recents.json',
      ),
      {
        'recents': ['math\t02-note.md\t2026-11-10T09:00:00.000'],
      },
    );
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}math.json',
      ),
      {
        'lastOpened': '02-note.md',
        'progress': {
          '02-note.md': {'f': 0.42},
        },
      },
    );
    SharedPreferences.setMockInitialValues({});
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    GitCredentialStore.setBackendForTest(MemoryCredentialBackend());
  });

  tearDown(() {
    GitCredentialStore.setBackendForTest(null);
    messenger.setMockMethodCallHandler(channel, null);
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });

  Future<void> pumpHome(WidgetTester tester) async {
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('syncs localized shortcuts and widget state, routes actions', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getPendingAction') return null;
      return true;
    });
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ReaderApp());
    await pumpHome(tester);

    final shortcutCall = calls.firstWhere(
      (call) => call.method == 'setShortcuts',
    );
    final shortcutIds = [
      for (final raw in (shortcutCall.arguments as Map)['shortcuts'] as List)
        (raw as Map)['id'],
    ];
    expect(shortcutIds, ['continue', 'bookshelf', 'search', 'updates']);
    final shortcutLabels = [
      for (final raw in (shortcutCall.arguments as Map)['shortcuts'] as List)
        (raw as Map)['label'],
    ];
    expect(shortcutLabels, ['继续阅读', '书架', '搜索', '更新']);

    final widgetCall = calls.lastWhere((call) => call.method == 'updateWidget');
    final payload = widgetCall.arguments as Map;
    expect(payload['header'], 'PullRead 拉读 · 继续阅读');
    expect(payload['title'], '02-note.md');
    expect(payload['subtitle'], 'math · 已读 42%');
    expect(payload['progress'], closeTo(0.42, 0.001));
    expect(payload['cta'], '继续阅读');
    expect(payload['coverBase'], matches(RegExp(r'^#[0-9a-f]{6}$')));
    expect(payload['coverInitial'], '0');

    Future<void> emitAction(String action) async {
      await messenger.handlePlatformMessage(
        NativeIntegration.channelName,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('onAction', action),
        ),
        (_) {},
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await emitAction('bookshelf');
    expect(find.byType(BooksHomePage), findsOneWidget);

    await emitAction('updates');
    expect(find.byType(UpdatesPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(UpdatesPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await emitAction('search');
    expect(find.byType(GlobalSearchPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(GlobalSearchPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final repo = Directory(
      '${docs.path}${Platform.pathSeparator}repos'
      '${Platform.pathSeparator}math',
    );
    RepoMeta.saveProgressInfo(repo.path, '02-note.md', 0.63, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final refreshed = calls.lastWhere((call) => call.method == 'updateWidget');
    expect((refreshed.arguments as Map)['progress'], closeTo(0.63, 0.001));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shows a hint when continue shortcut has nothing in progress', (
    tester,
  ) async {
    // Clear reading progress: the only recent note is fully unread.
    final meta = File(
      '${docs.path}${Platform.pathSeparator}repos'
      '${Platform.pathSeparator}.meta${Platform.pathSeparator}math.json',
    );
    writeJson(meta, {'lastOpened': '02-note.md'});
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getPendingAction') return null;
      return true;
    });
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ReaderApp());
    await pumpHome(tester);

    await messenger.handlePlatformMessage(
      NativeIntegration.channelName,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onAction', 'continue'),
      ),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nothing in progress yet'), findsOneWidget);
    expect(find.byType(BooksHomePage), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cold-start pending action opens the bookshelf', (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getPendingAction') return 'bookshelf';
      return true;
    });
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ReaderApp());
    await pumpHome(tester);
    expect(find.byType(BooksHomePage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('falls back to the latest in-progress shelf book', (
    tester,
  ) async {
    final reposRoot = Directory('${docs.path}${Platform.pathSeparator}repos');
    final metaFile = File(
      '${reposRoot.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}math.json',
    );
    writeJson(metaFile, {'lastOpened': '02-note.md'});
    writeJson(
      File(
        '${reposRoot.path}${Platform.pathSeparator}.meta'
        '${Platform.pathSeparator}recents.json',
      ),
      {'recents': <String>[]},
    );
    final repo = Directory('${reposRoot.path}${Platform.pathSeparator}math');
    UserBookStore.save(repo.path, [
      UserBook(
        id: 'math-book',
        title: '数学入门',
        chapters: const [UserChapter(path: '02-note.md', title: '第一课')],
      ),
    ]);
    RepoMeta.saveBookProgress(repo.path, '', '02-note.md', fraction: 0.5);
    RepoMeta.setBookStatus(repo.path, '', BookReadingStatus.reading);
    RepoMeta.updateBookShelfMeta(
      repo.path,
      '',
      (meta) => meta.copyWith(lastOpenedAt: DateTime(2026, 11, 10)),
    );

    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getPendingAction') return null;
      return true;
    });
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ReaderApp());
    await pumpHome(tester);

    final shortcutCall = calls.firstWhere(
      (call) => call.method == 'setShortcuts',
    );
    final ids = [
      for (final raw in (shortcutCall.arguments as Map)['shortcuts'] as List)
        (raw as Map)['id'],
    ];
    expect(ids.first, 'continue');
    final widgetCall = calls.lastWhere((call) => call.method == 'updateWidget');
    final payload = widgetCall.arguments as Map;
    expect(payload['title'], '数学入门');
    expect(payload['subtitle'], 'math · 已读 50%');
    expect(payload['progress'], closeTo(0.5, 0.001));

    await messenger.handlePlatformMessage(
      NativeIntegration.channelName,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onAction', 'continue'),
      ),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BookReaderPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
