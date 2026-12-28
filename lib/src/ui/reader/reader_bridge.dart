import 'dart:async';

import 'package:webview_content_kit/webview_content_kit.dart';

/// One page-side event forwarded by [ReaderBridge].
class ReaderPageEvent {
  const ReaderPageEvent(this.type, this.data);

  final String type;
  final Map<String, Object?> data;
}

/// Thin Flutter adapter over the published `webview_content_kit` bridge.
///
/// It wires a [BridgeEndpoint] to the WebView JavaScript channel and exposes
/// page events as typed [ReaderPageEvent]s. Host-to-page commands still call
/// the bundled `window.reader` API through `runJavaScript`; the message
/// transport and handshake are owned by the package runtime.
class ReaderBridge {
  ReaderBridge({
    required Future<void> Function(String script) evaluate,
    this.channelName = 'Reader',
  }) {
    _endpoint = BridgeEndpoint(
      transport: ScriptBridgeTransport(
        evaluate: evaluate,
        receiveName: __receiveName,
      ),
    );
    _subscription = _endpoint.events.listen(_handleEvent);
  }

  static const String __receiveName = '__webviewContentKitReceive';

  final String channelName;
  late final BridgeEndpoint _endpoint;
  late final StreamSubscription<BridgeEvent> _subscription;
  final StreamController<ReaderPageEvent> _events =
      StreamController<ReaderPageEvent>.broadcast(sync: true);

  Stream<ReaderPageEvent> get events => _events.stream;

  Future<BridgeSession> get ready => _endpoint.ready;

  void handleMessage(String message) {
    _endpoint.handleMessage(message);
  }

  void _handleEvent(BridgeEvent event) {
    final raw = event.data;
    final data = raw is Map
        ? <String, Object?>{
            for (final entry in raw.entries) entry.key.toString(): entry.value,
          }
        : const <String, Object?>{};
    if (!_events.isClosed) _events.add(ReaderPageEvent(event.event, data));
  }

  Future<void> dispose() async {
    await _subscription.cancel();
    await _endpoint.dispose();
    await _events.close();
  }
}
