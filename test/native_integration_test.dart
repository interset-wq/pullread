import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/platforms/native_integration.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(NativeIntegration.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('parses shortcut actions and serializes widget payloads', () {
    expect(
      parseNativeShortcutAction('continue'),
      NativeShortcutAction.continueReading,
    );
    expect(
      parseNativeShortcutAction('bookshelf'),
      NativeShortcutAction.bookshelf,
    );
    expect(parseNativeShortcutAction('search'), NativeShortcutAction.search);
    expect(parseNativeShortcutAction('updates'), NativeShortcutAction.updates);
    expect(parseNativeShortcutAction('unknown'), isNull);
    expect(parseNativeShortcutAction(null), isNull);

    const item = NativeShortcutItem(
      action: NativeShortcutAction.continueReading,
      label: 'Continue reading',
      description: 'Pick up where you left off',
    );
    expect(item.toJson(), {
      'id': 'continue',
      'label': 'Continue reading',
      'description': 'Pick up where you left off',
    });

    const payload = NativeWidgetPayload(
      header: 'PullRead · Continue reading',
      title: '02-组件与生命周期.md',
      subtitle: 'math · 50% read',
      progress: 0.5,
    );
    expect(payload.toJson(), {
      'header': 'PullRead · Continue reading',
      'title': '02-组件与生命周期.md',
      'subtitle': 'math · 50% read',
      'progress': 0.5,
      'action': 'continue',
      'coverBase': '#1F6F54',
      'coverSecond': '#15523E',
      'coverAccent': '#F5B301',
      'coverInitial': '?',
      'cta': '',
    });
    const hidden = NativeWidgetPayload(
      header: 'h',
      title: 't',
      subtitle: 's',
      progress: double.nan,
    );
    expect(hidden.toJson()['progress'], -1.0);
    const negative = NativeWidgetPayload(
      header: 'h',
      title: 't',
      subtitle: 's',
      progress: -0.5,
    );
    expect(negative.toJson()['progress'], -1.0);
  });

  test(
    'forwards native calls, pending actions and deduplicates sync',
    () async {
      final calls = <MethodCall>[];
      Object? pending = 'bookshelf';
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'getPendingAction':
            final out = pending;
            pending = null;
            return out;
          case 'setShortcuts':
          case 'updateWidget':
            return true;
        }
        return null;
      });

      final integration = NativeIntegration(channel: channel);
      integration.attach();
      addTearDown(integration.resetForTest);

      expect(
        await integration.takePendingAction(),
        NativeShortcutAction.bookshelf,
      );
      expect(await integration.takePendingAction(), isNull);
      expect(
        calls.where((call) => call.method == 'getPendingAction'),
        hasLength(2),
      );

      final shortcuts = const [
        NativeShortcutItem(
          action: NativeShortcutAction.bookshelf,
          label: 'Bookshelf',
        ),
        NativeShortcutItem(
          action: NativeShortcutAction.search,
          label: 'Search',
        ),
      ];
      const widget = NativeWidgetPayload(
        header: 'PullRead · Continue reading',
        title: 'Note.md',
        subtitle: 'repo · 25% read',
        progress: 0.25,
      );
      await integration.sync(shortcuts: shortcuts, widget: widget);
      await integration.sync(shortcuts: shortcuts, widget: widget);
      expect(
        calls.where((call) => call.method == 'setShortcuts'),
        hasLength(1),
      );
      expect(
        calls.where((call) => call.method == 'updateWidget'),
        hasLength(1),
      );
      final shortcutCall = calls.firstWhere(
        (call) => call.method == 'setShortcuts',
      );
      expect(shortcutCall.arguments, {
        'shortcuts': [
          {'id': 'bookshelf', 'label': 'Bookshelf'},
          {'id': 'search', 'label': 'Search'},
        ],
      });

      await integration.sync(
        shortcuts: shortcuts,
        widget: const NativeWidgetPayload(
          header: 'PullRead · Continue reading',
          title: 'Next.md',
          subtitle: 'repo · 5% read',
          progress: 0.05,
        ),
      );
      expect(
        calls.where((call) => call.method == 'updateWidget'),
        hasLength(2),
      );

      final nextAction = integration.actions.first;
      await messenger.handlePlatformMessage(
        NativeIntegration.channelName,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onAction', 'updates'),
        ),
        (_) {},
      );
      expect(await nextAction, NativeShortcutAction.updates);
    },
  );

  test('falls back silently when the native channel is unavailable', () async {
    messenger.setMockMethodCallHandler(channel, null);
    final integration = NativeIntegration(channel: channel);
    await integration.sync(
      shortcuts: const [
        NativeShortcutItem(
          action: NativeShortcutAction.bookshelf,
          label: 'Bookshelf',
        ),
      ],
      widget: const NativeWidgetPayload(header: 'h', title: 't', subtitle: 's'),
    );
    expect(await integration.takePendingAction(), isNull);
  });
}
