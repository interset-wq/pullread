import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/sync_service.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/clone_task.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> nativeCalls;

  setUp(() {
    nativeCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(CloneNotificationChannel.channel, (
      call,
    ) async {
      nativeCalls.add(call);
      return true;
    });
  });

  tearDown(() {
    CloneNotificationChannel.setCancelHandler(null);
    messenger.setMockMethodCallHandler(CloneNotificationChannel.channel, null);
  });

  CloneProgress progress({
    required int received,
    required int total,
    required int bytes,
  }) => CloneProgress(
    receivedObjects: received,
    totalObjects: total,
    receivedBytes: bytes,
  );

  test('进度文案包含百分比、对象数与体积（中英文）', () {
    final full = progress(received: 5, total: 10, bytes: 2048);
    final partial = progress(received: 3, total: 0, bytes: 512);
    expect(
      formatCloneProgress(full, AppStrings.zh),
      '50% · 5 / 10 个对象 · 2.0 KB',
    );
    expect(formatCloneProgress(partial, AppStrings.zh), '3 个对象 · 512 B');
    expect(
      formatCloneProgress(full, AppStrings.en),
      '50% · 5 / 10 objects · 2.0 KB',
    );
    expect(formatCloneProgress(partial, AppStrings.en), '3 objects · 512 B');
  });

  test('后台任务把开始、节流进度、阶段切换与完成同步到原生通知', () async {
    var now = DateTime(2026, 12, 18, 12);
    final controller = CloneTaskController(now: () => now);
    final cancelToken = CloneCancelToken();
    final handle = controller.begin(
      repoName: 'notes',
      cancelToken: cancelToken,
      strings: AppStrings.zh,
    );
    addTearDown(() async {
      await handle.finish(kind: CloneFinishKind.cancelled);
    });

    expect(controller.isCloning, isTrue);
    expect(controller.active!.detail, '连接中…');
    await controller.whenNotificationsSent();
    expect(nativeCalls.map((c) => c.method), ['start']);
    expect(nativeCalls.single.arguments, {
      'repo': 'notes',
      'detail': '连接中…',
      'cancellable': true,
    });

    handle.updateProgress(progress(received: 5, total: 10, bytes: 2048));
    await controller.whenNotificationsSent();
    expect(nativeCalls.last.method, 'update');
    expect(nativeCalls.last.arguments, {
      'repo': 'notes',
      'detail': '50% · 5 / 10 个对象 · 2.0 KB',
      'fraction': 0.5,
      'cancellable': true,
    });

    // 250ms 内的高频进度只刷新应用内状态，不刷屏通知栏
    now = now.add(const Duration(milliseconds: 100));
    handle.updateProgress(progress(received: 6, total: 10, bytes: 3072));
    await controller.whenNotificationsSent();
    expect(nativeCalls.where((c) => c.method == 'update'), hasLength(1));
    expect(controller.active!.detail, startsWith('60%'));

    now = now.add(const Duration(milliseconds: 200));
    handle.updateProgress(progress(received: 7, total: 10, bytes: 4096));
    await controller.whenNotificationsSent();
    expect(nativeCalls.where((c) => c.method == 'update'), hasLength(2));
    expect((nativeCalls.last.arguments as Map)['fraction'], 0.7);

    // 到达 100% 时即使未到节流间隔也立即刷新
    now = now.add(const Duration(milliseconds: 20));
    handle.updateProgress(progress(received: 10, total: 10, bytes: 8192));
    await controller.whenNotificationsSent();
    expect((nativeCalls.last.arguments as Map)['fraction'], 1.0);

    await handle.setStage('正在检出文件…', cancellable: false);
    expect(controller.active!.detail, '正在检出文件…');
    expect(controller.active!.fraction, isNull);
    expect(controller.active!.cancellable, isFalse);
    expect(nativeCalls.last.arguments, {
      'repo': 'notes',
      'detail': '正在检出文件…',
      'fraction': -1.0,
      'cancellable': false,
    });

    await handle.finish(kind: CloneFinishKind.success);
    expect(controller.isCloning, isFalse);
    expect(nativeCalls.last.method, 'finish');
    expect(nativeCalls.last.arguments, {'repo': 'notes', 'kind': 'success'});
  });

  test('通知栏取消回调会触发取消令牌并更新通知', () async {
    final controller = CloneTaskController(now: () => DateTime(2026, 12, 18));
    final cancelToken = CloneCancelToken();
    final handle = controller.begin(
      repoName: 'notes',
      cancelToken: cancelToken,
      strings: AppStrings.zh,
    );
    await controller.whenNotificationsSent();

    const codec = StandardMethodCodec();
    await messenger.handlePlatformMessage(
      CloneNotificationChannel.channel.name,
      codec.encodeMethodCall(const MethodCall('cancel')),
      (_) {},
    );
    await controller.whenNotificationsSent();

    expect(cancelToken.isCancelled, isTrue);
    expect(controller.active!.cancelling, isTrue);
    expect(controller.active!.cancellable, isFalse);
    expect(controller.active!.detail, '正在取消…');
    expect(nativeCalls.last.arguments, {
      'repo': 'notes',
      'detail': '正在取消…',
      'fraction': -1.0,
      'cancellable': false,
    });

    // 取消后进度回调不再覆盖「正在取消…」并保持单次取消
    handle.updateProgress(progress(received: 8, total: 10, bytes: 100));
    await controller.whenNotificationsSent();
    expect(controller.active!.detail, '正在取消…');
    controller.requestCancel();
    expect(controller.active!.detail, '正在取消…');

    await handle.finish(kind: CloneFinishKind.cancelled);
    expect(nativeCalls.last.arguments, {'repo': 'notes', 'kind': 'cancelled'});
  });

  test('阶段已撤销取消按钮时忽略取消请求', () async {
    final controller = CloneTaskController(now: () => DateTime(2026, 12, 18));
    final cancelToken = CloneCancelToken();
    final handle = controller.begin(
      repoName: 'notes',
      cancelToken: cancelToken,
      strings: AppStrings.zh,
    );
    await handle.setStage('正在检出文件…', cancellable: false);
    controller.requestCancel();
    expect(cancelToken.isCancelled, isFalse);
    expect(controller.active!.detail, '正在检出文件…');
    await handle.finish(kind: CloneFinishKind.success);
  });

  test('原生通道不可用时静默降级，任务仍正常结束', () async {
    messenger.setMockMethodCallHandler(CloneNotificationChannel.channel, (
      call,
    ) async {
      throw MissingPluginException('no native handler');
    });
    final controller = CloneTaskController(now: () => DateTime(2026, 12, 18));
    final handle = controller.begin(
      repoName: 'notes',
      cancelToken: CloneCancelToken(),
      strings: AppStrings.zh,
    );
    handle.updateProgress(progress(received: 1, total: 2, bytes: 10));
    await handle.finish(kind: CloneFinishKind.success);
    expect(controller.isCloning, isFalse);
  });

  testWidgets('应用内横幅显示进度并支持取消', (tester) async {
    final controller = CloneTaskController(now: () => DateTime(2026, 12, 18));
    final cancelToken = CloneCancelToken();
    final handle = controller.begin(
      repoName: 'notes',
      cancelToken: cancelToken,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CloneProgressBanner(controller: controller),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('clone-progress-banner')), findsOneWidget);
    expect(find.text('Cloning notes'), findsOneWidget);
    expect(find.text('Connecting…'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    handle.updateProgress(progress(received: 5, total: 10, bytes: 2048));
    await tester.pump();
    expect(find.text('50% · 5 / 10 objects · 2.0 KB'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(cancelToken.isCancelled, isTrue);
    expect(find.text('Cancelling…'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);

    await handle.finish(kind: CloneFinishKind.cancelled);
    await tester.pump();
    expect(find.byKey(const ValueKey('clone-progress-banner')), findsNothing);
  });
}
