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
  });

  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
  });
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
  }) {
    final internal = AiCancellation();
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
    required AiCancellation cancellation,
    required void Function(String chunk) onContent,
  }) async {
    final endpoint = resolveChatEndpoint(config);
    final client = _clientFactory();
    final removeListener = cancellation.addListener(client.close);
    try {
      if (cancellation.isCancelled) return;
      final request = http.Request('POST', endpoint);
      request.headers.addAll({
        'Authorization': 'Bearer ${apiKey.trim()}',
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
      });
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
            if (code is int && (code == 401 || code == 403)) {
              throw const AiException(AiErrorKind.unauthorized);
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
  }) async {
    final validation = validateAiConfig(config, apiKey: apiKey);
    if (validation != null) throw validation;
    final endpoint = resolveChatEndpoint(config);
    final client = _clientFactory();
    try {
      final request = http.Request('POST', endpoint);
      request.headers.addAll({
        'Authorization': 'Bearer ${apiKey.trim()}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      });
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
}

AiException _mapStatus(int statusCode) {
  if (statusCode == 401 || statusCode == 403) {
    return const AiException(AiErrorKind.unauthorized);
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
