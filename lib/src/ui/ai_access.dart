import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ai/ai_client.dart';
import '../ai/ai_error_messages.dart';
import '../ai/ai_secret_store.dart';
import '../ai/ai_settings.dart';
import '../ai/ai_types.dart';
import '../i18n/app_strings.dart';
import 'settings/ai_settings_page.dart';

/// A validated provider configuration plus the API key for one user action.
class AiAccess {
  const AiAccess({required this.config, required this.apiKey});

  final AiProviderConfig config;
  final String apiKey;
}

/// Shows a localized AI issue with a shortcut to the AI settings page.
void showAiIssue(BuildContext context, String message) {
  if (!context.mounted) return;
  final strings = context.s;
  ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        persist: false,
        action: SnackBarAction(
          label: strings('ai.openSettings'),
          onPressed: () {
            if (!context.mounted) return;
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
            );
          },
        ),
      ),
    );
}

/// Loads AI settings and the stored key, validating them before a request.
///
/// Returns null after showing a localized explanation when AI is disabled or
/// the endpoint/model/key is incomplete. Never logs or echoes the key.
Future<AiAccess?> prepareAiAccess(
  BuildContext context, {
  AiSettings? settings,
}) async {
  final s = context.s;
  final resolved = settings ?? await AiSettings.load();
  if (!context.mounted) return null;
  if (!resolved.enabled) {
    showAiIssue(context, s('ai.disabled'));
    return null;
  }
  final apiKey = await AiSecretStore.read();
  if (!context.mounted) return null;
  final validation = resolved.validate(apiKey: apiKey ?? '');
  if (validation != null) {
    showAiIssue(context, aiErrorMessage(context.strings, validation));
    return null;
  }
  return AiAccess(config: resolved.config, apiKey: apiKey!);
}

/// Collects a streaming assistant response into one string.
///
/// Cancellation closes the subscription promptly even if the provider or a
/// test double never closes its stream. When cancelled, this completes with
/// the partial text collected so far instead of hanging the caller.
Future<String> collectAiText(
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
    onDone: () {
      finish();
    },
    cancelOnError: true,
  );
  removeCancelListener = cancellation.addListener(() {
    unawaited(subscription?.cancel());
    finish();
  });
  return completer.future;
}
