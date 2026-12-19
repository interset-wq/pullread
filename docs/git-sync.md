# Git and sync layer

> 细节文档：`AGENTS.md` §5.1 只保留红线，这里记录完整设计与原因。
> 改这一层前先通读，并在 `PLAN.md` 登记。

## Scope

Uses libgit2 through FFI (`git2dart`). Only clone/fetch/pull/ls-remote capabilities are
used. **Change this layer in small, verifiable steps.**

## Target paths and deletion safety

- Derive the repository name from `Uri.parse(url).pathSegments`, ignoring empty
  segments; strip only a trailing `.git` suffix (never `replaceAll('.git', '')`).
- Validate the name: non-empty, not `.`/`..`, does not start with `.` (at minimum
  reject `.meta`), and contains no path separators or Windows-illegal characters
  (`: * ? " < > |`).
- Before cloning, verify that the target's parent is exactly the repos root, using
  path segments rather than string prefixes.
- `_prepareTarget()` must refuse to delete the repos root, the metadata directory,
  the local-mirror root or the application documents root. A trailing-slash URL once
  produced an empty name and would have recursively deleted every cloned repo plus
  `.meta` (reading progress, bookmarks, favorites, update markers).
- Tests for URL/path handling must use temporary directories only, never real user
  data directories.

## Android / iOS TLS bootstrap

`git2dart_binaries` statically links OpenSSL, which cannot see the Android system
certificate store; iOS likewise has no system CA path that libgit2 reads. In
`_bootstrap()` (`lib/main.dart`) the order **must** be:

1. `WidgetsFlutterBinding.ensureInitialized()`
2. `Libgit2.version` (load the native library)
3. `AndroidSSLHelper.initialize()`
4. `Libgit2.setSSLCertLocations(file: certPath)`

Otherwise HTTPS clones fail with `the SSL certificate is invalid`. The CA bundle is
shipped with `git2dart_binaries`; do not add one — `AndroidSSLHelper.initialize()`
is platform-agnostic (rootBundle + path_provider) and is also used on iOS. This
bootstrap runs *after* `runApp` (see "Startup") so the first frame is not blocked.

## Isolates, timeout and cancellation

- **Clone and pull use `Isolate.spawn` + `ReceivePort`**; `checkRemote` uses
  `Isolate.run` because it needs no progress. Never run Git on the UI isolate.
- Inside an isolate, catch `git2dart` native exceptions and rethrow a normal
  `Exception` (or send a string). Native error objects cannot cross isolates; sending
  them leaves the returned `Future` incomplete and the UI spinning forever.
- Clone has a **5-minute timeout that must `Isolate.kill` the worker and clean up the
  target directory**. `Isolate.run(...).timeout()` only times out the future; the
  isolate keeps writing and leaves a half-cloned directory that makes retries fail
  with "local directory already exists".
- Clone reports progress through the port as `[0, receivedObjects, totalObjects,
  receivedBytes]`; the final message is `true` on success or an error string.
  `CloneCancelToken.cancel()` takes effect on the next progress message because the
  transfer itself is a blocking native call. Cancellation reuses the kill + cleanup
  path.
- **Non-blocking clone UI**: cloning no longer keeps a modal progress dialog open.
  After the add-repository dialog is confirmed (or a diverged repo is confirmed for
  re-clone), the dialog closes and `CloneTaskController` (`lib/src/ui/clone_task.dart`)
  tracks the single active task, updates the in-app `CloneProgressBanner`, and pushes
  throttled progress (at most every 250 ms; immediately on indeterminate/determinate
  changes and at 100%) to the native `app_clone` MethodChannel. Native calls are
  serialized so a late `update` can never arrive after `finish`.
- **Android notification**: `app_clone` drives `CloneNotifications` /
  `CloneNotificationService` (foreground service, type `dataSync`). The ongoing
  notification uses channel `pullread_clone` (`IMPORTANCE_LOW`, no sound/vibration),
  shows an indeterminate/determinate progress bar with object/byte detail and a
  "取消" action (`CloneCancelReceiver` → Dart cancel callback → `CloneCancelToken`).
  Finishing stops the foreground service; success/failure posts a separate
  auto-cancel result notification that opens `MainActivity`, while cancellation just
  removes the progress notification. Activity/engine destruction aborts the service
  and clears the notification (the Dart isolate cannot outlive the engine); partial
  directories are cleaned by the next clone's `_prepareTarget()`.
- **Fallback**: platforms without the channel (iOS, widget tests) silently skip
  native notifications and keep the in-app banner; `POST_NOTIFICATIONS` is requested
  at clone start on Android 13+ and denial does not block cloning.
- **Re-clone**: the confirmation dialog still warns that the local repo is deleted
  first. While re-cloning, the repo page clears its file list (files are temporarily
  missing), the banner/notification show progress, and a `reposRevision` bump refreshes
  the home list on success, failure or cancellation. Cancelling a re-clone after
  deletion leaves the repo removed from the library (reading progress/favorites live
  outside the repo and are kept) and the snackbar explains how to re-add it.
- **Never pass `checkoutBranch` to clone.** Guessing the default branch (`main` vs
  `master`) causes libgit2 to wipe and re-clone the whole repository. Let libgit2
  check out the remote HEAD, then store the real branch with `readHeadBranch`.
- **Clone branch selection**: the add-repository dialog has an optional branch field
  and an "选择远端分支" picker. `GitSyncService.listRemoteBranches(url)` creates an
  anonymous bare repository in the system temp directory, runs `Remote.ls()` once
  (no fetch/clone), filters `refs/heads/*` (skipping `HEAD` and unsafe names), sorts
  the result, and deletes the temp directory immediately; it times out after 30s and
  converts native errors to `SyncException`. After cloning succeeds on remote HEAD,
  the UI calls the existing `switchBranch` when the user picked a different branch.
  If switching fails, the cloned repository is kept on its HEAD branch, meta records
  the real branch, and a snackbar explains the failure (the user can retry from
  "切换分支"). Branch names are validated with `isSafeBranchName` before cloning.
- **Repository capability hints** (`lib/src/git/repo_capabilities.dart`): read-only
  `.gitmodules` / `.gitattributes` parsing at the repo root. Submodules whose path is
  missing or an empty directory are reported as uninitialized; `filter=lfs` lines
  report Git LFS usage. The repo page shows compact banners (no network, no git
  submodule/LFS commands, no recursive scan). Git LFS pointer files
  (`lib/src/notes/lfs_pointer.dart`) are detected when opened: `ReaderController`
  swaps the body for a clear Markdown notice (keeping the pointer in `rawSource` for
  Raw view/export) and `CodeViewerPage` shows a banner above the raw pointer text.

## Branch switching

- The repo page menu ("切换分支") lists **local remote-tracking refs**
  (`refs/remotes/origin/*`), so switching works offline; no fetch is performed before
  the dialog. `origin/HEAD` is skipped.
- `listBranches()` / `switchBranch()` run in `Isolate.run` (2-minute timeout) and
  convert native errors to plain `Exception` before crossing the isolate boundary.
- If the local branch is missing, create it from the remote ref and call
  `setUpstream('origin/<name>')`; otherwise check out the existing local branch (it may
  lag behind the remote until the next pull).
- Checkout uses `GitCheckout.force` (the clone is read-only and has no user commits),
  then `Repository.setHead('refs/heads/<name>')`, then `reset --hard` to align the index
  and drop files that only exist on the previous branch.
- Branch names are validated (`isSafeBranchName`) before touching the repo: no empty
  names, `..`, `//`, leading `-`/`/`, whitespace, control characters or `.lock` suffix.
- The UI updates `RepoMeta.branch`, drops `NoteIndexCache` and `recentChanges` (both are
  snapshots of the old branch) and rescans. Reading progress/favorites are path-keyed
  in `RepoMeta` and are deliberately kept, so switching back restores them.

## Sync awareness

- `checkRemote()` fetches in an isolate, then counts commits behind with
  `RevWalk` (push remote head, hide local head) without moving the local branch. The
  repository page shows the count before the user confirms a pull.
- `RepoMeta.syncedAt` is updated on clone (`writeClone`) and successful pull
  (`touchSynced`); repository cards show "synced at …".
- **Divergence**: `checkRemote()` also walks in reverse to detect local commits the
  remote lacks. On a non-fast-forward pull (`SyncException.diverged`), ask the user
  before deleting and re-cloning from the recorded URL. Reading progress, bookmarks
  and update markers live outside the repo and survive.
- **Change markers**: after a fast-forward pull (single, "update all", and silent
  background pull), diff old head → new head inside the isolate and record
  added/modified files (not deletions) in `RepoMeta.recentChanges` (cap 200; clear
  the whole list when exceeded). File rows show "new/updated"; opening the file
  clears its marker.
- **Pull progress**: `pull()` uses the same spawn/port protocol as clone and reports
  `Remote.fetch(transferProgress:)`. Pull is **not cancellable** (killing a blocking
  fetch can leave a truncated packfile), so show progress without a cancel button.
  Both the single-repo sync and "update all" use `runWithPullProgress`; the batch path
  must also write `syncedAt` and `recentChanges`.
- **Update inbox** (`updates_page.dart`): the home inbox icon shows unread counts,
  aggregated from `recentChanges` of repos and local mirrors, grouped by source.
  Opening an item marks it read; "mark all read" is supported. All openings go
  through `open_note.dart`, which dispatches to reader/gallery/code viewer, clears
  the marker and records the recent file.

