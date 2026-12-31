import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/markdown_viewer.dart';
import 'package:pullread/src/ui/reader/web_reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'support/fake_webview_platform.dart';
import 'support/bridge_messages.dart';

/// MarkdownViewerPage 统一路由到 WebView 阅读页：服务端拿到正文，ready
/// 清理加载态并打开初始查找条，不再回退到已删除的原生渲染器。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory repo;
  late NoteFile note;
  late FakeWebViewPlatform fakeWebView;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fakeWebView = installFakeWebViewPlatform();
    repo = Directory.systemTemp.createTempSync('markdown-viewer-test');
    final file = File('${repo.path}${Platform.pathSeparator}demo.md')
      ..writeAsStringSync('# 标题\n\n正文关键词\n');
    note = NoteFile(
      relativePath: 'demo.md',
      absolutePath: file.path,
      modified: file.statSync().modified,
      sizeBytes: file.lengthSync(),
    );
  });

  tearDown(() {
    try {
      if (repo.existsSync()) repo.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  testWidgets('routes Markdown notes to WebReaderPage and opens find query', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: MarkdownViewerPage(
            note: note,
            repoRoot: repo.path,
            initialFindQuery: '正文关键词',
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.byType(WebReaderPage), findsOneWidget);
    final loaded = fakeWebView.loadedUris.single;
    expect(loaded.path, endsWith('/reader/index.html'));
    expect(loaded.queryParameters['path'], 'demo.md');
    final served = await tester.runAsync(() => _fetchNote(loaded));
    expect(served!['markdown'], contains('正文关键词'));

    final channel = fakeWebView.controllers.single.channels['Reader']!;
    channel.onMessageReceived(JavaScriptMessage(message: bridgeHelloMessage()));
    channel.onMessageReceived(
      JavaScriptMessage(
        message: bridgeEventMessage('ready', {
          'title': '演示标题',
          'toc': const <Object?>[],
        }),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('演示标题'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final findField = tester.widget<TextField>(find.byType(TextField));
    expect(findField.decoration?.hintText, '在正文中查找');
    expect(findField.controller?.text, '正文关键词');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  });
}

Future<Map<String, dynamic>?> _fetchNote(Uri loaded) async {
  final token = loaded.pathSegments[1];
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('${loaded.origin}/t/$token/api/note'),
    );
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}
