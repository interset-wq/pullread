import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/main.dart';
import 'package:pullread/src/ai/ai_secret_store.dart';
import 'package:pullread/src/ai/ai_settings.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/theme/app_prefs.dart';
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

  setUp(() {
    docs = Directory.systemTemp.createTempSync('pullread-lumi-tab-');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    AiSecretStore.setBackendForTest(MemoryCredentialBackend());
    GitCredentialStore.setBackendForTest(MemoryCredentialBackend());
    AppPrefs.resetForTest();
    AiSettings.resetForTest();
  });

  tearDown(() {
    AiSecretStore.setBackendForTest(null);
    GitCredentialStore.setBackendForTest(null);
    AppPrefs.resetForTest();
    AiSettings.resetForTest();
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // Ignore cleanup failures.
    }
  });

  Future<void> settleAsync(WidgetTester tester, {int rounds = 20}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(const ReaderApp());
    await settleAsync(tester, rounds: 80);
  }

  testWidgets('Lumi tab appears only when AI is enabled', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await pumpApp(tester);
    expect(find.text('Lumi'), findsNothing);
    expect(find.text('Repositories'), findsWidgets);

    // Enabling AI in prefs adds the tab without restarting the app.
    final settings = await AiSettings.load();
    await settings.setEnabled(true);
    await tester.pumpAndSettle();
    expect(find.text('Lumi'), findsOneWidget);
    expect(find.text('Repositories'), findsWidgets);

    await tester.tap(find.text('Lumi'));
    await settleAsync(tester);
    // No API key is stored in this test, so Lumi asks for configuration.
    expect(find.text('Connect a provider'), findsOneWidget);
    expect(find.text('Open AI settings'), findsOneWidget);

    // Turning AI off closes the tab and returns home.
    await settings.setEnabled(false);
    await settleAsync(tester, rounds: 8);
    expect(find.text('Lumi'), findsNothing);
    expect(find.text('Repositories'), findsWidgets);
  });
}
