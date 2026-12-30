import '../i18n/app_strings.dart';
import 'ai_types.dart';

/// Maps an AI failure to a localized, user-safe message.
String aiErrorMessage(AppStrings strings, Object? error) {
  if (error is! AiException) {
    return strings('ai.error.network');
  }
  return switch (error.kind) {
    AiErrorKind.notConfigured => strings('ai.error.notConfigured'),
    AiErrorKind.invalidUrl => strings('ai.error.invalidUrl'),
    AiErrorKind.insecureHttp => strings('ai.error.insecureHttp'),
    AiErrorKind.missingApiKey => strings('ai.error.missingApiKey'),
    AiErrorKind.invalidApiKey => strings('ai.error.invalidApiKey'),
    AiErrorKind.missingModel => strings('ai.error.missingModel'),
    AiErrorKind.network => strings('ai.error.network'),
    AiErrorKind.timeout => strings('ai.error.timeout'),
    AiErrorKind.cancelled => strings('ai.error.cancelled'),
    AiErrorKind.unauthorized => strings('ai.error.unauthorized'),
    AiErrorKind.forbidden => strings(
      'ai.error.forbidden',
      args: {'status': error.statusCode ?? 403},
    ),
    AiErrorKind.rateLimited => strings('ai.error.rateLimited'),
    AiErrorKind.server => strings(
      'ai.error.server',
      args: {'status': error.statusCode ?? '?'},
    ),
    AiErrorKind.badRequest => strings(
      'ai.error.badRequest',
      args: {'status': error.statusCode ?? '?'},
    ),
    AiErrorKind.invalidResponse => strings('ai.error.invalidResponse'),
    AiErrorKind.empty => strings('ai.error.empty'),
  };
}
