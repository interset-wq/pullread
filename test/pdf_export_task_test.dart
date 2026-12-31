import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/export/pdf_export.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/pdf_export_task.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> taskCalls;
  late List<MethodCall> exporterCalls;

  setUp(() {
    taskCalls = <MethodCall>[];
    exporterCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(PdfTaskNotificationChannel.channel, (
      call,
    ) async {
      taskCalls.add(call);
      return true;
    });
    messenger.setMockMethodCallHandler(PdfExporter.channel, (call) async {
      exporterCalls.add(call);
      return true;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(
      PdfTaskNotificationChannel.channel,
      null,
    );
    messenger.setMockMethodCallHandler(PdfExporter.channel, null);
  });

  test('formats render and print progress in English and Chinese', () {
    const prepare = PdfExportProgress(stage: 'prepare');
    const preparing = PdfExportProgress(stage: 'book', done: 0, total: 12);
    const chapter = PdfExportProgress(stage: 'book', done: 3, total: 12);
    const note = PdfExportProgress(stage: 'note');
    const print = PdfExportProgress(stage: 'print');

    expect(formatPdfProgress(prepare, AppStrings.en), 'Preparing document…');
    expect(
      formatPdfProgress(preparing, AppStrings.en),
      'Preparing 12 chapters…',
    );
    expect(
      formatPdfProgress(chapter, AppStrings.en),
      'Rendering chapter 3 / 12',
    );
    expect(formatPdfProgress(note, AppStrings.en), 'Rendering note…');
    expect(formatPdfProgress(print, AppStrings.en), 'Writing PDF pages…');

    expect(formatPdfProgress(prepare, AppStrings.zh), '正在准备文档…');
    expect(formatPdfProgress(preparing, AppStrings.zh), '正在准备 12 章…');
    expect(formatPdfProgress(chapter, AppStrings.zh), '正在渲染第 3 / 12 章');
    expect(formatPdfProgress(note, AppStrings.zh), '正在渲染笔记…');
    expect(formatPdfProgress(print, AppStrings.zh), '正在写入 PDF 页面…');
  });

  test('syncs start, throttled progress, stage changes and finish', () async {
    var now = DateTime(2026, 12, 27, 12);
    final controller = PdfExportTaskController(now: () => now);
    final handle = controller.begin(title: 'Handbook', strings: AppStrings.en);
    addTearDown(() async {
      await handle.finish(kind: PdfExportFinishKind.cancelled);
    });

    expect(controller.isExporting, isTrue);
    expect(controller.active!.detail, 'Preparing document…');
    await controller.whenNotificationsSent();
    expect(taskCalls.map((c) => c.method), ['start']);
    expect(taskCalls.single.arguments, {
      'title': 'Handbook',
      'notificationTitle': 'Exporting Handbook',
      'detail': 'Preparing document…',
      'fraction': -1.0,
      'cancellable': true,
      'channelName': 'PDF export progress',
      'cancelLabel': 'Cancel',
      'cancellingDetail': 'Cancelling…',
    });

    handle.updateProgress(
      const PdfExportProgress(stage: 'book', done: 0, total: 10),
    );
    await controller.whenNotificationsSent();
    expect(taskCalls.last.method, 'update');
    expect(taskCalls.last.arguments, {
      'title': 'Handbook',
      'notificationTitle': 'Exporting Handbook',
      'detail': 'Preparing 10 chapters…',
      'fraction': 0.0,
      'cancellable': true,
    });

    // Updates within 250ms only refresh the in-app state.
    handle.updateProgress(
      const PdfExportProgress(stage: 'book', done: 4, total: 10),
    );
    await controller.whenNotificationsSent();
    expect(controller.active!.detail, 'Rendering chapter 4 / 10');
    expect(taskCalls.where((c) => c.method == 'update'), hasLength(1));

    now = now.add(const Duration(milliseconds: 300));
    handle.updateProgress(
      const PdfExportProgress(stage: 'book', done: 5, total: 10),
    );
    await controller.whenNotificationsSent();
    expect(taskCalls.where((c) => c.method == 'update'), hasLength(2));
    expect(
      (taskCalls.last.arguments as Map)['detail'],
      'Rendering chapter 5 / 10',
    );
    expect((taskCalls.last.arguments as Map)['fraction'], 0.5);

    // Switching to the indeterminate print stage refreshes immediately.
    now = now.add(const Duration(milliseconds: 20));
    handle.updateProgress(const PdfExportProgress(stage: 'print'));
    await controller.whenNotificationsSent();
    expect(taskCalls.where((c) => c.method == 'update'), hasLength(3));
    expect((taskCalls.last.arguments as Map)['detail'], 'Writing PDF pages…');
    expect((taskCalls.last.arguments as Map)['fraction'], -1.0);

    await handle.finish(
      kind: PdfExportFinishKind.success,
      resultTitle: 'PDF ready: Handbook',
      resultText: 'Tap to open PullRead and share',
    );
    expect(controller.isExporting, isFalse);
    expect(taskCalls.last.method, 'finish');
    expect(taskCalls.last.arguments, {
      'title': 'Handbook',
      'kind': 'success',
      'resultTitle': 'PDF ready: Handbook',
      'resultText': 'Tap to open PullRead and share',
    });
  });

  test('in-app cancel marks cancelling and invokes native cancel', () async {
    final controller = PdfExportTaskController(
      now: () => DateTime(2026, 12, 27),
    );
    final handle = controller.begin(title: 'Book', strings: AppStrings.en);
    await controller.whenNotificationsSent();

    controller.requestCancel();
    await controller.whenNotificationsSent();

    expect(handle.isCancelled, isTrue);
    expect(controller.active!.cancelling, isTrue);
    expect(controller.active!.cancellable, isFalse);
    expect(controller.active!.detail, 'Cancelling…');
    expect(exporterCalls.map((c) => c.method), ['cancel']);
    expect((taskCalls.last.arguments as Map)['cancellable'], isFalse);
    expect((taskCalls.last.arguments as Map)['fraction'], -1.0);

    // Late progress and repeated cancels do not override the state.
    handle.updateProgress(
      const PdfExportProgress(stage: 'book', done: 1, total: 5),
    );
    controller.requestCancel();
    expect(controller.active!.detail, 'Cancelling…');
    expect(exporterCalls.where((c) => c.method == 'cancel'), hasLength(1));

    await handle.finish(kind: PdfExportFinishKind.cancelled);
    expect(taskCalls.last.method, 'finish');
    expect((taskCalls.last.arguments as Map)['kind'], 'cancelled');
  });

  test('missing notification plugin silently degrades the task', () async {
    messenger.setMockMethodCallHandler(PdfTaskNotificationChannel.channel, (
      call,
    ) async {
      throw MissingPluginException('no native handler');
    });
    final controller = PdfExportTaskController(
      now: () => DateTime(2026, 12, 27),
    );
    final handle = controller.begin(title: 'Book', strings: AppStrings.en);
    handle.updateProgress(const PdfExportProgress(stage: 'print'));
    await controller.whenNotificationsSent();
    expect(controller.isExporting, isTrue);
    await handle.finish(kind: PdfExportFinishKind.success);
    expect(controller.isExporting, isFalse);
  });

  testWidgets('app-wide banner shows progress and cancels', (tester) async {
    final controller = PdfExportTaskController(
      now: () => DateTime(2026, 12, 27),
    );
    final handle = controller.begin(title: 'Handbook', strings: AppStrings.en);
    handle.updateProgress(
      const PdfExportProgress(stage: 'book', done: 3, total: 8),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PdfExportProgressBanner(controller: controller),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('pdf-export-banner')), findsOneWidget);
    expect(find.text('Exporting Handbook'), findsOneWidget);
    expect(find.text('Rendering chapter 3 / 8'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('Cancelling…'), findsOneWidget);
    expect(exporterCalls.map((c) => c.method), contains('cancel'));

    await handle.finish(kind: PdfExportFinishKind.cancelled);
    await tester.pump();
    expect(find.byKey(const ValueKey('pdf-export-banner')), findsNothing);
  });
}
