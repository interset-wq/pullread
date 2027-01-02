import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ai_types.dart';

/// Provider-independent streaming chat interface.
abstract class AiProvider {
  Stream<String> streamChat({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    AiCancellation? cancellation,
    String? sessionId,
  });

  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
    String? sessionId,
  });

  /// Fetches the models advertised by the provider's `/models` endpoint.
  Future<List<AiModelInfo>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  });
}

/// Collects one streaming chat reply into a string.
///
/// Cancellation closes the subscription promptly even when the provider (or a
/// test double) never closes its stream. A cancelled request completes with
/// the partial reply collected so far instead of hanging the caller.
Future<String> collectAiStream(
  AiProvider client, {
  required AiProviderConfig config,
  required String apiKey,
  required List<AiChatMessage> messages,
  required AiCancellation cancellation,
  String? sessionId,
  void Function(String soFar)? onChunk,
}) {
  final completer = Completer<String>();
  final buffer = StringBuffer();
  StreamSubscription<String>? subscription;
  void Function()? removeCancelListener;

  void finish([Object? error]) {
    removeCancelListener?.call();
    removeCancelListener = null;
    if (completer.isCompleted) return;
    if (error != null) {
      completer.completeError(error);
    } else {
      completer.complete(buffer.toString());
    }
  }

  final stream = client.streamChat(
    config: config,
    apiKey: apiKey,
    messages: messages,
    cancellation: cancellation,
    sessionId: sessionId,
  );
  subscription = stream.listen(
    (chunk) {
      if (cancellation.isCancelled || completer.isCompleted) return;
      buffer.write(chunk);
      onChunk?.call(buffer.toString());
    },
    onError: (Object error) {
      if (cancellation.isCancelled) {
        finish();
        return;
      }
      finish(error);
    },
    onDone: finish,
    cancelOnError: true,
  );
  removeCancelListener = cancellation.addListener(() {
    unawaited(subscription?.cancel());
    finish();
  });
  return completer.future;
}

/// Minimal OpenAI-compatible chat-completions client built on `package:http`.
///
/// Supports SSE streaming, cancellation, timeouts, bounded retries before any
/// content is emitted, and maps failures to [AiException] without retaining
/// request/response bodies or credentials.
class OpenAiCompatibleClient implements AiProvider {
  OpenAiCompatibleClient({
    http.Client Function()? clientFactory,
    this.connectTimeout = const Duration(seconds: 20),
    this.idleTimeout = const Duration(seconds: 45),
    this.maxRetries = 1,
    this.retryDelay = const Duration(milliseconds: 400),
    Future<void> Function(Duration, AiCancellation?)? delay,
  }) : _clientFactory = clientFactory ?? (() => http.Client()),
       _delay = delay ?? _defaultDelay;

  final http.Client Function() _clientFactory;
  final Duration connectTimeout;
  final Duration idleTimeout;
  final int maxRetries;
  final Duration retryDelay;
  final Future<void> Function(Duration, AiCancellation?) _delay;

  static Future<void> _defaultDelay(
    Duration duration,
    AiCancellation? cancellation,
  ) async {
    if (cancellation == null) {
      await Future<void>.delayed(duration);
      return;
    }
    if (cancellation.isCancelled) return;
    await Future.any<void>([
      Future<void>.delayed(duration),
      cancellation.whenCancelled,
    ]);
  }

  @override
  Stream<String> streamChat({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    AiCancellation? cancellation,
    String? sessionId,
  }) {
    final internal = AiCancellation();
    final conversationId = sessionId ?? newAiSessionId();
    void Function()? unlink;
    if (cancellation != null) {
      unlink = cancellation.addListener(internal.cancel);
    }
    late final StreamController<String> controller;
    controller = StreamController<String>(
      onListen: () {
        unawaited(() async {
          try {
            final validation = validateAiConfig(config, apiKey: apiKey);
            if (validation != null) throw validation;
            await _streamWithRetry(
              config: config,
              apiKey: apiKey,
              messages: messages,
              sessionId: conversationId,
              emit: (chunk) {
                if (!internal.isCancelled && !controller.isClosed) {
                  controller.add(chunk);
                }
              },
              cancellation: internal,
            );
            if (!controller.isClosed) await controller.close();
          } on AiException catch (error) {
            if (internal.isCancelled) {
              if (!controller.isClosed) await controller.close();
              return;
            }
            if (!controller.isClosed) {
              controller.addError(error);
              await controller.close();
            }
          } on Object {
            if (internal.isCancelled) {
              if (!controller.isClosed) await controller.close();
              return;
            }
            if (!controller.isClosed) {
              controller.addError(const AiException(AiErrorKind.network));
              await controller.close();
            }
          } finally {
            unlink?.call();
          }
        }());
      },
      onCancel: () {
        internal.cancel();
        unlink?.call();
      },
    );
    return controller.stream;
  }

  Future<void> _streamWithRetry({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    required String sessionId,
    required void Function(String chunk) emit,
    required AiCancellation cancellation,
  }) async {
    var attempt = 0;
    while (true) {
      if (cancellation.isCancelled) return;
      var emitted = false;
      try {
        await _streamAttempt(
          config: config,
          apiKey: apiKey,
          messages: messages,
          sessionId: sessionId,
          cancellation: cancellation,
          onContent: (chunk) {
            emitted = true;
            emit(chunk);
          },
        );
        return;
      } on AiException catch (error) {
        if (cancellation.isCancelled) return;
        if (error.kind == AiErrorKind.cancelled) return;
        final canRetry = !emitted && error.isRetryable && attempt < maxRetries;
        if (!canRetry) rethrow;
        attempt++;
        await _delay(retryDelay, cancellation);
        if (cancellation.isCancelled) return;
      }
    }
  }

  Future<void> _streamAttempt({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    required String sessionId,
    required AiCancellation cancellation,
    required void Function(String chunk) onContent,
  }) async {
    final endpoint = resolveChatEndpoint(config);
    final client = _clientFactory();
    final removeListener = cancellation.addListener(client.close);
    try {
      if (cancellation.isCancelled) return;
      final request = http.Request('POST', endpoint);
      request.headers.addAll(
        _requestHeaders(
          apiKey: apiKey,
          accept: 'text/event-stream',
          sessionId: sessionId,
        ),
      );
      request.body = jsonEncode({
        'model': config.model.trim(),
        'messages': [for (final message in messages) message.toJson()],
        'stream': true,
      });
      final http.StreamedResponse response;
      try {
        response = await client.send(request).timeout(connectTimeout);
      } on TimeoutException {
        if (cancellation.isCancelled) return;
        throw const AiException(AiErrorKind.timeout);
      } on Object {
        if (cancellation.isCancelled) return;
        throw const AiException(AiErrorKind.network);
      }
      if (cancellation.isCancelled) return;
      if (response.statusCode != 200) {
        throw _mapStatus(response.statusCode);
      }
      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(
            idleTimeout,
            onTimeout: (sink) {
              sink.addError(const AiException(AiErrorKind.timeout));
              sink.close();
            },
          );
      var gotContent = false;
      final iterator = StreamIterator<String>(lines);
      try {
        while (!cancellation.isCancelled) {
          final hasNext = await Future.any<bool>([
            iterator.moveNext(),
            cancellation.whenCancelled.then((_) => false),
          ]);
          if (!hasNext || cancellation.isCancelled) break;
          final line = iterator.current;
          final trimmed = line.trim();
          if (trimmed.isEmpty || trimmed.startsWith(':')) continue;
          if (!trimmed.startsWith('data:')) continue;
          final payload = trimmed.substring(5).trim();
          if (payload == '[DONE]') break;
          if (payload.isEmpty) continue;
          final Object? decoded;
          try {
            decoded = jsonDecode(payload);
          } on Object {
            throw const AiException(AiErrorKind.invalidResponse);
          }
          if (decoded is! Map) {
            throw const AiException(AiErrorKind.invalidResponse);
          }
          if (decoded['error'] != null) {
            final error = decoded['error'];
            final code = error is Map ? error['code'] : null;
            if (code is int && code == 401) {
              throw const AiException(AiErrorKind.unauthorized);
            }
            if (code is int && code == 403) {
              throw const AiException(AiErrorKind.forbidden, statusCode: 403);
            }
            if (code is int && code == 429) {
              throw const AiException(AiErrorKind.rateLimited, statusCode: 429);
            }
            throw const AiException(AiErrorKind.server);
          }
          final choices = decoded['choices'];
          if (choices is! List || choices.isEmpty) continue;
          final first = choices.first;
          if (first is! Map) continue;
          String? content;
          final delta = first['delta'];
          if (delta is Map) {
            final value = delta['content'];
            if (value is String) content = value;
          } else {
            final message = first['message'];
            final value = message is Map ? message['content'] : null;
            if (value is String) content = value;
          }
          if (content != null && content.isNotEmpty) {
            gotContent = true;
            onContent(content);
          }
        }
      } finally {
        await iterator.cancel();
      }
      if (cancellation.isCancelled) return;
      if (!gotContent) throw const AiException(AiErrorKind.empty);
    } on AiException {
      rethrow;
    } on TimeoutException {
      if (cancellation.isCancelled) return;
      throw const AiException(AiErrorKind.timeout);
    } on FormatException {
      if (cancellation.isCancelled) return;
      throw const AiException(AiErrorKind.invalidResponse);
    } on Object {
      if (cancellation.isCancelled) return;
      throw const AiException(AiErrorKind.network);
    } finally {
      removeListener();
      client.close();
    }
  }

  @override
  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
    String? sessionId,
  }) async {
    final validation = validateAiConfig(config, apiKey: apiKey);
    if (validation != null) throw validation;
    final endpoint = resolveChatEndpoint(config);
    final client = _clientFactory();
    try {
      final request = http.Request('POST', endpoint);
      request.headers.addAll(
        _requestHeaders(
          apiKey: apiKey,
          accept: 'application/json',
          sessionId: sessionId ?? newAiSessionId(),
        ),
      );
      request.body = jsonEncode({
        'model': config.model.trim(),
        'messages': [
          {'role': 'user', 'content': 'Reply with OK.'},
        ],
        'stream': false,
      });
      final response = await client.send(request).timeout(connectTimeout);
      final body = await response.stream.bytesToString().timeout(idleTimeout);
      if (response.statusCode != 200) {
        throw _mapStatus(response.statusCode);
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on Object {
        throw const AiException(AiErrorKind.invalidResponse);
      }
      if (decoded is! Map) {
        throw const AiException(AiErrorKind.invalidResponse);
      }
      if (decoded['error'] != null) {
        throw AiException(
          AiErrorKind.badRequest,
          statusCode: response.statusCode,
        );
      }
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) {
        throw const AiException(AiErrorKind.invalidResponse);
      }
    } on AiException {
      rethrow;
    } on TimeoutException {
      throw const AiException(AiErrorKind.timeout);
    } on Object {
      throw const AiException(AiErrorKind.network);
    } finally {
      client.close();
    }
  }

  @override
  Future<List<AiModelInfo>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    final validation = validateAiConfig(
      config,
      apiKey: apiKey,
      requireModel: false,
    );
    if (validation != null) throw validation;
    final endpoint = resolveModelsEndpoint(config);
    final sessionId = newAiSessionId();
    var attempt = 0;
    while (true) {
      try {
        return await _listModelsAttempt(
          endpoint: endpoint,
          apiKey: apiKey,
          sessionId: sessionId,
        );
      } on AiException catch (error) {
        if (!error.isRetryable || attempt >= maxRetries) rethrow;
        attempt++;
        await _delay(retryDelay, null);
      }
    }
  }

  Future<List<AiModelInfo>> _listModelsAttempt({
    required Uri endpoint,
    required String apiKey,
    required String sessionId,
  }) async {
    final client = _clientFactory();
    try {
      final request = http.Request('GET', endpoint);
      request.headers.addAll(
        _requestHeaders(
          apiKey: apiKey,
          accept: 'application/json',
          sessionId: sessionId,
        ),
      );
      final response = await client.send(request).timeout(connectTimeout);
      final body = await response.stream.bytesToString().timeout(idleTimeout);
      if (response.statusCode != 200) {
        throw _mapStatus(response.statusCode);
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on Object {
        throw const AiException(AiErrorKind.invalidResponse);
      }
      final Object? rawList;
      if (decoded is List) {
        rawList = decoded;
      } else if (decoded is Map) {
        rawList = decoded['data'] ?? decoded['models'];
      } else {
        throw const AiException(AiErrorKind.invalidResponse);
      }
      if (rawList is! List) {
        throw const AiException(AiErrorKind.invalidResponse);
      }
      final models = <AiModelInfo>[];
      final seen = <String>{};
      for (final item in rawList) {
        String? rawId;
        String? name;
        if (item is String) {
          rawId = item;
        } else if (item is Map) {
          final methods = item['supportedGenerationMethods'];
          if (methods is List && !methods.contains('generateContent')) {
            continue;
          }
          final id = item['id'];
          final itemName = item['name'];
          rawId = id is String
              ? id
              : itemName is String
              ? itemName
              : null;
          for (final key in const [
            'displayName',
            'display_name',
            'title',
            'name',
          ]) {
            final value = item[key];
            if (value is String && value.trim().isNotEmpty) {
              name = value.trim();
              break;
            }
          }
        }
        if (rawId == null || rawId.trim().isEmpty) continue;
        var id = rawId.trim();
        if (id.startsWith('models/')) id = id.substring('models/'.length);
        if (id.isEmpty || !seen.add(id)) continue;
        models.add(AiModelInfo(id: id, name: name));
      }
      return models;
    } on AiException {
      rethrow;
    } on TimeoutException {
      throw const AiException(AiErrorKind.timeout);
    } on FormatException {
      throw const AiException(AiErrorKind.invalidResponse);
    } on Object {
      throw const AiException(AiErrorKind.network);
    } finally {
      client.close();
    }
  }

  Map<String, String> _requestHeaders({
    required String apiKey,
    required String accept,
    String? sessionId,
  }) {
    final headers = <String, String>{
      'Authorization': 'Bearer ${normalizeAiApiKey(apiKey)}',
      'Content-Type': 'application/json',
      'Accept': accept,
      'User-Agent': aiUserAgent,
    };
    if (sessionId != null) {
      headers['x-opencode-session'] = sessionId;
    }
    return headers;
  }
}

AiException _mapStatus(int statusCode) {
  if (statusCode == 401) {
    return const AiException(AiErrorKind.unauthorized, statusCode: 401);
  }
  if (statusCode == 403) {
    return const AiException(AiErrorKind.forbidden, statusCode: 403);
  }
  if (statusCode == 429) {
    return AiException(AiErrorKind.rateLimited, statusCode: statusCode);
  }
  if (statusCode == 408) {
    return const AiException(AiErrorKind.timeout);
  }
  if (statusCode >= 500) {
    return AiException(AiErrorKind.server, statusCode: statusCode);
  }
  return AiException(AiErrorKind.badRequest, statusCode: statusCode);
}
