import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ui/reader/selection_menu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> nativeCalls;

  setUp(() {
    SelectionMenuChannel.debugForceNativeMenu = true;
    nativeCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(SelectionMenuChannel.channel, (
      call,
    ) async {
      nativeCalls.add(call);
      return true;
    });
  });

  tearDown(() {
    SelectionMenuChannel.resetForTest();
    messenger.setMockMethodCallHandler(SelectionMenuChannel.channel, null);
  });

  Future<void> sendAction(String action) async {
    await messenger.handlePlatformMessage(
      SelectionMenuChannel.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('action', action),
      ),
      (_) {},
    );
  }

  test('native selection actions follow the active reader page', () async {
    final actionsA = <String>[];
    final actionsB = <String>[];
    final a = SelectionMenuChannel((action) async => actionsA.add(action));
    final b = SelectionMenuChannel((action) async => actionsB.add(action));

    await a.configure(
      highlightLabel: 'Highlight',
      noteLabel: 'Note',
      enabled: true,
    );
    await sendAction('highlight');
    expect(actionsA, ['highlight']);
    expect(actionsB, isEmpty);

    await b.configure(highlightLabel: '高亮', noteLabel: '批注', enabled: true);
    await sendAction('annotate');
    expect(actionsB, ['annotate']);
    expect(actionsA, ['highlight']);
    expect(nativeCalls.last.arguments, {
      'enabled': true,
      'highlight': '高亮',
      'note': '批注',
    });
  });

  test('background page disabling does not affect the top page', () async {
    final actionsA = <String>[];
    final actionsB = <String>[];
    final a = SelectionMenuChannel((action) async => actionsA.add(action));
    final b = SelectionMenuChannel((action) async => actionsB.add(action));

    await a.configure(highlightLabel: 'H', noteLabel: 'N', enabled: true);
    await b.configure(highlightLabel: 'H', noteLabel: 'N', enabled: true);
    final before = nativeCalls.length;

    // Route A loses modal focus while B remains on top.
    await a.configure(highlightLabel: 'H', noteLabel: 'N', enabled: false);
    expect(nativeCalls, hasLength(before));
    await sendAction('note');
    expect(actionsB, ['note']);
  });

  test(
    'disposing the top page leaves actions working for the page below',
    () async {
      final actionsA = <String>[];
      final actionsB = <String>[];
      final a = SelectionMenuChannel((action) async => actionsA.add(action));
      final b = SelectionMenuChannel((action) async => actionsB.add(action));

      await a.configure(highlightLabel: 'H', noteLabel: 'N', enabled: true);
      await b.configure(highlightLabel: 'H', noteLabel: 'N', enabled: true);
      b.dispose();
      expect(nativeCalls.last.arguments, {'enabled': false});

      // The surviving page re-enables itself when its route becomes current.
      await a.configure(highlightLabel: 'H', noteLabel: 'N', enabled: true);
      await sendAction('highlight');
      expect(actionsA, ['highlight']);
      expect(actionsB, isEmpty);

      // Disposing a background page must not disable the active top page.
      final actionsC = <String>[];
      final c = SelectionMenuChannel((action) async => actionsC.add(action));
      await c.configure(highlightLabel: 'H', noteLabel: 'N', enabled: true);
      final before = nativeCalls.length;
      a.dispose();
      expect(nativeCalls, hasLength(before));
      await sendAction('annotate');
      expect(actionsC, ['annotate']);
      c.dispose();
    },
  );
}
