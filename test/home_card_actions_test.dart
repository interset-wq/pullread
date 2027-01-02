import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/main.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/ui/home_feed.dart';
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

  late Directory docs;
  late Directory repo;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('home-card-actions-');
    repo = Directory(
      '${docs.path}${Platform.pathSeparator}repos'
      '${Platform.pathSeparator}math',
    )..createSync(recursive: true);
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    File('${repo.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('# Note\n');

    final mirror = Directory(
      '${docs.path}${Platform.pathSeparator}local'
      '${Platform.pathSeparator}notes',
    )..createSync(recursive: true);
    File('${mirror.path}${Platform.pathSeparator}.pullread_local')
        .writeAsStringSync('1');
    File('${mirror.path}${Platform.pathSeparator}local.md')
        .writeAsStringSync('# Local\n');

    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    GitCredentialStore.setBackendForTest(MemoryCredentialBackend());
    SharedPreferences.setMockInitialValues({
      'localFolders': ['file:///tmp/notes||notes'],
    });
  });

  tearDown(() {
    GitCredentialStore.setBackendForTest(null);
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // Ignore cleanup failures on locked files.
    }
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ReaderApp());
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('repo card has no chevron and more button exposes actions', (
    tester,
  ) async {
    await pumpHome(tester);
    final card = find.byType(HomeRepoCard);
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.byIcon(Icons.chevron_right)),
      findsNothing,
    );

    await tester.tap(
      find.descendant(of: card, matching: find.byTooltip('More actions')),
    );
    await tester.pumpAndSettle();

    for (final label in [
      'Pin repository',
      'Create ebook',
      'Pre-cache network images',
      'Check broken links',
      'Switch branch',
      'Remote address',
      'Commit history',
      'Convert to local folder',
      'Delete repository',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }

    await tester.tap(find.text('Pin repository'));
    await tester.pumpAndSettle();
    expect(RepoMeta.isPinned(repo.path), isTrue);
    expect(RepoMeta.read(repo.path)?.pinned, isTrue);
  });

  testWidgets('long press opens repo actions and local card actions', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.longPress(find.byType(HomeRepoCard));
    await tester.pumpAndSettle();
    expect(find.text('Switch branch'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Local folders · 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final localCard = find.byType(HomeLocalCard);
    expect(localCard, findsOneWidget);
    expect(
      find.descendant(
        of: localCard,
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsNothing,
    );

    await tester.longPress(localCard);
    await tester.pumpAndSettle();
    expect(find.text('Refresh mirror'), findsOneWidget);
    expect(find.text('Remove folder'), findsOneWidget);
  });
}
