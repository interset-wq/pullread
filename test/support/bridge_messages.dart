import 'dart:convert';

/// Simulates the page runtime's hello handshake message.
String bridgeHelloMessage() => jsonEncode({
  'kind': 'hello',
  'runtime': 'test-webview-content-kit/0.4.0',
  'protocolMin': 1,
  'protocolMax': 1,
  'capabilities': ['cancel'],
});

/// Simulates a page-side bridge event message.
String bridgeEventMessage(String event, Map<String, Object?> data) =>
    jsonEncode({'kind': 'event', 'v': 1, 'event': event, 'data': data});
