import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ui/tap_feedback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget host({required bool enabled, VoidCallback? onTap}) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: TapFeedbackRegion(
        enabled: enabled,
        onTap: onTap,
        child: const ColoredBox(color: Colors.white, child: SizedBox.expand()),
      ),
    );
  }

  testWidgets('轻点触发一次反馈，关闭开关后不触发', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(enabled: true, onTap: () => taps++));
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);

    await tester.pumpWidget(host(enabled: false, onTap: () => taps++));
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
  });

  testWidgets('拖动滚动、按住过久与多指都不触发反馈', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(enabled: true, onTap: () => taps++));

    final drag = await tester.startGesture(const Offset(100, 100));
    await drag.moveBy(const Offset(0, 60));
    await drag.up();
    await tester.pump();
    expect(taps, 0, reason: '滚动/拖动不应触发点击反馈');

    final hold = await tester.startGesture(const Offset(100, 100));
    await hold.up(timeStamp: const Duration(milliseconds: 700));
    await tester.pump();
    expect(taps, 0, reason: '长按不应触发点击反馈');

    final first = await tester.startGesture(const Offset(100, 100), pointer: 1);
    final second = await tester.startGesture(
      const Offset(200, 100),
      pointer: 2,
    );
    await second.up();
    await first.up();
    await tester.pump();
    expect(taps, 0, reason: '多指手势不应触发点击反馈');
  });

  testWidgets('默认反馈优先走原生 app_feedback 通道', (tester) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(TapFeedback.channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(TapFeedback.channel, null),
    );

    await tester.pumpWidget(host(enabled: true));
    await tester.tapAt(const Offset(100, 100));
    await tester.pump();

    expect(calls.map((c) => c.method), ['tap']);
  });

  testWidgets('原生通道不可用时退回系统触感与点击音', (tester) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(TapFeedback.channel, (call) async {
      throw MissingPluginException('no native handler');
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(TapFeedback.channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(host(enabled: true));
    await tester.tapAt(const Offset(100, 100));
    await tester.pump();

    final haptics = calls
        .where((c) => c.method == 'HapticFeedback.vibrate')
        .toList();
    expect(haptics, hasLength(1));
    expect(haptics.single.arguments, 'HapticFeedbackType.mediumImpact');
    expect(
      calls
          .where((c) => c.method == 'SystemSound.play')
          .map((c) => c.arguments),
      ['SystemSoundType.click'],
    );
  });
}
