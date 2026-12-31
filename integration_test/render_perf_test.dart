import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/reader/local_reader_server.dart';
import 'package:pullread/src/ui/reader/web_reader_labels.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// WebView 阅读器基线（阶段 7.7，见 docs/perf.md）。
///
/// 在真机、profile 模式下跑：
/// ```bash
/// flutter drive --profile -d <deviceId> \
///   --driver=test_driver/integration_test.dart \
///   --target=integration_test/render_perf_test.dart
/// ```
///
/// 只看某一档（内存更干净）：
/// ```bash
/// ... --dart-define=PERF_SIZES=2000
/// ```
///
/// 量的四类指标：
/// - coldStartMs：起本地服务 → WebView 加载 → 前端发出 ready 的总墙钟时间；
/// - webLoadMs：loadRequest → ready 的页面加载与首次渲染时间（不含服务启动）；
/// - 滚动帧间隔：页面内 requestAnimationFrame 驱动 40 步滚动，记录 p50/p95/
///   最大间隔与掉帧比例（超过中位帧间隔 1.5 倍记为掉帧）；
/// - 内存：挂载前 / ready 后 / 滚动后的进程 RSS。
///
/// 第一组数字会被冷启动污染，所以先跑一次 300 行热身、不记录。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final sizes = const String.fromEnvironment(
    'PERF_SIZES',
    defaultValue: '500,2000,5000',
  ).split(',').map(int.parse).toList();

  testWidgets(
    'warm up',
    timeout: const Timeout(Duration(minutes: 8)),
    (tester) => _runCase(tester, 300, report: false),
  );

  for (final lineCount in sizes) {
    testWidgets(
      'web reader perf: $lineCount lines',
      timeout: const Timeout(Duration(minutes: 8)),
      (tester) async {
        final row = await _runCase(tester, lineCount, report: true);
        binding.reportData ??= <String, dynamic>{};
        binding.reportData!['perf_$lineCount'] = row;
        // ignore: avoid_print
        print(
          'PERF|${row.entries.map((e) => '${e.key}=${e.value}').join('|')}',
        );
      },
    );
  }
}

Future<Map<String, Object>> _runCase(
  WidgetTester tester,
  int lineCount, {
  required bool report,
}) async {
  final tmp = await Directory.systemTemp.createTemp(
    'pullread_webperf_$lineCount',
  );
  addTearDown(() async {
    try {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    } on Object {
      // 清理失败不影响报告
    }
  });

  final content = buildPerfDocumentLines(lineCount).join('\n');
  final name = 'perf_$lineCount.md';
  final file = File('${tmp.path}${Platform.pathSeparator}$name');
  await file.writeAsString(content);
  final note = NoteFile(
    relativePath: name,
    absolutePath: file.path,
    modified: file.statSync().modified,
    sizeBytes: content.length,
  );

  final rssBefore = ProcessInfo.currentRss;
  final ready = Completer<String>();
  final perf = Completer<Map<String, dynamic>>();

  final coldWatch = Stopwatch()..start();
  final server = await LocalReaderServer.start(
    repoRoot: tmp.path,
    noteRelativePath: note.relativePath,
    markdown: content,
    title: 'Web perf $lineCount',
    ui: webReaderUiLabels(AppStrings.en),
    lang: webReaderLangTag(AppStrings.en),
  );
  addTearDown(server.close);

  final controller = WebViewController();
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  await controller.addJavaScriptChannel(
    'Reader',
    onMessageReceived: (message) {
      if (ready.isCompleted) return;
      try {
        final data = jsonDecode(message.message);
        if (data is Map && data['type'] == 'ready') {
          final title = data['title'];
          ready.complete(title is String ? title : '');
        }
      } on Object {
        // 忽略解码失败的非协议消息
      }
    },
  );
  await controller.addJavaScriptChannel(
    'Perf',
    onMessageReceived: (message) {
      if (perf.isCompleted) return;
      try {
        final data = jsonDecode(message.message);
        if (data is Map) {
          perf.complete(Map<String, dynamic>.from(data));
        }
      } on Object {
        // 忽略解码失败的非协议消息
      }
    },
  );

  final uri = server.documentUri(
    dark: false,
    fontSize: 16,
    lineHeight: 1.75,
    pageMargin: 16,
    fraction: 0,
    heading: -1,
  );

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(body: WebViewWidget(controller: controller)),
    ),
  );
  await tester.pump();

  final loadWatch = Stopwatch()..start();
  await controller.loadRequest(uri);
  final title = await _waitFor(
    tester,
    ready.future,
    const Duration(seconds: 90),
    'WebView ready',
  );
  coldWatch.stop();
  loadWatch.stop();
  final coldStartMs = coldWatch.elapsedMilliseconds;
  final webLoadMs = loadWatch.elapsedMilliseconds;
  expect(title, isNotEmpty);

  final rssAfterLoad = ProcessInfo.currentRss;

  // 验证正文确实渲染进了 WebView，不只是收到 ready 消息。
  final rawChars = await controller.runJavaScriptReturningResult(
    "String(document.getElementById('content').innerText.length)",
  );
  final contentChars =
      int.tryParse(rawChars.toString().replaceAll('"', '')) ?? 0;
  expect(contentChars, greaterThan(lineCount), reason: '正文内容未渲染');

  await controller.runJavaScript(_scrollProbeScript);
  final scroll = await _waitFor(
    tester,
    perf.future,
    const Duration(seconds: 30),
    'scroll frame probe',
  );
  final rssAfterScroll = ProcessInfo.currentRss;

  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();

  double number(String key) => (scroll[key] as num?)?.toDouble() ?? 0;
  final row = <String, Object>{
    'lines': lineCount,
    'docKB': (content.length / 1024).round(),
    'contentChars': contentChars,
    'coldStartMs': coldStartMs,
    'webLoadMs': webLoadMs,
    'scrollFrames': number('frames').round(),
    'scrollP50Ms': double.parse(number('p50').toStringAsFixed(1)),
    'scrollP95Ms': double.parse(number('p95').toStringAsFixed(1)),
    'scrollMaxMs': double.parse(number('max').toStringAsFixed(1)),
    'scrollJankPct': double.parse(number('jankPct').toStringAsFixed(1)),
    'scrollJankThresholdMs': double.parse(
      number('jankThreshold').toStringAsFixed(1),
    ),
    'scrollPx': number('scrollY').round(),
    'rssBeforeMB': (rssBefore / 1024 / 1024).round(),
    'rssAfterLoadMB': (rssAfterLoad / 1024 / 1024).round(),
    'rssAfterScrollMB': (rssAfterScroll / 1024 / 1024).round(),
    'rssDeltaMB': ((rssAfterScroll - rssBefore) / 1024 / 1024).round(),
  };
  if (!report) row['warmup'] = true;
  return row;
}

/// 在真实设备上平台消息通过引擎异步送达，边 pump 边等待 future 完成。
Future<T> _waitFor<T>(
  WidgetTester tester,
  Future<T> future,
  Duration timeout,
  String label,
) async {
  final deadline = DateTime.now().add(timeout);
  var done = false;
  late T value;
  Object? error;
  future.then(
    (v) {
      value = v;
      done = true;
    },
    onError: (Object e) {
      error = e;
      done = true;
    },
  );
  while (!done && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  if (!done) fail('Timed out waiting for $label');
  if (error != null) throw error!;
  return value;
}

/// 在页面内用 requestAnimationFrame 连续滚动 40 步，帧间隔经 Perf 桥回传。
const String _scrollProbeScript = r'''
(function () {
  var frames = [];
  var last = performance.now();
  var steps = 0;
  var total = 40;
  window.scrollTo(0, 0);
  function tick(now) {
    if (steps > 0) frames.push(now - last);
    last = now;
    steps++;
    window.scrollBy(0, 180);
    if (steps < total) {
      requestAnimationFrame(tick);
    } else {
      var sorted = frames.slice().sort(function (a, b) { return a - b; });
      function at(p) {
        return sorted[Math.round((sorted.length - 1) * p)] || 0;
      }
      // 掉帧按当前刷新率判定：超过中位帧间隔 1.5 倍（60Hz 下约 25ms）。
      var threshold = (at(0.5) || 16.67) * 1.5;
      var over = 0;
      for (var i = 0; i < frames.length; i++) {
        if (frames[i] > threshold) over++;
      }
      if (window.Perf && typeof window.Perf.postMessage === 'function') {
        window.Perf.postMessage(JSON.stringify({
          frames: frames.length,
          p50: at(0.5),
          p95: at(0.95),
          max: sorted[sorted.length - 1] || 0,
          jankPct: frames.length ? over * 100 / frames.length : 0,
          jankThreshold: threshold,
          scrollY: window.scrollY || 0
        }));
      }
    }
  }
  requestAnimationFrame(tick);
})();
''';

/// 生成长文样本：标题 / 段落 / 列表 / 围栏代码 / 表格 / 折叠块，
/// 行数受控。不含 Mermaid 与图片（它们有独立的按需加载路径）。
List<String> buildPerfDocumentLines(int targetLines) {
  final lines = <String>[
    '# WebView 渲染性能样本（$targetLines 行）',
    '',
    'PERF-TOP-MARKER 这一段用于判断正文是否已经渲染出来。',
    '',
  ];
  var section = 0;
  while (lines.length < targetLines) {
    section++;
    lines
      ..add('## 第 $section 节 · 一个长度接近真实笔记的标题')
      ..add('');
    for (var p = 1; p <= 5 && lines.length < targetLines; p++) {
      lines
        ..add(
          '这是第 $section 节的第 $p 段正文，用来模拟真实笔记里的中文长段落，'
          '包含行内代码 `flutter analyze` 与**加粗**、*斜体* 和公式 \$E=mc^2\$。',
        )
        ..add('')
        ..add('A mixed paragraph with English words and 中文，用来测中英混排的行高与断行。')
        ..add('');
    }
    if (section % 4 == 0 && lines.length < targetLines) {
      lines
        ..add('```dart')
        ..add('Future<void> section$section() async {')
        ..add('  final value = await compute(_work, $section);')
        ..add('  debugPrint(value);')
        ..add('}')
        ..add('```')
        ..add('');
    }
    if (section % 6 == 0 && lines.length < targetLines) {
      lines
        ..add('| 字段 | 说明 | 示例 |')
        ..add('| --- | --- | --- |')
        ..add('| id | 编号 | $section |')
        ..add('| name | 名称 | 性能样本 |')
        ..add('');
    }
    if (section % 9 == 0 && lines.length < targetLines) {
      lines
        ..add('<details><summary>展开一段说明</summary>')
        ..add('')
        ..add('折叠块内部的正文，用于验证 details 的渲染成本。')
        ..add('')
        ..add('</details>')
        ..add('');
    }
    if (section % 8 == 0 && lines.length < targetLines) {
      lines
        ..add('- 列表项 A：一个条目')
        ..add('- 列表项 B：另一个条目')
        ..add('- 列表项 C：带 `code` 的条目')
        ..add('');
    }
  }
  return lines;
}
