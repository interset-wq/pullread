import 'git_credentials.dart';
import 'repo_meta.dart';
import '../platforms/repo_url.dart';

/// Resolves the stored credential referenced by a repository's `.meta`.
///
/// Returns null for public repositories or when a non-remembered credential is
/// no longer in memory.
Future<GitCredential?> credentialForRepo(String repoRoot) async {
  final meta = RepoMeta.read(repoRoot);
  final id = meta?.credentialId;
  if (id == null || id.isEmpty) return null;
  final credential = await GitCredentialStore.lookup(id);
  if (credential == null) return null;
  // A saved credential is host-bound. After switching the remote to another
  // host (for example a mirror), do not offer the old host's secret to it.
  if (!credentialMatchesUrl(credential, meta?.url)) return null;
  return credential;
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
