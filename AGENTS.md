# AGENTS.md

**PullRead** is a mobile-first, offline reader for note repositories. It clones a
public Git repository (or mirrors an authorized local folder) onto the device and
renders it with an **offline WebView frontend bundled in `assets/reader/`**:
Markdown, GFM, raw HTML, Jupyter notebooks, math, highlighted code and mermaid
diagrams, plus article TOC, the original directory tree, tags, bookmarks, reading
progress and full-text search. A native Flutter renderer (`ReaderPane`) remains as a
compatibility fallback. There is no backend, no account and no hosting.

> **Design reset (2026-12).** The native-first rendering stack and the desktop
> targets are retired: raw HTML on arbitrary note repositories was the product's
> weakest point, and a browser engine solves it. New rendering work goes into
> `assets/reader/` + `WebReaderPage`. The native renderer is maintained only for the
> surfaces the Web engine does not cover yet (split view, `.ipynb`).
> Do not grow new native rendering features.

This file is the engineering contract for everyone (human or agent) changing the
code. It is descriptive *and* prescriptive: rules marked **must** exist because
ignoring them caused real regressions or data loss. Keep it in sync with the code in
the same commit.

---

## 1. Product scope

**In scope**

- Clone a whole repository, then read it comfortably. Rendering fidelity is the
  number-one priority; on any HTML/Markdown edge case the browser wins.
- Browse the original directory structure. **Never flatten the tree.**
- Global search across repositories and local folders.
- Local folders (SAF on Android / security-scoped bookmarks on iOS), mirrored onto the
  device and read through the same pipeline, plus a Markdown editor that writes back.
- Reading progress, bookmarks, tags, link checking and update awareness.

**Out of scope — do not add**

- Backend, accounts, private-repository auth, collaboration/backlinks/graphs, TTS,
  PDF, reading statistics, static-site generation, platform REST APIs.
- Desktop (Windows/Linux/macOS). The product is Android + iOS/iPadOS only.

**Non-negotiables**

- Rendering must never be worse than a typical blog.
- Content loss is unacceptable: sync conflicts, overwritten local edits and
  half-cloned repositories are all release blockers.

---

## 2. Stack and identity

- **Framework**: Flutter, Dart 3 / Flutter 3.47+. Android is the release target;
  iOS/iPadOS builds from source and is accepted on a device by a human (no macOS host
  in this environment).
- **Package id**: `com.intersetwq.pullread` for Android `applicationId`/`namespace`
  and the iOS bundle id. Kotlin `MainActivity` lives in
  `android/app/src/main/kotlin/com/intersetwq/pullread/`.
- **No new heavy dependencies without justification.** The Git layer (`git2dart`) is
  the riskiest part; the reader frontend is vendored, not fetched at runtime.
- **Dependency licenses are tracked in `THIRD_PARTY_NOTICES.md`.** When
  `pubspec.lock` or `assets/reader/vendor/` changes, update the inventory; new
  bundled binaries, fonts or JS must be registered in `main.dart`'s
  `LicenseRegistry`. GPL/LGPL/MPL additions need a distribution review before merge.

---

## 3. Architecture at a glance

| Path | Responsibility |
| --- | --- |
| `lib/main.dart` | Startup, `_bootstrap()` (libgit2 + CA), theme, routing to `HomePage` |
| `lib/src/git/` | libgit2 wrapper (`sync_service.dart`), repo metadata (`repo_meta.dart`) |
| `lib/src/notes/` | Note index/scan, Markdown source, notebook conversion, TOC, tags, link check, code outline |
| `lib/src/search/` | Filename/full-text search, snippets, search models |
| `lib/src/local/` | SAF/iOS-bookmark authorization, incremental mirroring, pending write-backs |
| `lib/src/books/` | Book outlines: `SUMMARY.md` / `_sidebar.md` / manifest parsing, user books, `BookSite` Pages model |
| `lib/src/ui/markdown_viewer.dart` | **The only engine routing point** (`web` vs `native`) |
| `lib/src/ui/reader/web_reader_page.dart` | Default reading surface (WebView, menus, TOC, find, bookmarks, share card) + Pages-mode book bridge |
| `lib/src/ui/reader/book_pages_page.dart` | Pages-mode entry: wraps `BookSite` + `WebReaderPage(book)` |
| `lib/src/ui/reader/book_reader_page.dart` | Flutter book library entry (book selection, root switch, chapter list, continue card) |
| `lib/src/ui/reader/local_reader_server.dart` | Tokenized loopback HTTP server for notes + Pages site/page/search + bundled frontend + repo media |
| `lib/src/ui/clone_task.dart` | Non-blocking clone task controller, native progress notification channel, in-app clone banner |
| `lib/src/ui/reader/reader_controller.dart` | Renderer-independent load (front matter, ipynb, MDX strip) |
| `lib/src/ui/reader/reader_pane.dart` | Native fallback renderer (split view, `.ipynb`) |
| `lib/src/ui/reader/{share_card,reading_wakelock}.dart` | Renderer-independent share card and ref-counted wakelock |
| `assets/reader/` | Offline Web frontend: `index.html`, `reader.js`, `reader.css`, vendored markdown-it/DOMPurify/KaTeX/highlight.js/mermaid |
| `lib/src/ui/` | Home, repo tree, search, tags, editor, code viewer, settings |
| `lib/src/theme/` | `AppPrefs`, app theme, reading paper |
| `docs/` | Rendering, reading, git, local folders, platform, UI style |
| `test/`, `integration_test/` | Unit/widget tests, real-device render baseline |

---

## 4. Non-negotiable invariants

Violating any of these has already caused a bug or data loss in this project.

1. **Never delete outside the intended target.** Repo names and target paths are
   derived safely (§5.1) and deletion helpers refuse roots.
2. **All Git work runs in a background isolate**, and native errors are converted to
   plain Dart errors before crossing the isolate boundary.
3. **The UI isolate never does recursive filesystem scans.** Use isolates plus the
   on-disk index cache.
4. **Repository content is data, never code.** The Web engine sanitizes HTML with
   DOMPurify, serves the note over a tokenized loopback origin, and only exposes
   media extensions from the repo. Never `file://`, never `eval`, never a second
   executable origin.
5. **Reading progress is written only for user-initiated scrolls**, never for
   programmatic restore/animations. Both engines write the same `RepoMeta`
   fraction/heading, so switching engines resumes at the same place.
6. **Wakelock is reference-counted** (`ReadingWakelock`); reading pages must never
   call `WakelockPlus` directly.
7. **Server data is never inlined as executable payloads**: notebook images go to
   `IpynbImageStore`, not into Markdown source as base64.
8. **Pending local edits win over a stale source folder.** Never overwrite the
   mirror with older source content.
9. **Exactly one splash image, never a spinner.**
10. **One ABI per build.** Never build multiple ABIs, a fat APK, or two Gradle/
    Flutter builds at once (OOM).

---

## 5. Hard rules by area

Read the matching doc before editing an area; the docs below carry the full designs
and rationale.

### 5.1 Git and sync (`lib/src/git/`)

- Repo names come from `Uri.parse(url).pathSegments`, strip only a trailing `.git`,
  and must reject empty, `.`, `..`, dot-leading names, separators and illegal
  characters. The clone target's parent must be exactly the repos root, and
  `_prepareTarget()` / `deleteRepo()` must refuse the repos root, `.meta`, the
  local-mirror root and the documents root.
- Clone and pull use `Isolate.spawn` + `ReceivePort`; `checkRemote` uses
  `Isolate.run`. Clone's timeout must `Isolate.kill` the worker and clean the target.
- Cloning is non-blocking: no modal progress dialog; `CloneTaskController` pushes
  throttled progress to the native `app_clone` channel (Android ongoing notification
  with cancel action) and the in-app `CloneProgressBanner`. Only one clone task runs
  at a time; notification cancellation sets `CloneCancelToken`, and a missing channel
  (iOS/tests) degrades silently to the in-app banner.
- Never pass `checkoutBranch` to clone; read the real branch with `readHeadBranch`.
  Clone branch selection lists remote refs via a temp bare repo (`ls-remote` only)
  and switches with `switchBranch` after clone; a failed switch keeps the cloned
  default branch and records its real branch.
- Branch switching only checks out existing refs; validate the name and clear the
  index cache afterwards. Pull is not cancellable; a diverged branch asks before
  delete + re-clone.
- Submodule/LFS hints are read-only root `.gitmodules` / `.gitattributes` parsing and
  pointer detection; never auto-fetch submodules/LFS content or run git commands on
  the UI isolate.
- Every test that touches URLs or paths uses temporary directories only.

### 5.2 Rendering (`markdown_viewer.dart`, `ui/reader/`, `assets/reader/`)

- **Two engines, one routing point.** `MarkdownViewerPage` sends Markdown notes to
  `WebReaderPage` (default) or `ReaderPane` (native fallback). Routing falls back to
  native when: `AppPrefs.readerEngine == native`, the note is `.ipynb`, `forceNative`
  is set, or the platform has no WebView. Keep every such condition in
  `_useWebReader`; do not scatter `Platform`/preference checks through pages.
  Ebooks do not route through `MarkdownViewerPage`: `BookReaderPage` (library) opens
  `BookPagesPage` → `WebReaderPage(book)` on the WebView only; there is no native
  ebook reading path.
- The Web engine gets **raw** Markdown (`ReaderController.load(normalizeHtml: false)`),
  never the native-normalized HTML, and never a copy of the body on disk.
- Frontend assets are vendored under `assets/reader/vendor/` and loaded from the
  loopback server with a same-origin CSP. **No CDN, no runtime download, no network
  fetch for rendering.** `vendor/mermaid.min.js` (`mermaid@10.9.8`, ~3.2 MB minified
  / ~973 KB gzip, ES2020-compatible with runtime polyfills) is loaded lazily with a
  same-origin `<script>` only when a document
  has `mermaid` fences; its license is registered in `lib/main.dart` and listed in
  `THIRD_PARTY_NOTICES.md`. Mermaid config keeps `securityLevel: 'strict'` and
  `suppressErrorRendering: true`; rendered SVG passes through DOMPurify (with
  `style`/`foreignObject` allowed) before insertion. The original source block stays
  visible until rendering succeeds and on load/parse failure; `ready` waits for
  Mermaid to settle, and theme changes rerender diagrams.
- Bridge contract: JS posts `ready/toc/scroll/link/findResult/error` (Pages mode
  adds `mode:"book"` fields, `pageMarkdown` and book scroll `path/route/index`);
  Dart calls `window.reader.setTheme/setFontSize/setLineHeight/setPageMargin/
  scrollToId/scrollToFraction/scrollByScreens/find/findNext`, plus the Pages helpers
  `openSidebar/toggleSidebar/openSearch/loadRoute/requestMarkdown/restoreProgress`.
  Adding a bridge method means updating both sides and `reader.js`'s exports.
- **Pages mode invariants.** `BookSite` owns routes (`#/` for the book-root
  `README.md` / `readme.md` / `index.md` homepage, prepended as 首页 when absent from
  the outline; extension-less routes for chapters; numbering skips the homepage).
  `LocalReaderServer` serves `/api/site`, `/api/page` and `/api/search`; `/api/page`
  only serves pages in the `BookSite`, validates the repo boundary and must not call
  `ReaderController.load()` (no recents/progress side effects). Chapter navigation,
  sidebar and whole-book search stay inside the WebView; the Flutter book library
  keeps selection/root switching/chapter list. Per-chapter progress uses
  `RepoMeta.saveProgressInfo`; `RepoMeta.saveBookProgress` tracks the current
  chapter.
- Native-only rules that still apply to the fallback: `protectTableMathPipes()`
  before every `MarkdownGenerator.buildWidgets`; lazy block layout with contiguous
  heading slots; line height measured with `TextPainter`.
- `.ipynb` stays on the native engine (notebook images live in `IpynbImageStore`).
  If the Web engine ever renders notebooks, keep base64 out of the document body.

### 5.3 Reading UI and shared reading state

- The share card is renderer-independent (`ShareCard` in `ui/reader/share_card.dart`).
  Both engines call it; do not re-implement card drawing in a page.
- Bookmarks, TOC, in-text find, raw source, copy-full-text, font size, star,
  previous/next note and "read from start" must behave the same in both engines.
- `initialFindQuery` (from search results) takes precedence over
  `initialFraction` (from bookmarks/recents), and both skip auto-resume.
- Recent reading/recents/progress are keyed by source root: git repos share
  `<reposRoot>/.meta/recents.json`; local mirrors pass `recentsRoot: <docs>/local`.

### 5.4 Startup, icons and build

- The native splash paints only the paper color (no logo, no spinner); `runApp` runs
  before the libgit2/CA bootstrap; all five `activity-alias` entries use
  `LaunchTheme`. Details in `docs/platform.md`.
- Launcher icon switching is Android-only and can only be verified on a release
  build (debug/profile manifests replace the aliases).
- Builds: one target platform and one ABI per invocation (§7.2).

### 5.5 Local write-back

- Never overwrite a newer local edit with a stale source folder; failed write-backs
  go to `.pullread_pending.json` and are retried, never dropped.
- SAF authorization must request write permission, or the editor cannot save back.
- Repository files are read-only; only mirrored local folders are writable.

---

## 6. Docs

| Topic | Doc |
| --- | --- |
| What the product is, features, install, release flow | `README.md` |
| Current state, next steps, acceptance checklist | `PLAN.md` |
| Rendering: Web engine, security, bridge, native fallback, known gaps | `docs/rendering.md` |
| Reading flow, ebook mode, split view, bookmarks, search, tags, storage, settings | `docs/reading.md` |
| Git layer, path safety, TLS bootstrap, branch switching, sync markers | `docs/git-sync.md` |
| Local folders: SAF/bookmark mirroring, editor, pending write-backs | `docs/local-folders.md` |
| Platform adaptation, startup chain, launcher icons, Android build | `docs/platform.md` |
| UI tokens, layout breakpoints, page checklist | `docs/style.md` |
| Third-party licenses | `THIRD_PARTY_NOTICES.md`, `LICENSES/` |

Rules belong in this file; walkthroughs and rationale belong in the matching doc.
When a change alters a doc, update it in the same commit.

---

## 7. Development workflow

### 7.1 Conventions

- Commits: English Conventional Commits (`feat/fix/chore/docs/test/…`), atomic.
  Push requires explicit approval.
- Do not `dart format` whole historical files (`home_page.dart`, `repo_page.dart`,
  `markdown_viewer.dart`, …); format only the touched hunks to keep diffs reviewable.
- Temporary files go in `temp/` (git-ignored), not the system temp directory.
- No TDD/SDD process, but a behavior change covered by tests updates those tests in
  the same commit.
- Comments and UI copy are Chinese; identifiers and commit messages are English.

### 7.2 Commands

```bash
flutter pub get
flutter run

flutter analyze --fatal-infos
flutter test

# Device install (debug, arm64 only)
flutter build apk --debug --target-platform android-arm64

# Release APK: arm64 only, same command as CI
flutter build apk --split-per-abi --target-platform android-arm64

# Long-document render baseline (real device, profile mode; native engine)
flutter drive --profile -d <deviceId> \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/render_perf_test.dart
```

**Never build multiple ABIs, a fat APK, or run two builds concurrently** — it OOMs
the machine. Output for release is
`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.

### 7.3 Verification

- Every change: `flutter analyze --fatal-infos` and `flutter test`.
- Rendering changes: open both a plain note and a heavy note (large tables, raw
  HTML, `<details>`, math, footnotes, long code fences) in the Web engine, then
  switch to the native engine once to confirm the fallback still works.
- Gestures, SAF write-back, icon switching, volume keys and share sheets need
  real-device verification; widget tests are not enough.
- Git-layer changes: isolated tests (temp dirs only) plus an explicit data-loss and
  fast-forward review.

### 7.4 CI

`.github/workflows/ci.yml` runs `flutter analyze --fatal-infos` + `flutter test` on
PRs and pushes to `main`. `release.yml` builds the arm64 APK on `v*` tags.
`.github/workflows/ios.yml` is a manual macOS job producing an **unsigned** IPA for
self-signing; it never publishes a release.

### 7.5 Release

- Official releases come only from GitHub (`interset-wq/pullread`). Bump
  `pubspec.yaml` version → commit → push the matching `v*` tag; `release.yml`
  validates tag == pubspec version and uploads the arm64 APK. **Never upload an APK
  manually.**
- A SemVer prerelease suffix (`2.0.0-rc4`) marks a build that has not passed
  real-device acceptance; tags without `-` are stable.
- Local builds are signed with a different key, so
  `INSTALL_FAILED_UPDATE_INCOMPATIBLE` is expected after installing an official APK;
  uninstall first (this wipes app data) or use a temporary `applicationIdSuffix`
  that is never committed.

---

## 8. Testing notes

- `test/widget_test.dart` injects a fake `PathProviderPlatform` pointing at a temp
  directory. Never let tests touch real user data; avoid real IO inside fake-async
  widget tests.
- Prefer `pump` with fixed durations over `pumpAndSettle` when pages decode images or
  run indefinite animations.
- Widget tests route notes to the **native** engine (no WebView in the test
  environment). Web-engine logic is covered by `test/web_reader_server_test.dart`
  (server, token, path whitelist) and by device verification.
- The reader perf baseline (`integration_test/render_perf_test.dart`) measures the
  native engine; it exists to catch layout regressions in the fallback, not to
  benchmark the browser.

---

## 9. Maintenance

If project structure, build/test commands, architecture boundaries, conventions or
any other fact recorded here changes, update this file in the same commit. Outdated
instructions are worse than no instructions.
