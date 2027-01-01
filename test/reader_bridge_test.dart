import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ui/reader/reader_bridge.dart';

void main() {
  test(
    'ReaderBridge decodes package events and ignores malformed messages',
    () async {
      final scripts = <String>[];
      final bridge = ReaderBridge(
        evaluate: (script) async => scripts.add(script),
      );
      final events = <ReaderPageEvent>[];
      final sub = bridge.events.listen(events.add);
      addTearDown(() async {
        await sub.cancel();
        await bridge.dispose();
      });

      bridge.handleMessage(
        jsonEncode({
          'kind': 'hello',
          'runtime': 'test-runtime',
          'protocolMin': 1,
          'protocolMax': 1,
          'capabilities': ['cancel'],
        }),
      );
      await bridge.ready;
      expect(scripts.single, contains('welcome'));
      expect(scripts.single, contains('webview-content-kit-dart/1.0.0'));
      expect(scripts.single, contains('__webviewContentKitReceive'));

      bridge.handleMessage(
        jsonEncode({
          'kind': 'event',
          'v': 1,
          'event': 'scroll',
          'data': {'fraction': 0.5, 'manual': true, 'direction': 'down'},
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.single.type, 'scroll');
      expect(events.single.data['fraction'], 0.5);
      expect(events.single.data['direction'], 'down');

      bridge.handleMessage('not-json');
      bridge.handleMessage(jsonEncode({'kind': 'event', 'v': 1, 'event': ''}));
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
    },
  );

  test(
    'ReaderBridge surfaces events with empty data for non-map payloads',
    () async {
      final bridge = ReaderBridge(evaluate: (_) async {});
      addTearDown(bridge.dispose);
      final future = bridge.events.first;
      bridge.handleMessage(
        jsonEncode({
          'kind': 'hello',
          'runtime': 'test-runtime',
          'protocolMin': 1,
          'protocolMax': 1,
          'capabilities': const [],
        }),
      );
      await bridge.ready;
      bridge.handleMessage(
        jsonEncode({
          'kind': 'event',
          'v': 1,
          'event': 'contentTap',
          'data': null,
        }),
      );
      final event = await future;
      expect(event.type, 'contentTap');
      expect(event.data, isEmpty);
    },
  );
}
