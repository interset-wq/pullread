import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'git_credentials.dart';

/// Stable id for a host key pin: `host[:port]` (default port omitted).
String sshHostKeyId({required String host, int? port}) {
  final h = host.trim().toLowerCase();
  return port == null || port <= 0 ? h : '$h:$port';
}

/// Pinned SSH server host key used to detect man-in-the-middle changes.
@immutable
class SshHostKey {
  const SshHostKey({
    required this.host,
    this.port,
    required this.algorithm,
    required this.rawKey,
  });

  final String host;
  final int? port;
  final String algorithm;
  final Uint8List rawKey;

  String get id => sshHostKeyId(host: host, port: port);

  String get displayHost => port == null ? host : '$host:$port';

  /// OpenSSH-style `SHA256:…` fingerprint of the raw host key.
  String get fingerprint {
    final digest = sha256.convert(rawKey).bytes;
    final encoded = base64Url.encode(digest).replaceAll('=', '');
    return 'SHA256:$encoded';
  }

  bool matches(SshHostKey other) =>
      algorithm == other.algorithm && listEquals(rawKey, other.rawKey);

  Map<String, Object?> toJson() => {
    'host': host,
    'port': port,
    'algorithm': algorithm,
    'key': base64.encode(rawKey),
  };

  static SshHostKey? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final host = raw['host'];
    final port = raw['port'];
    final algorithm = raw['algorithm'];
    final key = raw['key'];
    if (host is! String || host.trim().isEmpty) return null;
    if (algorithm is! String || algorithm.isEmpty) return null;
    if (key is! String || key.isEmpty) return null;
    try {
      final bytes = base64.decode(key);
      if (bytes.isEmpty) return null;
      return SshHostKey(
        host: host.trim(),
        port: port is int && port > 0 ? port : null,
        algorithm: algorithm,
        rawKey: Uint8List.fromList(bytes),
      );
    } on FormatException {
      return null;
    }
  }

  /// Serializes a pin map for passing to a background isolate.
  static Map<String, Object?> encodeMap(Map<String, SshHostKey> keys) => {
    for (final entry in keys.entries) entry.key: entry.value.toJson(),
  };

  /// Decodes a pin map received from the main isolate.
  static Map<String, SshHostKey> decodeMap(Object? raw) {
    if (raw is! Map) return {};
    final out = <String, SshHostKey>{};
    for (final entry in raw.entries) {
      final key = entry.key is String ? entry.key as String : null;
      final parsed = SshHostKey.fromJson(entry.value);
      if (key == null || parsed == null) continue;
      out[key] = parsed;
    }
    return out;
  }
}

/// Secure-storage-backed store of trusted SSH host keys (TOFU pinning).
class SshHostKeyStore {
  SshHostKeyStore._();

  static const storageKey = 'pullread.git.ssh.known_hosts.v1';

  static Future<Map<String, SshHostKey>> loadAll() async {
    final raw = await GitCredentialStore.readAux(storageKey);
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return SshHostKey.decodeMap(decoded);
    } on Object {
      return {};
    }
  }

  static Future<void> _writeAll(Map<String, SshHostKey> keys) async {
    await GitCredentialStore.writeAux(
      storageKey,
      jsonEncode(SshHostKey.encodeMap(keys)),
    );
  }

  static Future<void> rememberAll(Iterable<SshHostKey> keys) async {
    final incoming = keys.toList();
    if (incoming.isEmpty) return;
    final saved = await loadAll();
    for (final key in incoming) {
      saved[key.id] = key;
    }
    await _writeAll(saved);
  }

  static Future<void> delete(String id) async {
    final saved = await loadAll();
    if (saved.remove(id) != null) await _writeAll(saved);
  }

  static Future<void> clear() => _writeAll(const {});
}
