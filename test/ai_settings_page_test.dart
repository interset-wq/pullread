import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_client.dart';
import 'package:pullread/src/ai/ai_permissions.dart';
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
  _FakeProvider({this.error, this.models = const [], this.modelsError});
  final Object? error;
  final List<AiModelInfo> models;
  final Object? modelsError;
  final List<Map<String, Object?>> calls = [];
  final List<Map<String, Object?>> modelCalls = [];

  @override
  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
    String? sessionId,
  }) async {
    calls.add({
      'baseUrl': config.baseUrl,
      'model': config.model,
      'allowInsecureHttp': config.allowInsecureHttp,
      'apiKey': apiKey,
      'sessionId': sessionId,
    });
    if (error != null) throw error!;
  }

  @override
  Future<List<AiModelInfo>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    modelCalls.add({
      'baseUrl': config.baseUrl,
      'model': config.model,
      'allowInsecureHttp': config.allowInsecureHttp,
      'apiKey': apiKey,
    });
    if (modelsError != null) throw modelsError!;
    return models;
  }

  @override
  Stream<String> streamChat({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    AiCancellation? cancellation,
    String? sessionId,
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

  testWidgets('normalizes copied API keys and rejects pasted assignments', (
    tester,
  ) async {
    final settings = await loadSettings();
    final provider = _FakeProvider();
    await pumpPage(tester, settings, client: provider);

    await tester.enterText(
      find.byKey(const ValueKey('ai-base-url-field')),
      'https://opencode.ai/inference/go/openai/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-model-field')),
      'deepseek-v4.1-flash',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      ' sk-user\n key ',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('ai-test-button')));
    await tester.tap(find.byKey(const ValueKey('ai-test-button')));
    await tester.pumpAndSettle();
    expect(provider.calls.single['apiKey'], 'sk-userkey');
    expect(memory.values[AiSecretStore.storageKey], 'sk-userkey');

    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      'OPENCODE_API_KEY=sk-user-key',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('ai-test-button')));
    await tester.tap(find.byKey(const ValueKey('ai-test-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('The API key looks invalid'), findsOneWidget);
    expect(provider.calls, hasLength(1));
  });

  testWidgets('loads provider models and applies the selected model', (
    tester,
  ) async {
    final settings = await loadSettings();
    final provider = _FakeProvider(
      models: const [
        AiModelInfo(id: 'deepseek-v4.1-flash', name: 'DeepSeek V4.1 Flash'),
        AiModelInfo(id: 'minimax-m2'),
      ],
    );
    await pumpPage(tester, settings, client: provider);

    await tester.enterText(
      find.byKey(const ValueKey('ai-base-url-field')),
      'https://opencode.ai/inference/go/openai/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      'sk-user-key',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('ai-load-models-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-load-models-button')));
    await tester.pumpAndSettle();

    expect(provider.modelCalls, hasLength(1));
    expect(
      provider.modelCalls.single['baseUrl'],
      'https://opencode.ai/inference/go/openai/v1',
    );
    expect(provider.modelCalls.single['apiKey'], 'sk-user-key');
    expect(find.text('Loaded 2 models.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-model-picker')), findsOneWidget);
    expect(memory.values[AiSecretStore.storageKey], 'sk-user-key');

    await tester.tap(find.byKey(const ValueKey('ai-model-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('DeepSeek V4.1 Flash').last);
    await tester.pumpAndSettle();

    expect(settings.model, 'deepseek-v4.1-flash');
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('ai-model-field')),
    );
    expect(field.controller?.text, 'deepseek-v4.1-flash');
  });

  testWidgets('model loading shows localized empty and error states', (
    tester,
  ) async {
    final settings = await loadSettings();
    final emptyProvider = _FakeProvider();
    await pumpPage(tester, settings, client: emptyProvider);
    await tester.enterText(
      find.byKey(const ValueKey('ai-base-url-field')),
      'https://api.example.com/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      'sk-user-key',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('ai-load-models-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-load-models-button')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The provider returned no models. Enter a model name manually.',
      ),
      findsOneWidget,
    );

    final failing = _FakeProvider(
      modelsError: const AiException(AiErrorKind.forbidden, statusCode: 403),
    );
    await pumpPage(tester, settings, client: failing);
    await tester.enterText(
      find.byKey(const ValueKey('ai-base-url-field')),
      'https://api.example.com/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-api-key-field')),
      'sk-user-key',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('ai-load-models-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-load-models-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Access denied (HTTP 403)'), findsOneWidget);
  });

  testWidgets('permission switches default off and persist independently', (
    tester,
  ) async {
    final settings = await loadSettings();
    await pumpPage(tester, settings);
    expect(settings.permissions.any, isFalse);
    expect(find.text('Permissions'), findsOneWidget);

    final meta = find.byKey(const ValueKey('ai-perm-meta'));
    final local = find.byKey(const ValueKey('ai-perm-local'));
    final diagnostics = find.byKey(const ValueKey('ai-perm-diagnostics'));
    await tester.ensureVisible(meta);
    await tester.pumpAndSettle();
    await tester.tap(meta);
    await tester.pumpAndSettle();
    expect(settings.allowMetaWrite, isTrue);
    expect(settings.allowLocalWrite, isFalse);
    expect(settings.allowDiagnostics, isFalse);

    await tester.ensureVisible(diagnostics);
    await tester.pumpAndSettle();
    await tester.tap(diagnostics);
    await tester.pumpAndSettle();
    expect(settings.allowMetaWrite, isTrue);
    expect(settings.allowDiagnostics, isTrue);
    expect(
      settings.permissions,
      const AiPermissions(metaWrite: true, diagnosticsRead: true),
    );
    final sp = await SharedPreferences.getInstance();
    expect(sp.getBool(AiSettings.allowMetaWriteKey), isTrue);
    expect(sp.getBool(AiSettings.allowLocalWriteKey), isNull);
    expect(sp.getBool(AiSettings.allowDiagnosticsKey), isTrue);

    await tester.ensureVisible(local);
    await tester.pumpAndSettle();
    await tester.tap(local);
    await tester.pumpAndSettle();
    expect(settings.allowLocalWrite, isTrue);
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
