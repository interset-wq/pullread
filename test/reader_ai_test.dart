import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/ai/ai_secret_store.dart';
import 'package:pullread/src/ai/ai_settings.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/web_reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'support/bridge_messages.dart';
import 'support/fake_webview_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppPrefs.resetForTest();
    AiSettings.resetForTest();
    AiSecretStore.setBackendForTest(MemoryCredentialBackend());
  });

  tearDown(() {
    AiSettings.resetForTest();
    AiSecretStore.setBackendForTest(null);
    AppPrefs.resetForTest();
  });

  testWidgets('AI actions stay hidden until enabled and respect config', (
    tester,
  ) async {
    final repo = Directory.systemTemp.createTempSync('pullread-reader-ai-');
    addTearDown(() {
      try {
        repo.deleteSync(recursive: true);
      } on Object {
        // Ignore Windows handle-lock errors.
      }
    });
    final notePath = p.join(repo.path, 'demo.md');
    File(notePath).writeAsStringSync('# Hello\n\nSome body text.\n');
    final settings = await AiSettings.load();
    await AppPrefs.load();

    final fakeWebView = installFakeWebViewPlatform();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: WebReaderPage(
            note: NoteFile(
              relativePath: 'demo.md',
              absolutePath: notePath,
              modified: DateTime(2026, 12, 28),
              sizeBytes: File(notePath).lengthSync(),
            ),
            repoRoot: repo.path,
          ),
        ),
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
    send('ready', {'title': 'Hello', 'toc': []});
    await tester.pump();
    await tester.pump();
    expect(
      controller.evaluatedScripts.any(
        (script) => script.contains('setAiEnabled(false)'),
      ),
      isTrue,
    );

    // Disabled: no Summarize in the overflow menu.
    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final disabledValues = [
      for (final item in tester.widgetList<PopupMenuItem<String>>(
        find.byType(PopupMenuItem<String>),
      ))
        item.value,
    ];
    expect(disabledValues, isNot(contains('summarize')));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Selection Explain while disabled shows the enabling hint with action.
    send('selectionAction', {
      'action': 'explain',
      'selection': {
        'quote': 'Some body text.',
        'prefix': '',
        'suffix': '',
        'blockPath': [0],
        'startOffset': 0,
        'endOffset': 15,
        'heading': 'Hello',
        'headingIndex': 0,
        'fraction': 0.0,
      },
    });
    await tester.pump();
    await tester.pump();
    expect(
      find.text('AI assistant is off. Enable it in Settings → AI Assistant.'),
      findsOneWidget,
    );
    expect(find.text('AI assistant is off'), findsNothing);

    // Enabling pushes the state to the WebView and adds Summarize.
    await settings.setEnabled(true);
    await tester.pump();
    await tester.pump();
    expect(
      controller.evaluatedScripts.any(
        (script) => script.contains('setAiEnabled(true)'),
      ),
      isTrue,
    );
    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final enabledValues = [
      for (final item in tester.widgetList<PopupMenuItem<String>>(
        find.byType(PopupMenuItem<String>),
      ))
        item.value,
    ];
    expect(enabledValues, contains('summarize'));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Enabled but no key configured shows localized configuration error.
    send('selectionAction', {
      'action': 'explain',
      'selection': {
        'quote': 'Some body text.',
        'prefix': '',
        'suffix': '',
        'blockPath': [0],
        'startOffset': 0,
        'endOffset': 15,
        'heading': 'Hello',
        'headingIndex': 0,
        'fraction': 0.0,
      },
    });
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Enter an API key in AI settings.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  });
}
