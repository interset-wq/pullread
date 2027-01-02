import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../diagnostics/app_log.dart';
import '../git/repo_meta.dart';
import '../git/sync_service.dart';
import '../i18n/app_strings.dart';
import '../local/local_folder_service.dart';
import '../notes/link_check.dart';
import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import '../theme/app_prefs.dart';
import 'books/book_create_from_tree_page.dart';
import 'image_prefetch_dialog.dart';
import 'pull_progress.dart';
import 'remote_url_dialog.dart';

/// Shared repository management actions used by both the repository directory
/// page and the home repository card menu.

Future<void> switchRepoBranch(
  BuildContext context,
  Directory repoDir, {
  Future<void> Function()? onSwitched,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final strings = context.strings;
  RepoBranches info;
  try {
    info = await GitSyncService().listBranches(
      repoDir: repoDir,
      strings: strings,
    );
  } on Object catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(strings('repo.branchLoadFailed', args: {'error': e})),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  if (info.branches.isEmpty) {
    messenger?.showSnackBar(
      SnackBar(content: Text(strings('repo.noBranches'))),
    );
    return;
  }
  final theme = Theme.of(context);
  final selected = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      final dialogStrings = dialogContext.strings;
      return AlertDialog(
        title: Text(dialogStrings('repo.switchBranch')),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final b in info.branches)
                ListTile(
                  leading: Icon(
                    b == info.current ? Icons.check_circle : Icons.alt_route,
                    color: b == info.current
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(b),
                  subtitle: b == info.current
                      ? Text(dialogStrings('repo.currentBranch'))
                      : null,
                  onTap: () => Navigator.pop(dialogContext, b),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogStrings('common.cancel')),
          ),
        ],
      );
    },
  );
  if (selected == null || selected == info.current) return;
  if (!context.mounted) return;
  try {
    await runWithPullProgress<void>(
      context,
      title: strings('repo.switchingBranch'),
      action: (_) async {
        await GitSyncService().switchBranch(
          repoDir: repoDir,
          branch: selected,
          strings: strings,
        );
      },
    );
  } on SyncException catch (e) {
    AppLog.instance.warn(
      'branch',
      'Switch branch failed: ${repoDir.path} -> $selected',
      details: '$e',
    );
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    return;
  } on Object catch (e, st) {
    AppLog.instance.warn(
      'branch',
      'Switch branch error: ${repoDir.path} -> $selected',
      details: '$e\n$st',
    );
    messenger?.showSnackBar(
      SnackBar(
        content: Text(strings('repo.branchSwitchFailed', args: {'error': e})),
      ),
    );
    return;
  }
  // Branch snapshots (file index and update markers) are no longer valid.
  // Reading progress and favourites are path-based and kept in meta.
  NoteIndexCache.remove(repoDir.path);
  RepoMeta.clearRecentChanges(repoDir.path);
  RepoMeta.setBranch(repoDir.path, selected);
  if (onSwitched != null) await onSwitched();
  if (!context.mounted) return;
  messenger?.showSnackBar(
    SnackBar(
      content: Text(strings('repo.branchSwitched', args: {'branch': selected})),
      duration: const Duration(seconds: 1),
    ),
  );
}

Future<void> editRepoRemoteUrl(BuildContext context, Directory repoDir) async {
  final strings = context.strings;
  final repoRoot = repoDir.path;
  final gitUrl = GitSyncService.readRemoteUrl(repoRoot);
  final metaUrl = RepoMeta.read(repoRoot)?.url ?? '';
  final current = gitUrl.isNotEmpty ? gitUrl : metaUrl;
  final updated = await showRemoteUrlDialog(
    context,
    initialUrl: current,
    onSave: (url) async {
      GitSyncService.setRemoteUrl(repoDir: repoDir, url: url);
      RepoMeta.setUrl(repoRoot, url);
    },
  );
  if (updated == null || !context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(strings('repo.remoteUpdated')),
      duration: const Duration(seconds: 2),
    ),
  );
}

Future<void> precacheRepoImages(BuildContext context, Directory repoDir) async {
  final prefs = AppPrefs.instance;
  await showImagePrefetchDialog(
    context,
    repoRoot: repoDir.path,
    useDefaults: prefs?.ignoreDefaults ?? true,
    customRules: prefs?.ignoreRules ?? const <String>[],
  );
}

Future<void> createBookFromRepo(
  BuildContext context,
  Directory repoDir, {
  List<NoteFile>? files,
}) async {
  await Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => BookCreateFromTreePage(
        repoRoot: repoDir,
        files: files ?? NoteIndexCache.read(repoDir.path) ?? const <NoteFile>[],
      ),
    ),
  );
}

Future<void> checkRepoLinks(
  BuildContext context,
  Directory repoDir, {
  List<NoteFile>? files,
}) async {
  final prefs = AppPrefs.instance;
  try {
    final broken = await LinkChecker.check(
      repoRoot: repoDir.path,
      files: files,
      useDefaults: prefs?.ignoreDefaults ?? true,
      customRules: prefs?.ignoreRules ?? const <String>[],
    );
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BrokenLinksSheet(broken: broken),
    );
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(context.s('repo.checkFailed', args: {'error': e})),
      ),
    );
  }
}

/// Confirm and convert a Git repository into a managed local folder.
/// Returns true when the conversion completed.
Future<bool> convertRepoToLocalFolder(
  BuildContext context,
  Directory repoDir,
) async {
  final strings = context.strings;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(strings('repo.convertToLocalTitle')),
      content: Text(strings('repo.convertToLocalBody')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(strings('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(strings('repo.convertToLocalConfirm')),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    await LocalFolderService.convertRepoToLocalFolder(repoDir);
  } on Object catch (e) {
    if (!context.mounted) return false;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(strings('repo.convertToLocalFailed', args: {'error': e})),
      ),
    );
    return false;
  }
  if (!context.mounted) return true;
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(strings('repo.convertToLocalDone'))));
  return true;
}

/// Broken-link report sheet shared by the repository page and home cards.
class BrokenLinksSheet extends StatelessWidget {
  const BrokenLinksSheet({super.key, required this.broken});

  final List<BrokenLink> broken;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final height = MediaQuery.of(context).size.height * 0.6;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    broken.isEmpty
                        ? strings('repo.brokenLinksNone')
                        : strings(
                            'repo.brokenLinksCount',
                            args: {'count': broken.length},
                          ),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (broken.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      final text = broken
                          .map(
                            (b) =>
                                '${b.sourceRelativePath} -> ${b.displayTarget}',
                          )
                          .join('\n');
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(strings('repo.brokenLinksCopied')),
                          ),
                        );
                      }
                    },
                    child: Text(strings('repo.copyList')),
                  ),
                IconButton(
                  tooltip: strings('common.close'),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: broken.isEmpty
                ? Center(
                    child: Text(
                      strings('repo.brokenLinksEmptyHint'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: broken.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final item = broken[i];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          item.isImage
                              ? Icons.broken_image_outlined
                              : Icons.link_off,
                          size: 20,
                          color: theme.colorScheme.error,
                        ),
                        title: Text(
                          item.displayTarget,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          item.sourceRelativePath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
