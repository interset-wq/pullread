import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/markdown_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'support/fake_webview_platform.dart';
import 'support/bridge_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late FakeWebViewPlatform fakeWebView;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    fakeWebView = installFakeWebViewPlatform();
  });

  Future<void> waitForWebView(WidgetTester tester) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (fakeWebView.controllers.isEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        fail('Timed out waiting for the MarkdownSnippet WebView to boot');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  testWidgets(
    'MarkdownSnippet keeps the fallback until ready and uses real height',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: Scaffold(
            body: ListView(
              children: const [
                MarkdownSnippet(
                  markdown: '# Title\n\nLong **markdown** body',
                  fallback: SelectableText(
                    'fallback text',
                    key: ValueKey('snippet-fallback'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('snippet-fallback')), findsOneWidget);
      await waitForWebView(tester);

      final uri = fakeWebView.loadedUris.single;
      expect(uri.queryParameters['snippet'], '1');
      expect(uri.queryParameters['path'], 'ai.md');

      final controller = fakeWebView.controllers.single;
      final channel = controller.channels['Reader']!;
      channel.onMessageReceived(
        JavaScriptMessage(message: bridgeHelloMessage()),
      );
      await tester.pump();

      AnimatedOpacity fallbackOpacity() {
        return tester.widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byKey(const ValueKey('snippet-fallback')),
            matching: find.byType(AnimatedOpacity),
          ),
        );
      }

      expect(fallbackOpacity().opacity, 1);
      channel.onMessageReceived(
        JavaScriptMessage(
          message: bridgeEventMessage('ready', {
            'title': '',
            'toc': const <Object?>[],
          }),
        ),
      );
      await tester.pump();
      // No content height yet: the fallback must stay visible.
      expect(fallbackOpacity().opacity, 1);

      channel.onMessageReceived(
        JavaScriptMessage(
          message: bridgeEventMessage('contentHeight', {'height': 321}),
        ),
      );
      await tester.pump();
      expect(fallbackOpacity().opacity, 0);

      await tester.pump(const Duration(milliseconds: 170));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump();

      expect(find.byKey(const ValueKey('snippet-fallback')), findsNothing);
      expect(
        tester.getSize(find.byType(MarkdownSnippet)).height,
        closeTo(321, 0.1),
      );
      expect(find.byKey(const ValueKey('fake-webview-widget')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    },
  );

  testWidgets('MarkdownSnippet drags scroll the enclosing scroll view', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: ListView(
            controller: controller,
            children: const [
              SizedBox(height: 100),
              MarkdownSnippet(
                markdown: '# Title\n\nLong **markdown** body',
                fallback: SelectableText('fallback text'),
              ),
              SizedBox(height: 600),
            ],
          ),
        ),
      ),
    );
    await waitForWebView(tester);
    final controllerWeb = fakeWebView.controllers.single;
    final channel = controllerWeb.channels['Reader']!;
    channel.onMessageReceived(JavaScriptMessage(message: bridgeHelloMessage()));
    await tester.pump();
    channel.onMessageReceived(
      JavaScriptMessage(
        message: bridgeEventMessage('ready', {
          'title': '',
          'toc': const <Object?>[],
        }),
      ),
    );
    channel.onMessageReceived(
      JavaScriptMessage(
        message: bridgeEventMessage('contentHeight', {'height': 300}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump();

    expect(controller.position.maxScrollExtent, greaterThan(0));
    final before = controller.offset;
    await tester.dragFrom(
      tester.getCenter(find.byType(MarkdownSnippet)),
      const Offset(0, -200),
    );
    await tester.pump();
    expect(controller.offset, greaterThan(before));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('MarkdownSnippet falls back to plain text when the page fails', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: const Scaffold(
          body: MarkdownSnippet(
            markdown: 'plain fallback',
            fallback: SelectableText(
              'plain fallback',
              key: ValueKey('snippet-fallback'),
            ),
          ),
        ),
      ),
    );

    await waitForWebView(tester);
    final channel = fakeWebView.controllers.single.channels['Reader']!;
    channel.onMessageReceived(JavaScriptMessage(message: bridgeHelloMessage()));
    await tester.pump();
    channel.onMessageReceived(
      JavaScriptMessage(
        message: bridgeEventMessage('error', {'message': 'render failed'}),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('snippet-fallback')), findsOneWidget);
    final fallbackOpacity = tester.widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byKey(const ValueKey('snippet-fallback')),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(fallbackOpacity.opacity, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });
}
