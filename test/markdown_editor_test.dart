import 'dart:convert';
import 'dart:io';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/local/local_folder_service.dart';
import 'package:pullread/src/ui/markdown_editor.dart';
import 'package:pullread/src/utils/text_encoding.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'support/fake_webview_platform.dart';
import 'support/bridge_messages.dart';

/// 本地 Markdown 编辑器：保存写镜像、写回失败进入 pending、未保存离开提醒。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory root;
  late File file;
  late FakeWebViewPlatform fakeWebView;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fakeWebView = installFakeWebViewPlatform();
    root = Directory.systemTemp.createTempSync('editor-test');
    file = File('${root.path}${Platform.pathSeparator}note.md')
      ..writeAsStringSync('# 原标题\n\n正文');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  Future<void> pumpEditor(WidgetTester tester) async {
    final editor = MarkdownEditorPage(
      filePath: file.path,
      mirrorRoot: root.path,
      displayTitle: 'note',
      relativePath: 'note.md',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => editor),
                ),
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

  testWidgets('save writes the mirror and records a pending write-back', (
    tester,
  ) async {
    await pumpEditor(tester);

    await tester.enterText(find.byType(TextField), '# 新标题\n\n改过的正文');
    // 保存会真实写文件：用 runAsync 等 IO 完成，pump 只推进动画
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(file.readAsStringSync(), contains('改过的正文'));
    // 没有授权文件夹记录时写回源侧必失败：镜像已保存，但必须记账，
    // 否则下次增量同步会用源侧旧内容覆盖镜像
    expect(LocalFolderService.pendingCount(root.path), 1);
    expect(find.textContaining('写回原文件夹失败'), findsOneWidget);
  });

  testWidgets('leaving with unsaved changes asks first', (tester) async {
    await pumpEditor(tester);
    await tester.enterText(find.byType(TextField), '未保存的改动');
    await tester.pump();

    final ctx = tester.element(find.byType(MarkdownEditorPage));
    await Navigator.of(ctx).maybePop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('未保存的修改'), findsOneWidget);

    await tester.tap(find.text('继续编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MarkdownEditorPage), findsOneWidget);
  });

  testWidgets('opens GBK notes and keeps GBK when saving', (tester) async {
    file.writeAsBytesSync(gbk.encode('# 原标题\n\n正文'));
    await pumpEditor(tester);
    expect(find.textContaining('原标题'), findsWidgets);

    await tester.enterText(find.byType(TextField), '# 新标题\n\n改过的正文');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final saved = file.readAsBytesSync();
    expect(isUtf8Bytes(saved), isFalse, reason: 'GBK 原文件不应被改成 UTF-8');
    expect(gbk.decode(saved), contains('改过的正文'));
  });

  testWidgets('opens UTF-16 notes and keeps UTF-16 when saving', (
    tester,
  ) async {
    file.writeAsBytesSync(_utf16Le('# 原标题\n\n正文'));
    await pumpEditor(tester);
    expect(find.textContaining('原标题'), findsWidgets);

    await tester.enterText(find.byType(TextField), '# 新标题\n\n改过的正文');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final saved = file.readAsBytesSync();
    expect(saved.take(2), [0xFF, 0xFE], reason: 'UTF-16LE BOM 应保留');
    expect(decodeTextBytes(saved), contains('改过的正文'));
  });

  testWidgets('opens CRLF notes and preserves CRLF when saving', (
    tester,
  ) async {
    file.writeAsBytesSync(utf8.encode('# Title\r\n\r\nBody\r\n'));
    await pumpEditor(tester);

    final source = find.byKey(const ValueKey('editor-source-field'));
    final controller = tester.widget<TextField>(source).controller!;
    expect(controller.text, '# Title\n\nBody\n');

    await tester.enterText(source, '# Title\n\nChanged line\n');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final saved = utf8.decode(file.readAsBytesSync());
    expect(saved, '# Title\r\n\r\nChanged line\r\n');
  });

  testWidgets('format dialog converts encoding and line endings on save', (
    tester,
  ) async {
    file.writeAsBytesSync(utf8.encode('# Title\n\nBody'));
    await pumpEditor(tester);

    await tester.tap(find.byTooltip('编码与换行符'));
    await tester.pumpAndSettle();
    expect(find.text('编码与换行符'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('editor-encoding-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('UTF-8 BOM').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('editor-line-ending-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CRLF').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.text('编码或换行符已更改，保存后生效'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('editor-source-field')),
      '# 标题\n\n正文',
    );
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final saved = file.readAsBytesSync();
    expect(saved.take(3), [0xEF, 0xBB, 0xBF]);
    final text = decodeTextBytes(saved);
    expect(text, startsWith('# 标题\r\n'));
    expect(text, contains('正文'));
  });

  testWidgets('preview toggle renders unsaved Markdown in WebView', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.enterText(
      find.byKey(const ValueKey('editor-source-field')),
      '# 未保存标题\n\n```dart\nprint(1);\n```',
    );
    await tester.pump();

    await tester.tap(find.byTooltip('预览'));
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(
      find.byKey(const ValueKey('editor-preview-webview')),
      findsOneWidget,
    );

    final loaded = fakeWebView.loadedUris.single;
    expect(loaded.path, endsWith('/reader/index.html'));
    expect(loaded.queryParameters['path'], 'note.md');
    final serverNote = await tester.runAsync(() => _fetchNote(loaded));
    expect(serverNote!['markdown'], contains('未保存标题'));
    expect(serverNote['markdown'], contains('print(1);'));

    final controller = fakeWebView.controllers.single;
    final channel = controller.channels['Reader']!;
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    channel.onMessageReceived(JavaScriptMessage(message: bridgeHelloMessage()));
    channel.onMessageReceived(
      JavaScriptMessage(
        message: bridgeEventMessage('ready', {
          'title': '未保存标题',
          'toc': const <Object?>[],
        }),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);

    channel.onMessageReceived(
      JavaScriptMessage(
        message: bridgeEventMessage('copy', {'text': 'print(1);'}),
      ),
    );
    await tester.pump();
    expect(
      calls.any(
        (call) =>
            call.method == 'Clipboard.setData' &&
            (call.arguments as Map)['text'] == 'print(1);',
      ),
      isTrue,
    );

    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-preview-webview')), findsNothing);
  });

  testWidgets('preview uses latest editor text after returning to edit', (
    tester,
  ) async {
    await pumpEditor(tester);

    await tester.tap(find.byTooltip('预览'));
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    expect(fakeWebView.loadedUris, hasLength(1));

    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('editor-source-field')),
      '# 第二次预览\n\n新正文',
    );
    await tester.pump();

    await tester.tap(find.byTooltip('预览'));
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    expect(fakeWebView.loadedUris, hasLength(2));
    final secondNote = await tester.runAsync(
      () => _fetchNote(fakeWebView.loadedUris.last),
    );
    expect(secondNote!['markdown'], contains('第二次预览'));
    expect(secondNote['markdown'], contains('新正文'));

    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
  });

  testWidgets('find and replace works in the source editor', (tester) async {
    file.writeAsStringSync('# 标题\n\n查找 查找\n第二个查找\n');
    await pumpEditor(tester);
    final source = find.byKey(const ValueKey('editor-source-field'));
    final controller = tester.widget<TextField>(source).controller!;

    await tester.tap(find.byTooltip('查找替换'));
    await tester.pump();
    expect(find.byKey(const ValueKey('editor-find-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-replace-field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('editor-find-field')),
      '查找',
    );
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
    final first = controller.text.indexOf('查找');
    expect(controller.selection.start, first);
    expect(controller.selection.end, first + 2);

    await tester.tap(find.byTooltip('下一处'));
    await tester.pump();
    expect(find.text('2/3'), findsOneWidget);
    final second = controller.text.indexOf('查找', first + 1);
    expect(controller.selection.start, second);

    await tester.enterText(
      find.byKey(const ValueKey('editor-replace-field')),
      '替换',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '替换'));
    await tester.pump();
    expect(controller.text, contains('查找 替换'));
    // 替换后跳到下一处（第三处命中变成当前第 2 处）。
    expect(find.text('2/2'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '全部替换'));
    await tester.pump();
    expect(controller.text, isNot(contains('查找')));
    expect(controller.text, '# 标题\n\n替换 替换\n第二个替换\n');
    expect(find.text('无匹配'), findsOneWidget);
    expect(find.text('已替换 2 处'), findsWidgets);
  });

  testWidgets('find supports case-sensitive toggle', (tester) async {
    file.writeAsStringSync('Alpha alpha ALPHA\n');
    await pumpEditor(tester);
    await tester.tap(find.byTooltip('查找替换'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('editor-find-field')),
      'alpha',
    );
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);

    await tester.tap(find.byTooltip('区分大小写'));
    await tester.pump();
    expect(find.text('1/1'), findsOneWidget);
  });

  testWidgets('tag picker writes front matter tags into the editor', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('编辑标签'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('tag-picker-add')),
      'flutter',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tag-picker-add-button')));
    await tester.pump();
    expect(find.byType(FilterChip), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('tag-picker-add')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.tap(find.byKey(const ValueKey('tag-picker-save')));
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(find.byType(FilterChip), findsNothing);

    final source = find.byKey(const ValueKey('editor-source-field'));
    final controller =
        tester.widget<TextField>(source).controller!
            as MarkdownEditingController;
    expect(controller.text, startsWith('---\ntags: [flutter]\n---\n# 原标题'));

    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      file.readAsStringSync(),
      startsWith('---\ntags: [flutter]\n---\n# 原标题'),
    );
  });

  testWidgets('source editor highlights Markdown tokens', (tester) async {
    file.writeAsStringSync('# 标题\n\n**粗体** 和 `code`\n');
    await pumpEditor(tester);
    final source = find.byKey(const ValueKey('editor-source-field'));
    final controller =
        tester.widget<TextField>(source).controller!
            as MarkdownEditingController;
    final context = tester.element(source);

    final span = controller.buildTextSpan(
      context: context,
      style: const TextStyle(fontSize: 14),
      withComposing: false,
    );
    final leaves = _leafSpans(span);
    expect(leaves.map((s) => s.text).join(), controller.text);
    final sectionColor = githubTheme['section']!.color;
    expect(
      leaves.any((s) => s.style?.color == sectionColor),
      isTrue,
      reason: 'Markdown 标题应有高亮颜色',
    );
  });

  testWidgets('highlight controller falls back for composing and large text', (
    tester,
  ) async {
    // 用最小 MaterialApp 提供 Theme context（不依赖页面）。
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final composing = MarkdownEditingController(text: 'ni hao');
    composing.value = const TextEditingValue(
      text: 'ni hao',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 0, end: 2),
    );
    final composingSpan = composing.buildTextSpan(
      context: ctx,
      style: const TextStyle(fontSize: 14),
      withComposing: true,
    );
    final composingLeaves = _leafSpans(composingSpan);
    expect(composingLeaves.map((s) => s.text).join(), 'ni hao');
    expect(
      composingLeaves.any(
        (s) => s.style?.decoration == TextDecoration.underline,
      ),
      isTrue,
    );
    composing.dispose();

    final longText = '# ${'a' * MarkdownEditingController.maxHighlightLength}';
    final large = MarkdownEditingController(text: longText);
    final largeSpan = large.buildTextSpan(
      context: ctx,
      style: const TextStyle(fontSize: 14),
      withComposing: false,
    );
    expect(_leafSpans(largeSpan).map((s) => s.text).join(), longText);
    large.dispose();

    expect(findEditorMatches('a A a', 'a').length, 3);
    expect(findEditorMatches('a A a', 'a', caseSensitive: true).length, 2);
    expect(findEditorMatches('abc', ''), isEmpty);
    expect(
      findEditorMatches('method1 method10', 'method1', wholeWord: true).length,
      1,
    );
    expect(findEditorMatches('中文附带关键词测试', '关键词', wholeWord: true).length, 1);
  });
}

List<TextSpan> _leafSpans(TextSpan root) {
  final out = <TextSpan>[];
  void visit(InlineSpan span) {
    if (span is! TextSpan) return;
    if (span.text != null && span.text!.isNotEmpty) out.add(span);
    span.children?.forEach(visit);
  }

  visit(root);
  return out;
}

/// 带 BOM 的 UTF-16LE 字节。
List<int> _utf16Le(String text) => [
  0xFF,
  0xFE,
  for (final unit in text.codeUnits) ...[unit & 0xFF, unit >> 8],
];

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
