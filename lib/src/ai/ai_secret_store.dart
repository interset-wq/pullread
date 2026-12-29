import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../git/git_credentials.dart' show CredentialBackend;

class _SecureAiSecretBackend implements CredentialBackend {
  const _SecureAiSecretBackend();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Secure storage for the user's AI provider API key.
///
/// The key lives only in the platform secure storage (Android Keystore /
/// iOS Keychain) and is never written to SharedPreferences, `.meta`, backups
/// or diagnostics. Failures degrade to a missing key instead of crashing.
class AiSecretStore {
  AiSecretStore._();

  static const storageKey = 'pullread.ai.apiKey.v1';

  static CredentialBackend _backend = const _SecureAiSecretBackend();

  @visibleForTesting
  static void setBackendForTest(CredentialBackend? backend) {
    _backend = backend ?? const _SecureAiSecretBackend();
  }

  static Future<String?> read() async {
    try {
      final value = await _backend.read(storageKey);
      final trimmed = value?.trim();
      if (trimmed == null || trimmed.isEmpty) return null;
      return trimmed;
    } on Object {
      return null;
    }
  }

  static Future<void> write(String? value) async {
    final trimmed = value?.trim() ?? '';
    try {
      if (trimmed.isEmpty) {
        await _backend.delete(storageKey);
      } else {
        await _backend.write(storageKey, trimmed);
      }
    } on Object {
      // Secure storage unavailable: treat as no stored key rather than crash.
    }
  }

  static Future<void> clear() => write(null);
}
