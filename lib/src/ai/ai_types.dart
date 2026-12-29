import 'dart:async';

import 'package:flutter/foundation.dart';

/// Categories of failures surfaced by the AI client and settings validation.
enum AiErrorKind {
  notConfigured,
  invalidUrl,
  insecureHttp,
  missingApiKey,
  missingModel,
  network,
  timeout,
  cancelled,
  unauthorized,
  rateLimited,
  server,
  badRequest,
  invalidResponse,
  empty,
}

/// Typed AI failure; [kind] and [statusCode] are mapped to localized UI text.
///
/// Response bodies and request credentials are deliberately not stored here,
/// so logging/displaying the exception can never leak a key or repository text.
@immutable
class AiException implements Exception {
  const AiException(this.kind, {this.statusCode});

  final AiErrorKind kind;
  final int? statusCode;

  bool get isRetryable =>
      kind == AiErrorKind.network ||
      kind == AiErrorKind.timeout ||
      kind == AiErrorKind.rateLimited ||
      (kind == AiErrorKind.server &&
          (statusCode == null || statusCode! >= 500));

  @override
  String toString() => statusCode == null
      ? 'AiException(${kind.name})'
      : 'AiException(${kind.name}, status=$statusCode)';
}

enum AiTask { explain, summarize }

@immutable
class AiChatMessage {
  const AiChatMessage({required this.role, required this.content});

  final String role;
  final String content;

  Map<String, String> toJson() => {'role': role, 'content': content};
}

/// Provider configuration entered by the user. The API key is stored
/// separately in the platform secure storage and is never part of this object.
@immutable
class AiProviderConfig {
  const AiProviderConfig({
    required this.baseUrl,
    required this.model,
    this.allowInsecureHttp = false,
  });

  final String baseUrl;
  final String model;
  final bool allowInsecureHttp;

  @override
  String toString() =>
      'AiProviderConfig(baseUrl: $baseUrl, model: $model, '
      'allowInsecureHttp: $allowInsecureHttp)';
}

/// Validates provider settings before building a request.
///
/// HTTPS is required unless the user explicitly opted into plain HTTP. URLs
/// containing credentials, queries or fragments are rejected so secrets never
/// end up in copied URLs or diagnostics.
AiException? validateAiConfig(AiProviderConfig config, {String? apiKey}) {
  final rawUrl = config.baseUrl.trim();
  if (rawUrl.isEmpty) return const AiException(AiErrorKind.invalidUrl);
  final uri = Uri.tryParse(rawUrl);
  if (uri == null ||
      uri.host.isEmpty ||
      !(uri.scheme == 'https' || uri.scheme == 'http') ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return const AiException(AiErrorKind.invalidUrl);
  }
  if (uri.scheme == 'http' && !config.allowInsecureHttp) {
    return const AiException(AiErrorKind.insecureHttp);
  }
  if (config.model.trim().isEmpty) {
    return const AiException(AiErrorKind.missingModel);
  }
  if (apiKey != null && apiKey.trim().isEmpty) {
    return const AiException(AiErrorKind.missingApiKey);
  }
  return null;
}

/// Resolves the OpenAI-compatible chat-completions endpoint for [config].
Uri resolveChatEndpoint(AiProviderConfig config) {
  final error = validateAiConfig(config);
  if (error != null) throw error;
  var base = config.baseUrl.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  final endpoint = base.toLowerCase().endsWith('/chat/completions')
      ? base
      : '$base/chat/completions';
  final uri = Uri.tryParse(endpoint);
  if (uri == null || uri.host.isEmpty) {
    throw const AiException(AiErrorKind.invalidUrl);
  }
  return uri;
}

/// Cooperative cancellation shared between the result sheet and HTTP client.
class AiCancellation {
  final Completer<void> _completer = Completer<void>();
  final Set<void Function()> _listeners = {};
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  Future<void> get whenCancelled => _completer.future;

  /// Registers [listener] or invokes it immediately when already cancelled.
  /// The returned callback unregisters it.
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final listeners = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      try {
        listener();
      } on Object {
        // Cancellation callbacks must not break the caller.
      }
    }
    if (!_completer.isCompleted) _completer.complete();
  }
}
