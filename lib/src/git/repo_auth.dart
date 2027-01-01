import 'git_credentials.dart';
import 'repo_meta.dart';
import '../platforms/git_platform.dart';
import '../platforms/repo_url.dart';

/// Resolves the credential for [repoRoot].
///
/// Prefers the explicit credential id stored in `.meta` (set at clone time or
/// after a remote change). When no id is stored, falls back to a saved
/// credential that matches the repository's remote URL host, so credentials
/// added later in Settings can be used without re-cloning.
Future<GitCredential?> credentialForRepo(String repoRoot) async {
  final meta = RepoMeta.read(repoRoot);
  final url = meta?.url?.trim() ?? '';
  final id = meta?.credentialId;
  if (id != null && id.isNotEmpty) {
    final credential = await GitCredentialStore.lookup(id);
    if (credential != null) {
      // A saved credential is host-bound. After switching the remote to another
      // host (for example a mirror), do not offer the old host's secret to it.
      return credentialMatchesUrl(credential, url) ? credential : null;
    }
    // Stored id is stale (deleted/renamed credential). Fall back to URL match.
  }
  if (url.isEmpty) return null;
  final credential = await GitCredentialStore.lookupForUrl(
    url: url,
    platform: guessPlatform(url),
  );
  if (credential == null) return null;
  return credentialMatchesUrl(credential, url) ? credential : null;
}

/// Whether [credential] belongs to the host of [url]. Unknown/empty URLs keep
/// the legacy behavior and accept the stored credential.
bool credentialMatchesUrl(GitCredential? credential, String? url) {
  if (credential == null) return false;
  final raw = url?.trim() ?? '';
  if (raw.isEmpty) return true;
  final host = Uri.tryParse(normalizeGitUrl(raw))?.host.trim().toLowerCase();
  if (host == null || host.isEmpty) return true;
  return host == credential.normalizedHost;
}
