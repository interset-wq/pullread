import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_client.dart';
import 'package:pullread/src/ai/ai_types.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/reader/ai_result_sheet.dart';

class _ControllableProvider implements AiProvider {
  final List<StreamController<String>> streams = [];
  final List<AiCancellation?> cancellations = [];
  final List<AiProviderConfig> configs = [];
  final List<String> keys = [];
  final List<String?> sessionIds = [];
  final List<List<AiChatMessage>> requests = [];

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
    cancellations.add(cancellation);
    configs.add(config);
    keys.add(apiKey);
    sessionIds.add(sessionId);
    requests.add(List<AiChatMessage>.unmodifiable(messages));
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late _ControllableProvider provider;
  late List<String> saved;

  setUp(() {
    provider = _ControllableProvider();
    saved = <String>[];
  });

  tearDown(() async {
    for (final stream in provider.streams) {
      if (!stream.isClosed) await stream.close();
    }
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> openSheet(
    WidgetTester tester, {
    Locale? locale,
    AiTask task = AiTask.explain,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  unawaited(
                    showAiResultSheet(
                      context,
                      task: task,
                      preview: 'Selected quote',
                      config: const AiProviderConfig(
                        baseUrl: 'https://api.example.com/v1',
                        model: 'demo-model',
                      ),
                      apiKey: 'sk-secret',
                      messages: const [
                        AiChatMessage(role: 'user', content: 'question'),
                      ],
                      onSave: (result) async => saved.add(result),
                      client: provider,
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> closeSheet(WidgetTester tester) async {
    await tester.pumpAndSettle();
  }

  String? resultText(WidgetTester tester) {
    final finder = find.byKey(const ValueKey('ai-result-text'));
    if (finder.evaluate().isEmpty) return null;
    return tester.widget<SelectableText>(finder).data;
  }

  testWidgets('streams text, then supports Copy and Save as annotation', (
    tester,
  ) async {
    final clipboard = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map;
        clipboard.add(args['text'] as String);
      }
      return null;
    });

    await openSheet(tester);
    expect(find.text('Explanation'), findsOneWidget);
    expect(find.text('Selected quote'), findsOneWidget);
    expect(find.text('Sent to api.example.com · demo-model'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-stop-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-result-text')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('ai-save-button')))
          .onPressed,
      isNull,
    );
    expect(provider.keys, ['sk-secret']);
    expect(provider.configs.single.model, 'demo-model');
    expect(provider.sessionIds.single, isNotEmpty);

    provider.streams.last.add('Hel');
    await tester.pump();
    expect(resultText(tester), 'Hel');
    provider.streams.last.add('lo');
    await tester.pump();
    await provider.streams.last.close();
    await tester.pump();

    expect(resultText(tester), 'Hello');
    expect(find.byKey(const ValueKey('ai-stop-button')), findsNothing);
    expect(find.byKey(const ValueKey('ai-retry-button')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('ai-save-button')))
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const ValueKey('ai-copy-button')));
    await tester.pump();
    expect(clipboard, ['Hello']);
    expect(find.text('Copied'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-save-button')));
    await closeSheet(tester);
    expect(saved, ['Hello']);
    expect(find.byKey(const ValueKey('ai-result-text')), findsNothing);
  });

  testWidgets('Stop cancels the request and Retry starts a fresh one', (
    tester,
  ) async {
    await openSheet(tester);
    provider.streams.single.add('partial');
    await tester.pump();
    expect(resultText(tester), 'partial');

    await tester.tap(find.byKey(const ValueKey('ai-stop-button')));
    await tester.pump();
    expect(provider.cancellations.single?.isCancelled, isTrue);
    expect(find.text('Stopped'), findsOneWidget);
    expect(resultText(tester), 'partial');
    expect(find.byKey(const ValueKey('ai-retry-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-retry-button')));
    await tester.pump();
    expect(provider.streams, hasLength(2));
    expect(provider.sessionIds.toSet(), hasLength(1));
    expect(resultText(tester), isNull);
    expect(find.byKey(const ValueKey('ai-stop-button')), findsOneWidget);

    provider.streams.last.add('recovered');
    await tester.pump();
    await provider.streams.last.close();
    await tester.pump();
    expect(resultText(tester), 'recovered');
    expect(provider.cancellations.last?.isCancelled, isFalse);
  });

  testWidgets('shows localized error and recovers on Retry', (tester) async {
    await openSheet(tester, task: AiTask.summarize);
    expect(find.text('Summary'), findsOneWidget);
    provider.streams.single.addError(
      const AiException(AiErrorKind.unauthorized, statusCode: 401),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.text('Authentication failed. Check your API key.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ai-retry-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-result-text')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ai-retry-button')));
    await tester.pump();
    provider.streams.last.add('ok');
    await tester.pump();
    await provider.streams.last.close();
    await tester.pump();
    expect(resultText(tester), 'ok');
    expect(find.byKey(const ValueKey('ai-result-error')), findsNothing);
  });

  testWidgets('empty stream shows empty-response error', (tester) async {
    await openSheet(tester);
    await provider.streams.single.close();
    await tester.pump();
    await tester.pump();
    expect(
      find.text('The provider returned an empty response.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ai-retry-button')), findsOneWidget);
  });

  testWidgets('follow-up question keeps in-memory conversation context', (
    tester,
  ) async {
    await openSheet(tester);
    provider.streams.single.add('First answer');
    await tester.pump();
    await provider.streams.single.close();
    await tester.pump();

    final field = find.byKey(const ValueKey('ai-followup-field'));
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Why does that happen?');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai-followup-send')));
    await tester.pump();

    expect(provider.streams, hasLength(2));
    final secondRequest = provider.requests.last;
    expect(secondRequest.map((m) => m.role).toList(), [
      'user',
      'assistant',
      'user',
    ]);
    expect(secondRequest[0].content, 'question');
    expect(secondRequest[1].content, 'First answer');
    expect(secondRequest[2].content, 'Why does that happen?');
    expect(provider.sessionIds.toSet(), hasLength(1));
    expect(find.text('Why does that happen?'), findsOneWidget);
    expect(find.text('First answer'), findsOneWidget);

    provider.streams.last.add('Follow-up answer');
    await tester.pump();
    await provider.streams.last.close();
    await tester.pump();
    expect(resultText(tester), 'Follow-up answer');
  });

  testWidgets('follow-up input can be hidden for one-shot actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AiResultSheet(
            task: AiTask.explain,
            preview: 'Code',
            config: const AiProviderConfig(
              baseUrl: 'https://api.example.com/v1',
              model: 'demo-model',
            ),
            apiKey: 'sk-secret',
            messages: const [AiChatMessage(role: 'user', content: 'question')],
            allowFollowUp: false,
            client: provider,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('ai-followup-field')), findsNothing);
    await provider.streams.single.close();
    await tester.pump();
  });

  testWidgets('streaming output follows the bottom while growing', (
    tester,
  ) async {
    await openSheet(tester);
    final lines = List.generate(120, (i) => 'line $i').join('\n');
    provider.streams.single.add(lines);
    await tester.pump();
    await tester.pump();

    final scroll = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    final position = scroll.controller!.position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.maxScrollExtent - position.pixels, lessThan(1));

    await provider.streams.single.close();
    await tester.pump();
    await tester.pump();
  });

  testWidgets('completed long output can be dragged away from the bottom', (
    tester,
  ) async {
    await openSheet(tester);
    final lines = List.generate(120, (i) => 'line $i').join('\n');
    provider.streams.single.add(lines);
    await tester.pump();
    await tester.pump();
    await provider.streams.single.close();
    await tester.pump();
    await tester.pump();

    final scroll = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    final position = scroll.controller!.position;
    expect(position.maxScrollExtent, greaterThan(100));
    expect(position.maxScrollExtent - position.pixels, lessThan(1));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(SingleChildScrollView)),
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(position.maxScrollExtent - position.pixels, greaterThan(50));
  });

  testWidgets('follows Simplified Chinese locale', (tester) async {
    await openSheet(tester, locale: const Locale('zh', 'CN'));
    expect(find.text('解释'), findsOneWidget);
    provider.streams.single.add('回答');
    await tester.pump();
    await provider.streams.single.close();
    await tester.pump();
    expect(find.text('停止'), findsNothing);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('保存为批注'), findsOneWidget);
  });
}
