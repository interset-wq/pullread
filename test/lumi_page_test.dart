import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_agent.dart';
import 'package:pullread/src/ai/ai_client.dart';
import 'package:pullread/src/ai/ai_conversation.dart';
import 'package:pullread/src/ai/ai_permissions.dart';
import 'package:pullread/src/ai/ai_secret_store.dart';
import 'package:pullread/src/ai/ai_settings.dart';
import 'package:pullread/src/ai/ai_types.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/lumi_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ScriptedProvider implements AiProvider {
  _ScriptedProvider(this.replies);

  List<String> replies;
  final List<List<AiChatMessage>> requests = [];
  int _index = 0;

  @override
  Stream<String> streamChat({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    AiCancellation? cancellation,
    String? sessionId,
  }) {
    requests.add(List<AiChatMessage>.unmodifiable(messages));
    final reply = _index < replies.length ? replies[_index++] : '';
    return Stream<String>.value(reply);
  }

  @override
  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
    String? sessionId,
  }) async {}

  @override
  Future<List<AiModelInfo>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async => const [];
}

class _ControllableProvider implements AiProvider {
  final List<StreamController<String>> streams = [];

  @override
  Stream<String> streamChat({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    AiCancellation? cancellation,
    String? sessionId,
  }) {
    final controller = StreamController<String>();
    streams.add(controller);
    cancellation?.addListener(() {
      if (!controller.isClosed) controller.close();
    });
    return controller.stream;
  }

  @override
  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
    String? sessionId,
  }) async {}

  @override
  Future<List<AiModelInfo>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async => const [];
}

class _FakeTools implements AiAgentToolExecutor {
  final List<AiAgentToolCall> calls = [];
  final List<AiPermissions> permissions = [];
  AiAgentToolResult result = AiAgentToolResult.ok('log output');

  @override
  Future<AiAgentToolResult> execute(
    AiAgentToolCall call, {
    required AiPermissions permissions,
    required String apiKey,
  }) async {
    calls.add(call);
    this.permissions.add(permissions);
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryCredentialBackend memory;
  late Directory temp;
  late AiConversationStore store;
  late AiSettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppPrefs.resetForTest();
    AiSettings.resetForTest();
    memory = MemoryCredentialBackend();
    AiSecretStore.setBackendForTest(memory);
    temp = Directory.systemTemp.createTempSync('pullread-lumi-page-');
    store = AiConversationStore(baseDirectory: () async => temp);
    settings = await AiSettings.load();
    await settings.setEnabled(true);
    await settings.setBaseUrl('https://api.example.com/v1');
    await settings.setModel('demo-model');
    await AiSecretStore.write('sk-test-key');
  });

  tearDown(() async {
    await AiSettings.instance?.setEnabled(false);
    AiSettings.resetForTest();
    AiSecretStore.setBackendForTest(null);
    AppPrefs.resetForTest();
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Ignore cleanup failures.
    }
  });

  Future<void> settle(WidgetTester tester, {int rounds = 20}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Future<void> pumpLumi(
    WidgetTester tester, {
    required AiProvider provider,
    AiAgentToolExecutor? tools,
    AiSettings? overrideSettings,
    Locale? locale,
    String? initialDraft,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: LumiPage(
          settings: overrideSettings ?? settings,
          client: provider,
          tools: tools ?? _FakeTools(),
          store: store,
          initialDraft: initialDraft,
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('shows disabled and unconfigured states', (tester) async {
    final disabled = await AiSettings.load();
    await disabled.setEnabled(false);
    await pumpLumi(
      tester,
      provider: _ScriptedProvider(const []),
      overrideSettings: disabled,
    );
    expect(find.text('Lumi is off'), findsOneWidget);
    expect(find.text('Open AI settings'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await disabled.setEnabled(true);
    await AiSecretStore.write(null);
    await pumpLumi(
      tester,
      provider: _ScriptedProvider(const []),
      overrideSettings: disabled,
    );
    expect(find.text('Connect a provider'), findsOneWidget);
    expect(find.text('Enter an API key in AI settings.'), findsOneWidget);
  });

  testWidgets('prefills a draft handed over from the bookshelf', (
    tester,
  ) async {
    await pumpLumi(
      tester,
      provider: _ScriptedProvider(const []),
      initialDraft: 'Build an ebook index for "math".',
    );
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('lumi-input')),
    );
    expect(field.controller?.text, 'Build an ebook index for "math".');
    expect(find.text('Build an ebook index for "math".'), findsOneWidget);
  });

  testWidgets('streams a reply and persists the conversation', (tester) async {
    final provider = _ControllableProvider();
    await pumpLumi(tester, provider: provider);

    expect(find.text('Ask Lumi'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('lumi-input')),
      'How do I sync?',
    );
    await tester.tap(find.byKey(const ValueKey('lumi-send')));
    await settle(tester, rounds: 8);
    expect(provider.streams, hasLength(1));
    expect(find.text('How do I sync?'), findsOneWidget);

    provider.streams.single.add('Pull to refresh the repository.');
    await tester.pump();
    expect(find.text('Pull to refresh the repository.'), findsOneWidget);
    await provider.streams.single.close();
    await settle(tester);

    expect(find.textContaining('Pull to refresh'), findsOneWidget);
    final stored = await tester.runAsync(store.load);
    expect(stored, hasLength(1));
    expect(stored!.single.title, 'How do I sync?');
    expect(stored.single.messages.map((m) => m.role), ['user', 'assistant']);
    expect(
      stored.single.messages.last.content,
      'Pull to refresh the repository.',
    );

    // New chat clears the view but keeps history available.
    await tester.tap(find.byKey(const ValueKey('lumi-new-chat')));
    await tester.pump();
    expect(find.text('Ask Lumi'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lumi-history')));
    await tester.pumpAndSettle();
    final tile = find.byKey(ValueKey('lumi-conversation-${stored.single.id}'));
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pull to refresh'), findsOneWidget);

    // Delete the conversation from history.
    await tester.tap(find.byKey(const ValueKey('lumi-history')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lumi-delete-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('No conversations yet.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();
    await settle(tester);
    final afterDelete = await tester.runAsync(store.load);
    expect(afterDelete, isEmpty);
  });

  testWidgets('runs permitted tools and shows a tool event', (tester) async {
    await settings.setAllowDiagnostics(true);
    final tools = _FakeTools()
      ..result = AiAgentToolResult.ok('2026-01-01 ERROR sync failed');
    final provider = _ScriptedProvider([
      '```pullread-tool\n'
          '{"tool":"read_diagnostics","arguments":{"limit":10}}\n'
          '```',
      'I found a sync error in the diagnostics.',
    ]);
    await pumpLumi(tester, provider: provider, tools: tools);

    await tester.enterText(
      find.byKey(const ValueKey('lumi-input')),
      'Why did sync fail?',
    );
    await tester.tap(find.byKey(const ValueKey('lumi-send')));
    await settle(tester, rounds: 30);

    expect(tools.calls.single.name, 'read_diagnostics');
    expect(tools.permissions.single.diagnosticsRead, isTrue);
    expect(provider.requests, hasLength(2));
    expect(
      provider.requests.last.last.content,
      contains('2026-01-01 ERROR sync failed'),
    );
    expect(find.text('Tool: read_diagnostics'), findsOneWidget);
    expect(
      find.text('I found a sync error in the diagnostics.'),
      findsOneWidget,
    );
    final stored = await tester.runAsync(store.load);
    expect(stored!.single.messages, hasLength(2));
    expect(
      stored.single.messages.last.content,
      'I found a sync error in the diagnostics.',
    );
  });

  testWidgets('long replies follow the bottom while streaming', (tester) async {
    final provider = _ControllableProvider();
    await pumpLumi(tester, provider: provider);
    await tester.enterText(
      find.byKey(const ValueKey('lumi-input')),
      'Long answer',
    );
    await tester.tap(find.byKey(const ValueKey('lumi-send')));
    await settle(tester, rounds: 8);

    final lines = List.generate(160, (i) => 'row $i').join('\n');
    provider.streams.single.add(lines);
    await tester.pump();
    await tester.pump();

    final list = tester.widget<ListView>(find.byType(ListView));
    final position = list.controller!.position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.maxScrollExtent - position.pixels, lessThan(1));

    await provider.streams.single.close();
    await settle(tester);
  });

  testWidgets('completed long replies can be dragged away from the bottom', (
    tester,
  ) async {
    final provider = _ScriptedProvider([
      List.generate(80, (i) => 'row $i content').join('\n\n'),
    ]);
    await pumpLumi(tester, provider: provider);
    await tester.enterText(
      find.byKey(const ValueKey('lumi-input')),
      'Long answer',
    );
    await tester.tap(find.byKey(const ValueKey('lumi-send')));
    await settle(tester, rounds: 40);

    final list = tester.widget<ListView>(find.byType(ListView));
    final position = list.controller!.position;
    expect(position.maxScrollExtent, greaterThan(100));
    expect(position.maxScrollExtent - position.pixels, lessThan(1));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(position.maxScrollExtent - position.pixels, greaterThan(100));
  });

  testWidgets('stops generation and offers retry after an error', (
    tester,
  ) async {
    final provider = _ControllableProvider();
    await pumpLumi(tester, provider: provider);
    await tester.enterText(
      find.byKey(const ValueKey('lumi-input')),
      'Long answer',
    );
    await tester.tap(find.byKey(const ValueKey('lumi-send')));
    await settle(tester, rounds: 8);
    provider.streams.single.add('Partial');
    await tester.pump();
    expect(find.text('Partial'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lumi-stop')));
    await tester.pumpAndSettle();
    expect(find.text('Stopped'), findsOneWidget);

    // Error path: a new prompt fails and can be retried.
    final failing = _ScriptedProvider(['', 'Retry worked']);
    await pumpLumi(tester, provider: failing);
    await tester.tap(find.byKey(const ValueKey('lumi-new-chat')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('lumi-input')),
      'Will fail',
    );
    await tester.tap(find.byKey(const ValueKey('lumi-send')));
    await settle(tester, rounds: 20);
    expect(find.byKey(const ValueKey('lumi-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('lumi-retry')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lumi-retry')));
    await settle(tester, rounds: 20);
    expect(find.text('Retry worked'), findsOneWidget);
    expect(find.byKey(const ValueKey('lumi-error')), findsNothing);
  });
}
