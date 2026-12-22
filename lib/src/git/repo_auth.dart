import 'git_credentials.dart';
import 'repo_meta.dart';

/// Resolves the stored credential referenced by a repository's `.meta`.
///
/// Returns null for public repositories or when a non-remembered credential is
/// no longer in memory.
Future<GitCredential?> credentialForRepo(String repoRoot) async {
  final id = RepoMeta.read(repoRoot)?.credentialId;
  if (id == null || id.isEmpty) return null;
  return GitCredentialStore.lookup(id);
}
