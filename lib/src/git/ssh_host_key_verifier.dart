import 'package:git2dart/git2dart.dart';

import '../platforms/repo_url.dart';
import 'ssh_host_keys.dart';

/// Marker embedded in isolate-forwarded errors when a pinned SSH host key
/// changes; [GitSyncService.friendlyErrorMessage] turns it into a localized
/// actionable message.
const sshHostKeyMismatchMarker = '__pullread_ssh_host_key_mismatch__';

/// Verifies and pins SSH server host keys during one Git operation.
///
/// Keys are checked against the known-host map passed from the main isolate.
/// A new host key is accepted on first use (TOFU) and collected in [observed]
/// so the caller can persist it after the operation succeeds. A key that
/// differs from the pinned key fails verification and records [mismatch].
class SshHostKeyVerifier {
  SshHostKeyVerifier({required this.host, this.port, Object? known})
    : _known = SshHostKey.decodeMap(known);

  factory SshHostKeyVerifier.forUrl(String url, {Object? known}) {
    final parts = parseSshUrl(url);
    return SshHostKeyVerifier(
      host: parts?.host ?? '',
      port: parts?.port,
      known: known,
    );
  }

  final String host;
  final int? port;
  final Map<String, SshHostKey> _known;
  final Map<String, SshHostKey> observed = {};

  /// Fingerprint of a conflicting server key, when verification failed.
  String? mismatch;

  String get id => sshHostKeyId(host: host, port: port);

  Map<String, Object?> get observedJson => SshHostKey.encodeMap(observed);

  bool check(
    GitCertificate certificate,
    String callbackHost, {
    required bool valid,
  }) {
    final hostkey = certificate.hostkey;
    if (hostkey == null) {
      mismatch = 'unknown';
      return false;
    }
    final raw = hostkey.rawHostkey;
    if (raw == null || raw.isEmpty) {
      mismatch = 'unknown';
      return false;
    }
    final candidate = SshHostKey(
      host: host,
      port: port,
      algorithm: _algorithmName(hostkey.rawType),
      rawKey: raw,
    );
    final existing = _known[id];
    if (existing != null) {
      if (existing.matches(candidate)) return true;
      mismatch = candidate.fingerprint;
      return false;
    }
    // First connection to this host: accept and pin after success.
    _known[id] = candidate;
    observed[id] = candidate;
    return true;
  }

  /// Throws the cross-isolate mismatch marker when verification failed due to
  /// a changed host key, instead of leaking libgit2's generic error.
  Never throwMismatch() {
    throw Exception('$sshHostKeyMismatchMarker$id|${mismatch ?? 'unknown'}');
  }

  static String _algorithmName(GitCertificateSshRawType type) => switch (type) {
    GitCertificateSshRawType.ed25519 => 'ssh-ed25519',
    GitCertificateSshRawType.rsa => 'ssh-rsa',
    GitCertificateSshRawType.ecdsa256 => 'ecdsa-sha2-nistp256',
    GitCertificateSshRawType.ecdsa384 => 'ecdsa-sha2-nistp384',
    GitCertificateSshRawType.ecdsa521 => 'ecdsa-sha2-nistp521',
    GitCertificateSshRawType.dss => 'ssh-dss',
    GitCertificateSshRawType.unknown => 'unknown',
  };
}
