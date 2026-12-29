import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_client.dart';
import 'package:pullread/src/ai/ai_secret_store.dart';
import 'package:pullread/src/ai/ai_settings.dart';
import 'package:pullread/src/ai/ai_types.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/settings/ai_settings_page.dart';
import 'package:pullread/src/ui/settings/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeProvider implements AiProvider {
  _FakeProvider({this.error});
  final Object? error;
  final List<Map<String, Object?>> calls = [];

  @override
  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    calls.add({
      'baseUrl': config.baseUrl,
      'model': config.model,
      'allowInsecureHttp': config.allowInsecureHttp,
      'apiKey': apiKey,
    });
    if (error != null) throw error!;
  }

  @override
  Stream<String> streamChat({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    AiCancellation? cancellation,
  }) => const Stream<String>.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryCredentialBackend memory;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppPrefs.resetForTest();
    AiSettings.resetForTest();
    memory = MemoryCredentialBackend();
    AiSecretStore.setBackendForTest(memory);
  });

  tearDown(() {
    AiSettings.resetForTest();
    AiSecretStore.setBackendForTest(null);
    AppPrefs.resetForTest();
  });

  Future<AiSettings> loadSettings() async => AiSettings.load();

  Future<void> pumpPage(
    WidgetTester tester,
    AiSettings settings, {
    AiProvider? client,
    Locale? locale,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: AiSettingsPage(settings: settings, client: client),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows privacy notice, disabled default and toggles enable', (
    tester,
  ) async {
    final settings = await loadSettings();
    await pumpPage(tester, settings);

    expect(find.text('AI Assistant'), findsOneWidget);
    expect(find.textContaining('AI is off by default'), findsOneWidget);
    expect(find.text('Enable AI assistant'), findsOneWidget);
    expect(settings.enabled, isFalse);

    await tester.tap(find.text('Enable AI assistant'));
    await tester.pump();
    expect(settings.enabled, isTrue);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getBool(AiSettings.enabledKey), isTrue);
  });

  testWidgets('commits base URL, model and API key on focus loss', (
    tester,
  ) async {
    final settings = await loadSettings();
    await pumpPage(tester, settings);

    await tester.enterText(
      find.byKey(const ValueKey('ai-base-url-field')),
      'https://api.example.com/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-model-field')),
      'demo-model',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      'sk-user-key',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    expect(settings.baseUrl, 'https://api.example.com/v1');
    expect(settings.model, 'demo-model');
    expect(memory.values[AiSecretStore.storageKey], 'sk-user-key');
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString(AiSettings.baseUrlKey), 'https://api.example.com/v1');
    expect(sp.getString(AiSettings.modelKey), 'demo-model');
    expect(sp.getKeys().any((key) => sp.get(key) == 'sk-user-key'), isFalse);

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('ai-api-key-field')))
          .obscureText,
      isTrue,
    );
    await tester.tap(find.byTooltip('Show API key'));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('ai-api-key-field')))
          .obscureText,
      isFalse,
    );
  });

  testWidgets('warns about HTTP and requires the insecure opt-in switch', (
    tester,
  ) async {
    final settings = await loadSettings();
    await pumpPage(tester, settings);

    await tester.enterText(
      find.byKey(const ValueKey('ai-base-url-field')),
      'http://192.168.1.20:8080/v1',
    );
    await tester.pump();
    expect(
      find.textContaining('This endpoint uses plain HTTP'),
      findsOneWidget,
    );
    expect(settings.allowInsecureHttp, isFalse);

    await tester.ensureVisible(find.text('Allow insecure HTTP'));
    await tester.tap(find.text('Allow insecure HTTP'));
    await tester.pumpAndSettle();
    expect(settings.allowInsecureHttp, isTrue);
  });

  testWidgets('Test connection reports success and localized failures', (
    tester,
  ) async {
    final settings = await loadSettings();
    final provider = _FakeProvider();
    await pumpPage(tester, settings, client: provider);

    await tester.enterText(
      find.byKey(const ValueKey('ai-base-url-field')),
      'https://api.example.com/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-model-field')),
      'demo-model',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      'sk-user-key',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('ai-test-button')));
    await tester.tap(find.byKey(const ValueKey('ai-test-button')));
    await tester.pumpAndSettle();

    expect(find.text('Connection succeeded.'), findsOneWidget);
    expect(provider.calls, hasLength(1));
    expect(provider.calls.single['baseUrl'], 'https://api.example.com/v1');
    expect(provider.calls.single['model'], 'demo-model');
    expect(provider.calls.single['apiKey'], 'sk-user-key');

    final failing = _FakeProvider(
      error: const AiException(AiErrorKind.unauthorized, statusCode: 401),
    );
    await pumpPage(tester, settings, client: failing);
    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      'sk-wrong',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('ai-test-button')));
    await tester.tap(find.byKey(const ValueKey('ai-test-button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Authentication failed. Check your API key.'),
      findsOneWidget,
    );
    final visibleTexts = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data ?? '');
    expect(visibleTexts.where((text) => text.contains('sk-wrong')), isEmpty);
  });

  testWidgets('settings page exposes AI category and follows Chinese locale', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    final settings = await loadSettings();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: SettingsPage(prefs: prefs),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('AI 助手'), findsOneWidget);
    expect(find.text('已关闭'), findsOneWidget);

    await tester.ensureVisible(find.text('AI 助手'));
    await tester.tap(find.text('AI 助手'));
    await tester.pumpAndSettle();
    expect(find.text('启用 AI 助手'), findsOneWidget);
    expect(find.textContaining('AI 助手默认关闭'), findsOneWidget);

    await tester.tap(find.text('启用 AI 助手'));
    await tester.pump();
    expect(settings.enabled, isTrue);
  });
}
