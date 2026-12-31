import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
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
  });

  tearDown(() {
    AppPrefs.resetForTest();
  });

  Future<List<String>> pumpReaderAndReady(
    WidgetTester tester, {
    required Map<String, Object> prefs,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    AppPrefs.resetForTest();
    await AppPrefs.load();
    final repo = Directory.systemTemp.createTempSync('pullread-table-wrap-');
    addTearDown(() {
      try {
        repo.deleteSync(recursive: true);
      } on Object {
        // Ignore Windows handle-lock errors.
      }
    });
    final notePath = p.join(repo.path, 'demo.md');
    File(notePath)
        .writeAsStringSync('# Table\n\n| A | B |\n| - | - |\n| 1 | 2 |\n');
    final fakeWebView = installFakeWebViewPlatform();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: WebReaderPage(
            note: NoteFile(
              relativePath: 'demo.md',
              absolutePath: notePath,
              modified: DateTime(2026, 12, 30),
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
    channel.onMessageReceived(JavaScriptMessage(message: bridgeHelloMessage()));
    channel.onMessageReceived(
      JavaScriptMessage(
        message: bridgeEventMessage('ready', {'title': 'Table', 'toc': []}),
      ),
    );
    await tester.pump();
    await tester.pump();
    return controller.evaluatedScripts;
  }

  testWidgets('wide table setting off sends setWideTable(false)', (
    tester,
  ) async {
    final scripts = await pumpReaderAndReady(
      tester,
      prefs: const {'wideTable': false},
    );
    expect(
      scripts.any((script) => script.contains('setWideTable(false)')),
      isTrue,
      reason: scripts.join('\n'),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wide table setting defaults to scroll mode', (tester) async {
    final scripts = await pumpReaderAndReady(tester, prefs: const {});
    expect(
      scripts.any((script) => script.contains('setWideTable(true)')),
      isTrue,
      reason: scripts.join('\n'),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
