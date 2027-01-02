# PullRead Development Plan

Status: active cycle **v3.x → v4.0.0** (own published libraries and AI
integration). Phases 0–9 are completed history kept below. This is a living
document: update the checkboxes and dates as work lands.

> Release note: PullRead v3.9.0 (2026-12-30) adds bundled offline PDF/Office
> document preview, sharing original files, a persistent **Opened files** local
> folder, OpenCode Go-compatible AI provider fixes and model discovery, faster
> update mirror fallback with SHA-256 verification, and the wide table wrapping
> fix. Library 1.0.0 promotion and platform smoke checks remain follow-up items
> below.

> Release note: PullRead v3.8.0 (2026-12-29) adds the opt-in, bring-your-own-key
> AI reading assistant with OpenAI-compatible streaming, explicit privacy and
> HTTP opt-in controls, reader Explain/Summarize actions and secure key storage.
> A manual real-provider smoke check remains a follow-up item below.

> Release note: PullRead v3.7.0 (2026-12-28) rolls up the completed v3.3–v3.7
> native/library work (`i18n_guard`, `local_folder_mirror`,
> `markdown_reader_kit` and `webview_content_kit`); intermediate patch-version
> tags were skipped. On-device smoke checks remain follow-up items below.

## Vision

PullRead should be the best mobile reader for Git-backed knowledge repositories,
whether they are maintained by people or by coding agents. **Product gap:**
general-purpose mobile clients such as GitHub Mobile are designed primarily
around multi-factor authentication, issues and pull requests; repository
content reading is incidental, heavily network-dependent and has limited
Markdown rendering. PullRead targets that gap with offline-first cloning/sync,
browser-grade Markdown/HTML rendering, and dedicated note/docs/ebook/code
reading workflows. Issue/PR management, account MFA, builds, Git writes and
social workflows are intentionally out of scope.

- **One rendering stack**: offline WebView frontend is the only Markdown renderer.
  Markdown rendering by hand-written Flutter widgets is too fragile and is being
  removed.
- **Markdown-centric repository reader**: the core job is reading Markdown
  notes, docs, ebooks and documentation sites, while still browsing repository
  trees and viewing source code/other text files offline; a repository does not
  have to be a book to be useful.
- **Agent-output reading**: repositories where coding agents write code, docs,
  diagrams, notebooks and HTML are a first-class reading case. PullRead should
  make their latest changes reviewable offline on a phone or tablet — what
  changed, readable code and rendered documents, highlights and annotations —
  without turning into an IDE, build runner or Git client.
- **A real reading experience**: highlights, excerpts, annotations, typography,
  accessibility and long-form comfort — not just file browsing.
- **First-class ebook mode**: book-shaped repos (docsify, mdBook/GitBook,
  documentation sites, open-source books) work out of the box with a modern
  bookshelf and a comfortable chapter reader.
- **Complete offline usage**: cached remote images, reliable large-repo sync and
  exportable/backupable reading metadata.
- **Fast, precise retrieval**: search syntax, filtering, ranking and annotation
  search.
- **A maintainable codebase**: small Dart files, clear boundaries, tested
  migrations and regular strict-SemVer releases.
- **English-first documentation, bilingual interface**: all repository docs and
  release notes are written in English; the app follows the system language by
  default, with English and Simplified Chinese available through the in-app
  `AppStrings` localization layer.

## Engineering rules for this cycle

- **Language**: repository documentation and release notes are English only
  (`README.md`; the Chinese translation lives in `README.zh-CN.md` and must stay
  in sync). Every new or modified user-facing UI string goes through
  `lib/src/i18n/` (`AppStrings` + `context.s(key)`), with keys present in both
  English and Simplified Chinese tables; never add hardcoded Chinese/English
  display text. Existing hardcoded strings migrate incrementally; touched
  screens must not grow the hardcoded count.

- **No Dart file over 1500 lines.** New files should stay small (prefer < 800
  lines); split widgets, bridges, models and helpers before they grow. Existing
  oversized files are listed in the ratchet table below and must shrink when
  touched. Never add lines to a file already over the limit.
- **WebView is the only Markdown engine.** Do not reintroduce native Flutter
  Markdown rendering paths or legacy renderer preferences.
- **Dependencies are allowed.** Add what improves quality, but every change to
  `pubspec.lock` or `assets/reader/vendor/` must update `THIRD_PARTY_NOTICES.md`,
  and bundled binaries/fonts/JS must be registered in `LicenseRegistry`.
- **Releases are strict SemVer.** Bump `pubspec.yaml` (`X.Y.Z+N`), commit, create
  the matching `vX.Y.Z` tag and push the tag. GitHub Actions builds the arm64 APK
  and publishes the Release; no prerelease tags, ever. Use `gh` only with explicit
  user permission, so the tag-push workflow is the normal release path.
- **Temporary files** go in `temp/`.

### File-size ratchet (must not grow)

These ceilings are enforced by `tool/check_file_sizes.dart`: growing a listed
file fails CI, and shrinking one requires lowering its ceiling and table entry in
the same change.

| File | Current lines | Action |
| --- | ---: | --- |
| `lib/src/ui/reader/web_reader_page.dart` | ~567 | Boot and actions split into parts; keep under limit |
| `lib/src/ui/home_feed.dart` | ~99 | Entries, cards and controls split into parts; tokens remain in the main library |
| `lib/src/ui/repo_page.dart` | ~243 | App bar, entry lists, actions, controls and status helpers split into parts; keep under limit |
| `lib/src/ui/markdown_editor.dart` | ~458 | Preview migrated; controller, find bar and find/replace logic split |
| `lib/src/local/local_folder_service.dart` | ~442 | Thin package adapter; models, folder adapters and note operations split into parts |
| `lib/src/ui/reader/local_reader_server.dart` | ~484 | Thin `webview_content_kit` adapter; sources, data and media split into parts |

## Active cycle — v3.x → v4.0.0: own libraries and AI integration

Goal: by v4.0.0 PullRead consumes maintained, **published** versions of our own
libraries instead of duplicating their code or depending on Git refs, and adds a
small, privacy-respecting AI reading assistant. Every library must be useful to
unrelated projects through a generic public API, documentation, examples and an
independent consumer test — not just work inside PullRead.

### Libraries in scope

Source repositories live beside PullRead under `../pullread-kits/<name>`. Each
library keeps its own repository, changelog, semantic version, tests and
Trusted Publishing workflow; PullRead never publishes them.

| Library | Registry | Baseline | PullRead code to replace |
| --- | --- | --- | --- |
| `markdown_reader_kit` | npm `markdown-reader-kit` | 1.0.0 | Vendored Markdown/GFM/KaTeX/Mermaid/highlight assets and reusable renderer code in `assets/reader/` |
| `webview_content_kit` | pub.dev | 1.0.0 | `local_reader_server.dart` loopback server and custom JSON bridge/JS protocol |
| `local_folder_mirror` | pub.dev | 0.3.0 | Mirror, manifest, pending write-back and conflict engine inside `local_folder_service.dart` |
| `i18n_guard` | pub.dev | 1.0.0 | Ad-hoc localization drift checks and CI configuration (keep app parity tests) |

### Library readiness rules (every integration)

- **Generic public API**: no PullRead names, paths, data formats or app models
  required by the package. App-specific behavior lives in a thin PullRead
  adapter. Behavior is configurable where hosts differ (file names, mounts,
  routes, policies, stores, labels, feature toggles).
- **Published consumption**: merged PullRead code depends only on pub.dev/npm
  releases. Draft branches may temporarily use a Git ref to prototype, but the
  dependency must be replaced with a published version before merge/release.
  For the npm browser runtime, lock an exact version and vendor its published
  `dist/` plus licenses through a deterministic script with a CI drift check;
  runtime stays offline.
- **External-consumer proof**: each library has a standalone example that
  installs only the published registry version (no path/Git overrides) and is
  built/tested in CI. Native plugins get an Android device smoke test and an
  iOS CI build where possible; the JS package gets a strict-CSP browser/headless
  smoke test.
- **Package quality**: README quick start, documented public API (dartdoc or
  TypeScript declarations), English CHANGELOG, LICENSE and complete
  third-party notices, `dart pub publish --dry-run` / `npm pack --dry-run`,
  release tag matching the package version, and a documented SemVer policy.
- **Maturity gate**: `0.x` is experimental; `0.y` is feature-complete and API
  freeze candidate; `1.0.0` requires released PullRead integration plus the
  external-consumer proof. After 1.0 breaking changes require a major bump.
- **Data safety**: preserve existing `.meta`, repository files, backup archives,
  local-folder records and mirror manifests. Add migration/round-trip tests; no
  user data loss; repository content stays read-only.
- **Per-change gates**: topic branch from `main`, PR with targeted tests and
  full CI, `flutter analyze --no-fatal-infos`, `flutter test`,
  `dart run tool/check_file_sizes.dart`, `i18n_guard`, updated notices/licenses
  and English docs. App changes get an arm64-only debug APK device smoke test.

### Version milestones

#### v3.3.0 — Native platform baseline

- [ ] Finish PR #90 (home widget and launcher shortcuts): verify Android
      shortcut cold/warm routing, widget add/update/height/cover, English and
      Chinese strings, dark/empty states; merge and release v3.3.0 with the
      three required assets.
- [ ] Do not merge the experimental `dev` branch wholesale. Recreate each
      library integration cleanly on a topic branch from `main`; keep `dev` only
      as a prototype reference until its changes are carried over or dropped.

#### v3.4.0 — `i18n_guard` adoption

- [x] Publish `i18n_guard` 0.3.0 with generic gaps found while adopting it
      (published `dart pub global activate`, GitHub annotations, Dart multi-file
      tables and JS/TS patterns), plus a standalone example that validates an
      external project using the published CLI.
- [x] Add `i18n_guard.json` and the CI workflow to PullRead `main`, covering the
      `app_strings_*` tables and Dart/JS sources; fix findings and keep the
      existing parity/CJK unit tests as defense in depth.
- [x] Document generic configuration and an example outside PullRead.
- [x] Promote `i18n_guard` to 1.0.0 (2027-01-01) with the CLI/config contract
      frozen under Semantic Versioning and the published-CLI example passing;
      release PullRead v3.4.0.

#### v3.5.0 — `local_folder_mirror` adoption

- [x] Publish `local_folder_mirror` 0.3.0 through Trusted Publishing (live on
      pub.dev, tag `v0.3.0`, 2026-12-28) with strict rename rollback, raw sync,
      configurable mirror directory layout, a versioning policy, third-party
      notices and a published-package example smoke test.
- [x] Add an external consumer example in CI that consumes only the published
      0.3.0 package (no path overrides).
- [ ] Promote `local_folder_mirror` to 1.0.0 after Android SAF device smoke
      checks and iOS build/channel verification.
- [x] Integrate through a thin adapter: replace the duplicated mirror engine
      internals in `local_folder_service.dart` while preserving existing folder
      records, URIs, bookmarks, mirror layout and `.meta`/backup behavior. Add
      migration, conflict and write-back regression tests; delete dead code and
      update notices/licenses.
- [ ] Publish PullRead v3.5.0 with a hosted dependency.

#### v3.6.0 — `markdown_reader_kit` adoption

- [x] Move reusable frontend pieces into the npm package and publish 0.3.0 /
      0.4.0: rendering/GFM, TOC, math, lazy Mermaid, code highlighting/copy,
      alerts, offline image placeholders, labels, theme, generic find/selection
      hooks, sanitize/transform/slugify/image hooks and print toggles. Public
      API stays generic with no PullRead-specific names.
- [x] Publish 0.4.0 with a standalone external strict-CSP consumer in
      `example/` that installs only the published npm package and verifies dist
      fonts, Mermaid asset, TypeScript declarations, licenses and smoke tests
      in CI.
- [x] Integrate in PullRead: pin exact npm version 0.4.0 in
      `tool/sync_reader_vendor.dart`, add CI drift check, remove duplicated
      vendored renderer libraries, and rewrite `reader.js` / `print.js` around
      the package runtime while preserving annotations, highlights, selection
      menu, TTS, print/PDF, book pages and notebook rendering. Update
      `THIRD_PARTY_NOTICES.md` and `LicenseRegistry`.
- [ ] Device verify notes, books, notebooks, math, Mermaid, code highlighting,
      alerts, task lists, images, selection, find and PDF export; release
      PullRead v3.6.0.

#### v3.7.0 — `webview_content_kit` adoption

- [x] Publish 0.4.0 / 0.4.1 with an exported `webViewContentKitRuntime` script,
      optional strict invalid-range rejection, fixed `attach()` default target
      and a standalone `example/` consuming only the published package (mounted
      assets/runtime/config, JSON/raw routes, bridge handshake and a Node run of
      the runtime in CI).
- [x] Replace the custom HTTP plumbing in `local_reader_server.dart` with
      `OfflineContentServer` mounts, policies, config scripts, JSON routes and
      raw image-proxy route. PullRead keeps only app-specific handlers and thin
      `ContentSource` adapters; CSP, path/symlink safety, ranges and lifecycle
      behavior are preserved.
- [x] Replace the custom JSON `postMessage` protocol with
      `WebViewContentKit.attach()` + `BridgeEndpoint`/`ScriptBridgeTransport`
      through a shared `ReaderBridge` adapter for the reader page and editor
      preview.
- [x] Port server/security/bridge tests to the package behavior and update
      notices/license registry.
- [x] Release PullRead v3.7.0 (2026-12-28) with the published hosted
      dependencies, release notes and the three required release assets.
- [ ] Add cold-start and device smoke checks for reading and PDF export on a
      connected device.

#### v3.8.0 — AI reading assistant (opt-in, bring your own key)

Goal: a small, useful AI assistance layer without changing PullRead's
offline-first or privacy model. Repo-wide indexing/embeddings and cloud sync are
out of scope.

- [x] Settings: AI is **disabled by default**. Add provider configuration
      (OpenAI-compatible base URL, model, API key, optional custom headers only
      if needed), a Test connection action, and a clear localized notice that
      selected text/context is sent to the configured provider. Store the key
      in `flutter_secure_storage`; exclude it from `.meta`, backups, exports,
      logs and diagnostics. Require HTTPS by default; any HTTP endpoint (for
      example localhost/LAN) needs an explicit warning/opt-in.
- [x] Core `lib/src/ai/`: provider interface plus OpenAI-compatible streaming
      chat client using existing `http` (no extra SDK unless justified), with
      cancellation, timeouts, retry and localized error mapping; prompt builder
      with explicit context boundaries and a character/token budget; credential
      redaction; per-request history only (no background upload or indexing).
- [x] Reader actions: selection → Explain; note/chapter menu → Summarize; result
      sheet with streaming, Stop, Retry, Copy and Save as annotation/note
      without silently modifying repository files. All strings via `AppStrings`
      in English and Simplified Chinese.
- [x] Tests: local fake SSE server for streaming/cancel/timeout/errors,
      redaction and backup-exclusion tests, prompt truncation, settings/sheet
      widget tests and i18n guard. Document privacy/limitations in README and
      docs.
- [ ] Manually verify with a real provider without committing keys.
- [x] Release PullRead v3.8.0 (2026-12-29) with release notes and the three
      required release assets.

#### v3.9.0 — Stabilization and migration

- [x] Publish `i18n_guard`, `markdown_reader_kit` and `webview_content_kit`
      1.0.0 (2027-01-01) with stable SemVer contracts and publish the PullRead
      dependency/vendor updates to those hosted 1.0.0 releases.
- [ ] All four libraries published at 1.0.0; PullRead uses only hosted npm/pub
      versions, and the npm asset sync check passes. No library API requires
      PullRead concepts. (`local_folder_mirror` 1.0.0 remains gated on Android
      SAF device smoke and iOS build/channel verification.)
- [ ] Remove legacy duplicated code and vendored renderer assets, delete stale
      `dev` experiments, split remaining oversized files and keep the file-size
      ratchet shrinking.
- [x] Data compatibility suite: upgrade paths from v3.2/v3.3/v3.5/v3.7
      `.meta`, backups, local mirrors, preferences and annotations restore
      without loss (`test/compatibility_suite_test.dart` plus focused tests).
- [ ] Platform compatibility checks: shortcuts/widget/deep links,
      performance/memory baseline, iOS CI build and Android device smoke.
- [x] Sync README/README.zh-CN, features/architecture/backup/security docs,
      library docs/examples, `THIRD_PARTY_NOTICES.md` and `LicenseRegistry`;
      review AI network/privacy boundaries.
- [x] Release PullRead v3.9.0 (2026-12-30) with release notes and the two
      required Android release assets (iOS IPA optional).

#### AI assistant expansion (action-oriented tools)

Goal: turn the opt-in assistant from one-shot explanations into a practical
assistant without adding hosted services, indexing or provider tool-calling.

- [x] Multi-turn in-memory follow-up conversation in the result sheet with
      Stop/Retry/Copy/Save behavior preserved.
- [x] Code explanation for a whole file or selected line ranges in the code
      viewer, bounded by prompt budgets and explicit source boundaries.
- [x] AI ebook builder: plan chapters and draft Markdown from a topic plus
      explicitly selected repository notes; store generated chapters as virtual
      `.meta` user-book content that flows through the reader, server search,
      editor, shelf and EPUB export without modifying repository files.
- [x] English/Simplified Chinese strings and tests for chat, code explanation,
      generated chapters, search/EPUB and privacy boundaries.
- [x] Lumi assistant tab with persistent on-device conversations, offline app
      guide, diagnostics/bug-report support and explicit per-tool permissions
      (default off) for `.meta` writes, local Markdown notes and redacted
      diagnostics, enforced again in the tool layer.

#### Offline commit history (GitHub Mobile-style)

Goal: let readers inspect how a repository evolved offline without turning
PullRead into a Git client or issuing network requests.

- [x] Read local history through `git2dart` in a background isolate, bounded
      per page and read-only (no system `git`, no repository mutations).
- [x] Repository page **More → Commit history** opens a branch/detached-HEAD
      header plus commit rows (summary, author, relative time, short SHA, merge
      marker) with load more and pull-to-refresh; hidden for local mirrors and
      opened-file folders.
- [x] Commit details show message/body, author/time, parents for merges and the
      first-parent changed-file list with status and line stats; tapping a file
      opens a unified diff view with binary and truncation notices, plus copy
      full SHA.
- [x] All UI strings in English and Simplified Chinese `AppStrings`, with
      service, widget and i18n tests.
- [x] View and switch the repository's `origin` URL locally (for example
      GitHub to a mirror) from **More → Remote address**, updating Git config
      and metadata without network access; stored credentials stay host-bound.

#### v4.0.0 — Stable platform release

- [ ] Internal cleanup complete with public behavior preserved; AI assistant
      and native widget/shortcuts stable. (Ratchet PR pending; Android smoke
      completed on DIO-AN00 API 31.)
- [ ] Own libraries pinned to published `^1.0.0` releases (exact npm lock for
      the renderer); independent consumer checks green. (`i18n_guard`,
      `markdown_reader_kit`, `webview_content_kit`, `local_folder_mirror` 1.0.0
      published; PullRead upgraded to `local_folder_mirror: ^1.0.0`.)
- [ ] Add English `CHANGELOG.md` section `## v4.0.0 (YYYY-MM-DD)`, bump version,
      merge through a PR, tag `v4.0.0`, and verify the Release contains notes
      and the required Android assets (arm64-v8a, universal); attach the
      optional iOS IPA when the macOS runner succeeds.

### Non-goals for this cycle

- No cloud account, hosted AI service, forced AI usage, background repository
  upload or embeddings/semantic index.
- No regression to offline reading, repository read-only guarantees or existing
  backup/data compatibility.
- No wholesale extraction of app-specific features into packages just to raise
  a package count; only reusable capabilities with real external consumers.
- No prerelease tags or direct pushes to `main`.

## Phase 0 — Baseline and guardrails

- [x] Add a CI check that rejects any Dart file above 1500 lines (with an
      explicit, shrinking allowlist for the existing oversized files).
- [x] Clean up remaining stale docs/assets (e.g. README logo path).
- [x] Update release workflow to reject prerelease tags and always publish
      stable Releases.
- [x] Add an in-app diagnostics log export (ring buffer + share) for user
      troubleshooting.

Release: **v2.2.0** (2026-12-19, infrastructure/docs/diagnostics).

## Phase 1 — Reading depth: highlights, excerpts, annotations

Goal: reading produces lasting, searchable value.

- [x] Annotation data model stored in `.meta/annotations.json` per repository
      root (quote, text offsets, heading context, note, color, timestamps,
      schema version).
- [x] Robust WebView selection bridge: capture selection range in `reader.js`
      (`Range` → block path + character offsets + exact/prefix/suffix quote),
      re-anchor highlights after DOM re-render, graceful degradation when
      content changes.
- [x] Highlight rendering and interaction in WebView (tap highlight → view/edit
      note; custom selection action bar for highlight / copy quote / translate
      hook).
- [x] Annotation list per note and globally; bookmark entries gain an optional
      excerpt; search includes annotations.
- [x] Export annotations as Markdown/JSON; include in backup.
- [x] Split `web_reader_page.dart` first: menu/toolbar, find bar, bridge
      protocol, book-mode controller into separate files < 800 lines.
- [x] Publish all three release assets: iOS, Android arm64-v8a (`v8a`) and
      universal Android.

Release: **v2.3.0** (2026-12-19).

## Phase 2 — Reading comfort and accessibility

- [x] Typography: body font family, alignment, paragraph spacing, indent,
      per-book/per-repo overrides; keep global defaults.
- [x] Dynamic type: respect system text scaling with user-adjustable multiplier;
      readable font-size range.
- [x] Accessibility: `Semantics` labels for reader chrome and critical controls,
      focus order, touch target audit.
- [x] Image lightbox/gallery, zoom, save/share consistency; footnote return UX.
- [x] Optional list of interface languages — superseded by the English-first
      localization workstream: foundation in Phase 4.5, completion in Phase 5.

Release: **v2.4.0** (2026-12-20, typography/dynamic type/accessibility/image &
footnote UX).

## Phase 3 — Offline completeness and data safety

- [x] Pre-cache remote images for a repository (progress, cancel, retry,
      size budget reuse); offline-missing-image placeholder with retry.
      Implemented with a per-repo scan/plan dialog, sequential prefetch with
      cancel/reuse/failed list, conditional validators (ETag/Last-Modified),
      shared 200MB LRU disk cache and a same-origin `/img?url=` proxy in the
      local reader server. External images are rewritten to the proxy with a
      retryable offline placeholder; CSP restricts `img-src` to `'self' data:`.
- [x] Export/import a backup bundle of `.meta/` (progress, bookmarks,
      annotations, stars, settings); optional periodic local backup.
      Backup zip contains `manifest.json`, allowlisted `settings.json` (never
      local-folder authorization) and `meta/repos` + `meta/local`. Import is
      validated (size, path traversal, symlinks, entry count, duplicate/conflict
      preflight), merges files (overwrite present, keep extra local files),
      takes a rotating safety snapshot before applying, then reloads prefs in
      place. Weekly local auto-backup (enabled in settings) keeps the latest 5.
- [x] Large-repository UX: progress and cancellation improvements, actionable
      error messages, relaxed/timeout strategy, investigate shallow/partial
      fetch options in `git2dart` or alternatives.
      Clone cancellation uses a cooperative cancel token with graceful isolate
      shutdown before cleanup; pull has progress but intentionally no cancel
      (killing the native fetch risks a truncated packfile). Check remote and
      branch listing have dedicated timeouts; sync errors are mapped to
      actionable Chinese messages (empty repo, auth/private repo, bad URL,
      missing network, disk full, invalid local repo).
      Shallow/partial clone investigation: `git2dart` 0.5.6 exposes no shallow
      depth or partial-clone filter option on clone/fetch, and the bundled
      libgit2 bindings do not expose a safe config hook for it. Rather than
      patching the native layer, this release relies on progress, idle-based
      timeouts, cancellation on clone and clearer error guidance; revisit if a
      future dependency exposes shallow/partial fetch.
- [x] LFS/submodule handling decision: either real fetch with explicit action or
      clear user guidance; never silently break.
      PullRead stays offline/read-only and does not execute git commands. LFS
      pointers are detected and replaced with a visible notice (never treated
      as real content), and both LFS and uninitialized submodule banners on the
      repository page are tappable to open guidance dialogs with copyable
      commands and offline alternatives.

Release: **v2.5.0** (2026-12-20, offline images, backup/restore, sync UX and
capability guidance).

## Phase 4 — Ebook mode: bookshelf, docsify and reading experience

**Current highest-priority subsystem.** PullRead reads all kinds of repositories
— Markdown notes/docs, book-shaped docs sites (for example datawhalechina
open-source books, GitBook/mdBook repositories, docsify/docusaurus projects and
project docs folders) and source-code repositories — with Markdown-centric
reading as the core job. Ebook mode is an enhancement for repositories that
clearly look like books: it must stop feeling like a side feature bolted onto
notes and become a first-class shelf + book reader comparable to mainstream
ebook apps, while ordinary note and code repositories keep their existing
browsing and reading support. Existing note reading and user-created chapter
lists must keep working.

### Bottom-tab responsibilities (woven into 4.1–4.4)

The intended model is clear even though some surfaces overlap today:
Repositories is the primary library for every cloned repository and local mirror
— Markdown notes/docs, book-shaped repositories and source-code repositories
alike, since most repositories are not books. File-tree browsing and source-code
viewing stay core capabilities there. Bookshelf is an enhancement layer for
repositories that clearly look like books or docs sites, and Tabs is
intentionally a browser-style multi-open view over Repositories. Keep the
four-tab layout and refine boundaries within the existing ebook work:

- [x] **Repositories** remains the primary home for cloned repositories and
      local mirrors: repository management, pull/sync, update inbox, file-tree
      browsing, source-code viewing, note reading and general reading entries
      (continue/recent reading, starred, tags, global search). Do not strip
      those entry points out of this tab for non-book repositories.
- [x] **Bookshelf** is a scoped enhancement, not a second generic home: it
      aggregates detected repo-as-book candidates and user-created ebook
      collections with shelf UX (covers, reading progress, resume, filters,
      metadata). It complements Repositories, links back to the source
      repository, and must never be required to use ordinary note or
      source-code repositories.
- [x] **Tabs** keeps its intentional browser-style model: one tab per opened
      repository with its own navigation stack, plus new-tab, overview,
      switching, closing and an explicit exit back to the previous bottom tab.
      Polish discoverability, empty state and session preservation instead of
      reducing it to a library or changing the navigation structure.
- [x] Where books/reading surfaces appear in both Repositories and Bookshelf,
      make the distinction explicit in placement and labels and cross-link them
      rather than moving general note features into the shelf.
- [x] Add navigation/widget tests for tab switching, browser-style tab sessions
      (open/switch/close/exit with per-tab state), bookshelf-as-enhancement
      discovery/add flow, empty states and English/Chinese tab labels.

Implemented boundaries: Repositories (`home_page.dart` + `repo_page.dart`) keeps
repository management, file-tree browsing, note reading and general reading
entries; Bookshelf (`books_home_page.dart`) aggregates detected/user books with
cross-links to their source repository; Tabs (`reader_tabs_page.dart`) hosts
browser-style sessions with an overview, live tab switching/closing, stable
per-tab navigation stacks and an explicit exit affordance. Covered by
`reader_tabs_test.dart`, `reader_tabs_ui_test.dart`,
`bookshelf_discovery_ui_test.dart`, `bookshelf_redesign_ui_test.dart` and
`i18n_test.dart`.

### 4.1 Repo-as-book detection and onboarding

- [x] Auto-discover book candidates in every cloned repo and local mirror
      instead of only showing manually created `UserBook`s. Persist an index in
      `.meta` and refresh incrementally after clone, pull, local re-mirror and
      note rescan; remove stale entries without touching repo files.
- [x] Recognize common book/documentation layouts with low false positives:
      docsify (`index.html` with `$docsify`, including nested site roots such as
      `docs/index.html`), mdBook (`book.toml` + `SUMMARY.md`), GitBook
      (`SUMMARY.md`), MkDocs (`mkdocs.yml` `nav`), Docusaurus
      (`docusaurus.config.*` + `sidebars.*`), VuePress/VitePress config,
      manifests, and READMEs linked to ordered chapter files. Generic `docs/`
      and `doc/` folders are not treated as books, and ordinary repository roots
      are not inferred as books without an explicit book signal. Exclude
      `.git`, `.meta`, vendor/build/dependency directories and media-only
      folders.
- [x] Extract book metadata into the index: title (config/manifest/README H1/
      repo name fallback), author/description if present, cover image if the
      repo ships one (otherwise synthesize a cover in the bookshelf).
- [x] Support multiple books in one repository (`rootPath` per book) and merge
      detected candidates with user-created books without duplicates. Detect the
      user's existing book on the same `rootPath` first and keep its chapter
      order authoritative.
- [x] Surface detected books: repository page shows a book card/banner (format,
      chapter count, "Add to shelf / Start reading"); bookshelf shows a discoverable
      section or direct add flow; opening a strongly detected book offers a
      one-tap add. Handle missing chapters (file deleted/renamed by pull) with
      clear refresh/removal actions.
- [x] Tests use synthetic fixtures modelled on real repos (datawhalechina-style
      docsify books, mdBook/mkdocs/docusaurus fixtures, monorepo with multiple
      book roots) covering detection, dedupe, cache refresh and stale removal.
- [x] Keep Repositories the primary home for every repository: detected book
      cards are an enhancement ("Add to shelf" / "Start reading") alongside the
      normal file-tree/code-viewing, note and repository features, never a
      replacement for them.

Implemented in `lib/src/books/book_formats.dart`, `book_outline.dart`,
`book_index.dart`, and `book_shelf.dart`: format detectors cover docsify,
mdBook, MkDocs, Docusaurus, VuePress/VitePress, GitBook `SUMMARY.md`, manifests
and README-linked books with ordered chapter files while excluding dependency and
build folders as well as generic `docs/`/`doc/` developer documentation;
candidates persist under `<parent>/.meta/book_index/<source>.json`, merge with
user books by normalized root without duplicates, and refresh after clone,
pull, local re-mirror and note rescans. Repository cards, the bookshelf
"Detected in repositories" section, one-tap add-to-shelf and missing-chapter
refresh/removal actions use the shared `BookCandidateCard` and book reader. The
repository-page "Books in this repository" section is controlled by Settings →
Repositories & Sync and is hidden by default.

### 4.2 Docsify compatibility (known weak spot)

- [x] Replace regex-only `$docsify` parsing with a small safe JS-object-literal
      parser (no `eval`): quoted/unquoted keys, single/double/backtick strings,
      trailing commas, comments, booleans, arrays/maps, `window.$docsify`
      assignments anywhere in `index.html` scripts. Support configs at both the
      repository root and nested site roots (e.g. `docs/index.html`).
- [x] Read and honour the config fields that affect navigation and paths:
      `loadSidebar` (`true`/custom relative path), `basePath`, `alias`
      string/map with wildcards, `homepage`, `ext`, `relativePath`,
      `loadNavbar`, `coverpage`, `subMaxLevel`, `maxLevel`, `notFoundPage`,
      `auto2top`.
- [x] Implement docsify routing correctly across chapters, internal links and
      assets: `#/route`, extensionless routes, `route.md`, `route/README.md`,
      `route/index.md`, percent-encoded and mixed Chinese paths, `basePath`
      joining, `alias` substitution, sidebar links relative to the sidebar/
      base directory, and `#anchor` fragments. `homepage` selects the initial
      page; `_sidebar.md`, `_coverpage.md` and `_navbar.md` never become normal
      chapters (use `_coverpage.md` as optional cover metadata if useful).
- [x] Make every in-book link navigate inside the Pages site: sidebar entries,
      rendered relative `.md` links, docsify `#/` links, alias links and links
      from README/index all resolve to `BookPage`s; external links open in the
      browser; unknown/missing routes show an actionable placeholder instead of
      exiting or 404ing. Images/resources under `basePath` resolve through
      `/repo/` and the offline image proxy.
- [x] Preserve real sidebar structure: nested lists, group headings/non-link
      labels, duplicate or encoded links, section depth (`subMaxLevel`/indent),
      external entries (open externally or show disabled), and custom sidebar
      file names. Do not silently drop an entire section because one link fails.
- [x] Fixture tests for custom `loadSidebar`, nested `docs/` site roots,
      `basePath` + `alias` + `homepage`, Chinese/percent-encoded paths, relative
      and `#/` links, anchors, coverpage/navbar exclusion and missing routes;
      verify a datawhalechina-style repository opens as a complete book.

### 4.3 Bookshelf tab redesign (mainstream ebook layout)

- [x] Replace the plain card list in `BooksHomePage` with a mainstream shelf:
      top "Continue reading" hero card (cover, title, last-read chapter, overall
      progress, one tap resumes exact chapter/position), recent/reading row, and
      a responsive cover grid (2–3 columns on phones, more on tablets/landscape)
      with progress bars and reading status badges.
- [x] Cover presentation: deterministic generative covers (title typography +
      theme-aware gradients) when the repo has no cover, real detected cover
      images when available, consistent aspect ratio, text truncation and
      long-title handling.
- [x] Shelf controls: in-shelf search, group/filter by source repo/format/
      reading status (reading/unread/finished), sort by recent reading/title/added,
      pinned books, book detail sheet/page (cover, metadata, chapter list with
      progress, continue/restart/mark finished, edit chapters, remove) and a
      clear entry point for creating a book from a repo tree or adding a
      detected book.
- [x] Persist shelf metadata (last opened, reading status, per-book progress,
      pin, format) in `.meta` so it survives pulls, restarts and backup/restore;
      auto-refresh when repos/mirrors change (new clone, local sync, returning
      from reader/repo page); keep large shelves smooth with cached indexing and
      lazy rendering.
- [x] Keep all existing capabilities reachable (reorder/indent/remove chapters,
      root switching, numbering toggle, generated sidebar files) and add
      sensible empty/loading/error states that point users to detected books.
- [x] Interaction/accessibility polish: touch targets, semantics labels, dynamic
      type, phone/tablet layout tests and widget tests for resume, filtering,
      sorting and status transitions.
- [x] Keep Bookshelf scoped as a repository enhancement rather than a second
      home: present detected/user books with shelf UI while Repositories keeps
      repository/note management, file-tree browsing and code viewing; provide
      clear cross-links between a book and its source repository and avoid
      duplicating non-book note feeds on the shelf.

Implemented in `lib/src/books/book_shelf.dart` (enriched `ShelfBook` view model),
`lib/src/git/repo_meta.dart` (persisted `bookShelf` metadata: status, pin,
added/opened time, progress, format) and `lib/src/ui/books/` (`book_cover.dart`
generative/real covers, `bookshelf_widgets.dart` hero/recent/grid cards,
`bookshelf_controls.dart` search/filter/empty/error controls,
`book_detail_sheet.dart` metadata/chapter progress/actions, and
`books_home_page.dart` state, sorting, filtering and resume routing).
Continue-reading hero and recent cards open Pages mode directly at the saved
chapter, restoring its scroll position; detail sheets cross-link to the source
repository and existing editor/book-home flows keep chapter editing and root
switching reachable.

### 4.4 Ebook reading experience (Pages mode)

- [x] Bring book reading chrome to mainstream ebook level: persistent/book
      header (book title + chapter title + chapter x/y + overall progress),
      TOC drawer with current-chapter highlight and auto-scroll to current,
      prev/next chapter pager and end-of-chapter next-chapter action, book-level
      search with jump-to-hit, bookmarks/annotations scoped to the book, and
      quick access to reading appearance (theme/font/line height/margin shared
      with note reader).
- [x] Reliable progress: save per-chapter scroll position/heading and overall
      book progress with debounce on scroll, chapter change and exit; restore
      exact position on reopen; update shelf progress and "Continue reading" immediately;
      handle missing/moved chapters and pull updates without corrupting saved
      position.
- [x] Navigation comfort: Android back returns to the previous chapter/book
      context instead of losing place (with sensible exit behaviour at book
      home), in-book links/anchors/docsify routes switch smoothly without white
      flashes or losing scroll containers, preload the next chapter, and show
      loading skeletons/progress for slow renders.
- [x] Reader integration: bookmarks, highlights/notes, copy/share chapter,
      image viewer/page proxy, typography overrides and keep-screen-on all work
      identically in book mode; mobile gestures do not conflict with selection,
      drawer or pager.
- [x] Offline/media: book covers, relative images and remote images use the
      local server/cache and offline retry placeholder; pre-cache images for a
      whole book; verify math, Mermaid, details blocks, notebooks referenced as
      chapters and code highlighting inside book chapters.
- [x] Tests: bridge/widget tests for chapter switching, deep links, progress
      save/restore, back navigation, TOC current highlight, book search
      navigation, missing-chapter fallback and large-book performance.
- [x] Preserve the browser-style Tabs model (one tab per opened repository with
      independent navigation stack, overview, new/close tab and exit back to the
      previous bottom tab): polish session preservation across tab switches,
      empty state and exit affordance, and let book reading integrate with the
      tab context instead of fighting it.

Implemented in `lib/src/books/book_site.dart` (overall progress and home target),
`lib/src/books/book_navigation.dart` (chapter back-history), `lib/src/ui/reader/`
(`reader_book_header.dart`, `reader_appearance_sheet.dart`,
`book_reader_sheets.dart`, `web_reader_page_book.dart`, localized chrome and
find bar), `local_reader_server.dart` (missing-chapter
placeholder JSON, search hit fractions, notebook chapters, localized site UI
labels), `assets/reader/reader.js`/`reader.css` (TOC auto-scroll, jump-to-hit
chapter search, next-chapter preload, missing/unknown route placeholders,
loading shimmer), and stable-id tab sessions in `reader_tab_controller.dart` /
`reader_tabs_page.dart`. Book chrome strings and JS labels are supplied through
`AppStrings` in both English and Simplified Chinese; whole-book image pre-cache
reuses the offline image prefetch dialog restricted to the book's chapter paths.

### 4.5 English-first localization foundation

- [x] Add the in-app localization layer under `lib/src/i18n/`: `AppStrings`
      (key-based English and Simplified Chinese tables, placeholder
      formatting), `AppLocale` option resolution (`system` / English / Simplified
      Chinese) and a `LocalizationsDelegate` + `context.s(key)` helper.
- [x] Default the app interface to English, wire `MaterialApp.locale`,
      `supportedLocales`, `flutter_localizations` delegates and refresh on
      preference change; add a language selector to Settings.
- [x] Migrate the app shell, startup error page, bottom navigation, settings
      category index, ebook/bookshelf tab and reader-tab titles to English
      strings; keep the preference (`appLanguage`) in `AppPrefs` and include it
      in the backup allowlist.
- [x] English repository documentation: swap `README.md` to English, keep the
      Chinese README as `README.zh-CN.md`, translate `CHANGELOG.md`,
      `THIRD_PARTY_NOTICES.md` and `design/` notes to English, and update
      `pubspec.yaml`/store metadata to English.
- [x] Tests: `AppStrings` key parity/completeness, locale resolution and
      preference persistence, system-default rendering plus English/Chinese
      switch and updated widget tests for translated shell labels.

Release: **v2.6.0** (ebook mode, bookshelf redesign, docsify support, reading
experience and English-first foundation).

## Phase 5 — English-first localization completion

Goal: every user-visible surface follows the system language by default with
complete English and Simplified Chinese parity, with no hardcoded display
strings left in new code.

- [x] Migrate the remaining Flutter UI strings to `AppStrings`: home/repository
      feed, clone/add-repository dialogs, repository page and capability
      guidance, file browser, search (in-repo and global), tags, bookmarks,
      annotations, update inbox, recent reading, image/photo actions, editor and
      write-back messages.
- [x] Migrate all Settings subpages (reading/display, appearance, repository and
      sync, file display, storage and data, about, diagnostics, backup/restore)
      and the settings search index so both English and Chinese queries resolve.
- [x] Migrate error, snackbar and diagnostics strings from services (sync
      errors, backup/import validation, local folder write-back, storage) to
      localizable messages instead of pre-formatted Chinese text.
- [x] Localize the bundled WebView frontend (`assets/reader/reader.js` and
      `reader.css`): pass the active language to the reader, translate sidebar,
      search, pager, TOC, selection toolbar, annotation, image/offline
      placeholders and Mermaid error messages, and keep Chinese behaviour.
- [x] Migrate ebook/book-mode chrome and bookshelf strings (phase 4 additions)
      and the WebView `<html lang>` metadata; ensure code/math/number formatting
      stays locale-neutral.
- [x] Tests: key parity plus a lint-like audit that fails on new hardcoded CJK
      display literals in `lib/src` and `assets/reader/reader.js`; widget tests
      for English/Chinese switching across major pages; screenshot/manual checks
      for long English labels (overflow and truncation).
- [x] Keep `README.md` / `README.zh-CN.md` and `THIRD_PARTY_NOTICES.md` in sync
      as features land; every release note is written in English. Both READMEs
      cover the current feature set and the notice inventory matches the
      dependency cleanup shipped in v3.1.0.

Release: **v2.7.0** (English-first interface and localization completion).

## Phase 6 — Search and organization

- [x] Search syntax: quoted phrases, AND/OR, field filters (`title:`, `path:`,
      `tag:`), regex mode; relevance ranking and better snippets.
      Implemented in `search_query.dart` and wired through repository/global
      search: quoted phrases, implicit/explicit AND, OR / `|`, `title:`,
      `path:`, `tag:` filters, `/regex/` mode with invalid-query feedback,
      path/tag-aware relevance sorting and snippets ranked by matched terms.
- [x] In-document find improvements where practical (whole word, wrap, count).
      The WebView find bar gained whole-word and wrap toggles (with active match
      count and wrap-aware prev/next disabling), and the Markdown editor's find
      and replace-all gained whole-word matching.
- [x] Tag management: rename, merge, delete with index rebuild; tag picker.
      Tag page actions store merge/rename/delete rules under
      `<parent>/.meta/tag_overrides/` so repository files stay untouched while
      tag scans, reader metadata and search stay consistent; the Markdown editor
      exposes a tag picker that edits local front matter without disturbing
      other fields or line endings.
- [x] Collections: named collections of notes stored in each source's `.meta`
      metadata, managed from the reader menu (inline create/add/remove), with a
      cross-source page grouped by collection for opening and removal.
- [x] Saved searches: name and persist the global search query with its
      content/title mode and source filter, list them on the empty search
      screen and include them in backup settings.
- [x] Reading queue: add/remove from the reader menu, persist entries per
      source in `.meta` and browse/open/remove them from a grouped queue page.
- [x] Annotation search: the Annotations page filters highlights and notes by
      quote, note, heading, path and source name with localized counts.
- [x] Notebook conversion: richer `.ipynb` outputs where WebView can safely
      render them (sanitized HTML/table), keep placeholders for unsupported
      types. Safe HTML outputs now convert to sanitized Markdown (headings,
      paragraphs, emphasis, code, safe links, lists, blockquotes, rules) with
      scripts/styles/frames/forms/images/event handlers and unsafe URL schemes
      stripped; complex tables and interactive outputs still fall back to
      `text/plain` or a placeholder.

Release: **v2.8.0**.

## Phase 6.5 — Agent-written code and document reading

Goal: repositories maintained by coding agents are a first-class reading case,
not a side effect of note reading. PullRead should make agent output comfortable
to review on a phone or tablet while staying offline-first and read-only toward
repository content.

- [x] Review what changed after pull: surface changed files in the update inbox
      with a before/after or diff view, a changed-line summary and jump-to-change
      navigation; keep review state local in `.meta`.
- [x] Code reading depth: go-to-line, whole-word/regex find options, broader and
      more accurate code outlines/language coverage, encoding and line-ending
      status with reopen/save conversion, and clear large-file safeguards.
      Read-only code files show their encoding/line-ending status and can be
      reopened with another decoding; local Markdown saves preserve CRLF and can
      convert encoding/line endings. The code viewer keeps the 5 MB preview
      bound with an explicit truncation banner and caps outline extraction.
- [x] Live HTML and SVG preview: render standalone `.html`/`.svg` files with
      source/preview switching; JavaScript disabled by default with explicit
      per-document permission, a strict navigation policy and external links
      opened outside the preview.
- [x] Common repository artifacts: show rather than hide PDF, Office documents,
      audio/video and other binaries in the file tree; preview through platform
      viewers where possible and fall back to a hex view.
- [x] Immersive reading chrome: hide bars while scrolling, tap to toggle full
      screen, and restore chrome via scroll-up, tap or system back across note,
      book and code views (no floating exit control).
- [x] Loose-file entry: accept a single Markdown/notebook/HTML file from the
      system share sheet or Files app for temporary offline reading without
      requiring a repository clone.

Implemented review: `lib/src/review/change_review.dart` stores the latest pull
snapshot (paths, added/deleted state, line summary, size-limited diff and
reviewed set) in the repository `.meta` JSON; `diff_parser.dart` parses unified
diffs into numbered lines and hunk jump points; `GitSyncService` captures the
snapshot in the pull isolate and reports deletions too; `updates_page.dart`
shows file stats with review actions and `change_review_page.dart` provides the
diff viewer, file/change navigation and reviewed markers.

Implemented code depth: `text_encoding.dart` adds line-ending detection and
conversion plus explicit-encoding decoding; `code_outline.dart` recognizes more
languages (C#, Ruby, PHP, Swift, SQL, Lua, R, C/C++ enums/unions/namespaces);
`code_viewer.dart`, `code_view.dart`, `text_format_labels.dart` and
`text_format_dialog.dart` add encoding/line-ending status, read-only reopen with
an explicit encoding, and local-editor save conversion; `markdown_editor.dart`
normalizes edits to LF and writes the chosen line ending/encoding back.
`markdown_editing_controller.dart` splits the highlight controller out of the
editor.

Implemented live HTML/SVG preview: `NoteFile.isStandalonePreview` routes
`.html`, `.htm` and `.svg` to `StandalonePreviewPage`:
`lib/src/ui/reader/local_reader_server.dart` adds a preview route serving only
whitelisted static assets and decoding markup to UTF-8 with a permission-aware
CSP; `standalone_preview_policy.dart` defines the CSP and navigation policy
(same-origin preview paths only, external `http`/`https`/`mailto`/`tel` links
opened outside, subframes and other schemes blocked); source mode reuses
`CodeView` with encoding/line-ending metadata and the 5 MB preview limit.
JavaScript stays disabled until the user explicitly allows it for that open
file.

Implemented immersive reading chrome: `lib/src/ui/reader/reading_chrome.dart`
holds the shared chrome state for `WebReaderPage` (notes and book Pages mode)
and `CodeViewerPage`. Scrolling down hides the app bar/footer/breadcrumb,
scrolling up restores them, tapping the reading surface or code view toggles
full screen, and system back restores the chrome. There is no floating exit
control; the reader WebView keeps a constant platform-view size and receives
header/footer clearance through CSS insets with scroll compensation, so hiding
chrome during a fling cannot trigger Android WebView scroll reversal. The
`autoHideChrome` setting keeps the header permanently visible when disabled.
`reader.js` reports non-interactive content taps as `contentTap` and adds
`direction` values to scroll messages while skipping links, buttons, images,
annotations, selection toolbars and active selections.

Implemented loose-file entry: Android `LooseFileInbox` + `MainActivity` and
manifest `ACTION_VIEW`/`ACTION_SEND` intent filters, plus iOS `LooseFileInbox`
from `AppDelegate`/`SceneDelegate` with `CFBundleDocumentTypes`/
`UTImportedTypeDeclarations` in Info.plist, accept one Markdown, notebook or
HTML file from the share sheet or Files app. Native code copies the incoming
stream/file to a cache path up to 20 MB; `lib/src/local/loose_file_service.dart`
validates names/MIME/extensions, moves the file into an isolated temporary
workspace and `lib/src/ui/loose_file_page.dart` routes it through the existing
`MarkdownViewerPage` or `StandalonePreviewPage` before deleting the workspace
(including `.meta`) on close. `HomePage` drains pending files on startup and on
`fileAvailable` notifications and reports localized errors without touching a
repository.

Implemented common repository artifacts: `NoteScanner` now keeps every regular
file visible and classifies PDF, Office/ebook, archive, media, font, design and
compiled binaries via `NoteFile.isBinaryArtifact`; `LocalFolderService` mirrors
the same known artifact extensions. `ArtifactViewerPage` shows file metadata,
tries the native platform viewer through the `pullread/artifact` channel
(Android `ACTION_VIEW` over a read-only FileProvider cache copy; iOS QuickLook
over a temporary copy) and always falls back to a paginated `HexView` with
offsets, hexadecimal bytes and ASCII. Missing handlers, unsupported platforms
and open failures leave the repository content untouched and show localized
notices above the hex preview. The file tree uses artifact-specific icons and
routes these files through `openNoteFile`.

Release: **v2.9.0** (agent-written code and document reading).

## Phase 7 — WebView-only rendering (native renderer removal)

Native renderer removal is a continuous track interleaved with the phases
above; it must be complete before 3.0.

- [x] **7.1 Freeze and hide**: no new features in `ReaderPane`; remove the
      reading setting entry for choosing the native engine and the reader menu
      entry; make WebView the only normal path except remaining migration call
      sites.
- [x] **7.2 Migrate `.ipynb`**: render converted notebook Markdown in WebView
      (with notebook-specific sanitization and side-store images); verify math,
      images, ANSI cleanup and placeholders.
- [x] **7.3 Migrate split-view / book cases**: replace every remaining
      `ReaderPane` call site in `markdown_viewer.dart`, `web_reader_page.dart`
      and book pages with `WebReaderPage` instances or a shared WebView host.
- [x] **7.4 Migrate editor preview**: replace `markdown_widget` /
      `mermaid_flutter` preview in `markdown_editor.dart` with WebView preview
      (reuse `assets/reader/` frontend).
- [x] **7.5 Delete native rendering code**: remove `reader_pane.dart`,
      `reader_pane_blocks.dart`, `reader_mermaid.dart` and renderer-only
      helpers/parsers; remove engine preference migration (force WebView);
      remove native-only tests.
- [x] **7.6 Remove dependencies**: drop `markdown_widget`, `mermaid_flutter`,
      `flutter_math_fork`, `scroll_to_index` (and evaluate `flutter_highlight`
      for code viewer/editor) once no references remain; update
      `THIRD_PARTY_NOTICES.md` and `LicenseRegistry`.
- [x] **7.7 Frontend hardening**: WebView frame/performance baseline tests,
      Mermaid large-diagram limits, cold-start and memory checks.

Release for deletion complete: **v3.0.0** (breaking internal cleanup; public
behavior preserved).

Implemented 7.1/7.2: removed the reading-settings rendering-engine section,
its settings-search entry and the WebView reader menu's native-renderer action;
mobile note reading always routes to `WebReaderPage` (including `.ipynb`) and
the remaining `ReaderPane` use is a non-mobile/test-host fallback. Notebook
Markdown now stays in the WebView pipeline: single notes and book chapters
convert `.ipynb` cells with ANSI cleanup, table outputs, placeholders and
embedded images; `LocalReaderServer` rewrites `pullread-ipynb://` references to
relative same-origin `/t/<token>/ipynb/<hash>.<ext>` URLs served from
`IpynbImageStore` with key validation, `nosniff`/`no-store` and SVG CSP, and
book search keeps a separate text-only cache so base64 images are not decoded
during full-book search. WebView image taps map side-store URLs back to
`pullread-ipynb://` so gallery/save/share work; removed now-unused renderer
choice strings and updated docs/tests.

Implemented 7.3/7.5: `MarkdownViewerPage` now always routes to
`WebReaderPage` (single notes, notebooks, book chapters and loose files); the
native `ReaderPane`, part file, `reader_mermaid.dart`, math/details/GFM-alert
renderer-only helpers and their native-only tests are deleted. The legacy
`readerEngine` preference, backup whitelist entry and preference tests are
removed; `markdown_viewer_test.dart` covers the WebView route, server content
and initial find query. Updated the file-size ratchet/allowlist, docs and
hardcoded-CJK audit exclusions.

Implemented 7.6: dropped `markdown_widget`, `mermaid_flutter`,
`flutter_math_fork` and `scroll_to_index` from `pubspec.yaml`; `pubspec.lock`
now has 127 hosted packages (also removing transitive `katex_dart`,
`mermaid_core`, `elk`, `provider`, `nested`, `tuple` and
`visibility_detector`). `flutter_highlight` is retained because the native
code viewer and Markdown source editor still need syntax highlighting;
`THIRD_PARTY_NOTICES.md` and its license distribution were updated, and
`LicenseRegistry` needed no change because no bundled asset was added.

Implemented 7.7: rewrote `integration_test/render_perf_test.dart` for the real
WebView pipeline (local server + `WebViewWidget`) to report cold start, page
load, `requestAnimationFrame` scroll frame p50/p95/max/jank and RSS before/load/
scroll, and documented the manual profile procedure in `docs/perf.md`; a real
device run on DIO AN00 (Android 12, profile) is recorded there, and jank is
defined as intervals above 1.5× the median frame interval.
`assets/reader/reader.js` now skips Mermaid sources above 20,000 characters or
500 lines before loading/parsing, keeping the source with a localized
`reader.mermaidTooLarge` notice and copy button; labels, server/JS guard tests
and docs were added.

Implemented 7.4: `lib/src/ui/markdown_preview.dart` starts a temporary
in-memory `LocalReaderServer` for the editor's current unsaved Markdown (with
the mirror root/relative path so local images resolve) and loads the bundled
`assets/reader/` WebView frontend with the active theme, typography and reader
appearance; the copy bridge uses the Flutter clipboard channel, failures show a
localized retry view, and the server is closed when leaving preview or the
editor. `markdown_editor.dart` drops `markdown_widget`, `mermaid_flutter` and
native math/preview helpers; preview widget tests use a fake WebView platform
to verify unsaved content delivery, clipboard bridge and fresh preview sessions.

## Phase 8 — Content sources, sync and distribution

- [x] Private repositories: token/basic auth and SSH key auth
      (GitHub/GitLab/Gitee/GitCode/AtomGit/self-hosted), secure credential
      storage, clear auth error UX.
      Implemented HTTPS token credentials (`UserPass`) and SSH key credentials
      (`KeypairFromMemory`) for clone, remote branch listing, pull,
      check-remote and re-clone; secrets live in `flutter_secure_storage`
      (Keychain/Keystore), are keyed by normalized `host[:port] + username`
      (SSH ids prefixed with `ssh:`), and are never written to URLs,
      `.git/config`, `.meta` or backups. SSH accepts `git@host:owner/repo.git`,
      `git+ssh://` and `ssh://` addresses (optional port/passphrase), pins
      server host keys on first use, rejects changed host keys with the
      fingerprint, exposes saved keys plus trusted host keys for deletion in
      Settings, and can generate a new ed25519 key pair in the app (private key
      filled into the form, public key shown with one-tap copy); the public key
      is also derived and copyable when pasting/importing an OpenSSH key and
      from saved SSH keys in Settings. Optional “Remember credential” keeps
      session-only credentials.
- [x] Update inbox refinements: search changed files, filter by change type,
      mark individual rows read without opening and show per-source review
      progress, with a localized no-match state.
- [x] Scheduled/background pull policy and update conflict handling.
      Background sync is configurable (launch or 15 min/hourly/6 h/daily while
      the app is open, including foreground resumes after the interval) and
      failed or diverged syncs persist per repository, surface on home cards
      and the repository page, and clear after a successful sync.
- [x] Cross-device sync or documented backup workflow for `.meta/`.
      The Data settings backup section adds an in-app “Move to another device”
      guide and latest-backup time, and `docs/backup.md` documents exporting,
      sharing, importing and what metadata/settings are excluded; no cloud
      account or sync service is required.
- [x] TTS / read-aloud with background playback and position persistence.
      The reader menu starts narration from the rendered WebView text (headings,
      paragraphs, list items and table cells; code blocks and diagrams are
      skipped) with the current paragraph highlighted and scrolled into view.
      Android uses a `mediaPlayback` foreground service with system
      `TextToSpeech`, a partial wake lock and notification pause/stop controls;
      iOS uses `AVSpeechSynthesizer` with a playback audio session and the
      `audio` background mode. The in-app bar provides pause/resume, stop,
      restart and 0.5×–2.0× speed persisted in settings; read-aloud position is
      stored per note/chapter in `.meta` and book mode continues into the next
      readable chapter.
- [x] Export books to EPUB from Book details (self-contained EPUB 3 with
      embedded images/cover, rewritten chapter links and well-formed XHTML).
- [x] Export notes and books to fixed-layout PDF through the bundled WebView
      print pipeline: A4 pages with native Android/iOS export, KaTeX math,
      Mermaid diagrams, highlighted code blocks, wrapped long lines, chapter
      page breaks and the system share sheet; output is independent of screen
      size and reading appearance. No additional rendering dependency.

Release: **v3.1.0** (2026-12-26, WebView-only rendering, EPUB/PDF export, scheduled sync and conflict handling, cross-device backup guide and read-aloud).
Release: **v3.2.0** (2026-12-27, SSH private repositories with key import/generation and host key pinning).

## Phase 9 — Polish and bug fixing (ongoing)

Release: **v3.2.1+** (patch releases as polish lands).

- [x] Simpler clone and SSH setup: the Add repository dialog only collects the
      address and optional branch, looks up saved credentials automatically
      (showing the selected key/token and linking to Settings when an SSH key
      is missing), and keeps validation errors inline. Add SSH key offers
      built-in mainstream endpoints with only the key required (GitHub uses
      `ssh.github.com:443`; stored GitHub keys also authenticate `github.com`),
      and shorthand `owner/repo` expands only to HTTPS, never SSH.
- [x] In-app update checks: launch and About → Check for updates query the
      latest GitHub Release, compare semantic versions, show release notes and
      offer installation. Android downloads the APK into app cache with
      progress, requests unknown-apps permission when needed and launches the
      system package installer through FileProvider; iOS and other platforms
      open the release page. Launch checks stay silent on failure, manual checks
      report up-to-date and error states, and native version info now comes from
      both Android and iOS.
- [x] Background PDF export: PDF generation no longer shows a blocking modal
      dialog or uses a fixed wall-clock timeout. A global controller mirrors
      progress to an app-wide banner and (on Android) a foreground-service
      notification with cancel, print.js reports per-chapter rendering and
      PDF-writing stages, the hidden WebView is passive so it cannot intercept
      touches, and retained local reader servers stay alive until the export
      finishes even if the reader page is closed. Long 100-chapter books
      complete and open the share sheet when done.
- [x] System integration: Android home screen widget and Android/iOS app-icon
      long-press shortcuts (Continue reading when a note or shelf book is in
      progress, Bookshelf, Search, Update inbox) with localized labels, warm and
      cold-start action routing through the running shell, and a widget state
      payload deduplicated from the home shell.
- [x] Bookshelf cover polish and PDF covers: the shelf keeps its responsive
      cover grid with three covers per row on phones while cards adopt the
      compact 3:4 "Detected in repositories" cover style (8 px corners, no
      shadow) across grid, hero, recent and detail covers. Exported book and note PDFs start with a cover/title page using the
      real cover image or a deterministic generated cover palette shared with
      the app, plus title/author/description/tags and a localized PullRead
      footer; detected-book action buttons wrap cleanly on 320 px screens.
- [x] Reader end-of-note pager: scrolling to the bottom of a note reveals the
      previous/next navigation footer even while the header stays auto-hidden;
      scrolling up, tapping to hide chrome or reloading clears it again.
- [x] Reader header readability and edge-to-edge color: long note titles wrap
      to two lines, and the app bar, system status bar and page share the same
      reader background when the chrome is visible or auto-hidden.
- [x] Reader header cleanup: the note reader title bar drops the redundant
      "Web render" subtitle so long note titles get the full header width.
- [x] Reader menu consolidation: font size and typography are reachable only
      through Reading appearance instead of being duplicated as menu tiles,
      duplicate TOC and Back entries are removed from the overflow menu, and
      raw source sits with the other rendering actions.
- [x] Web reader boot lifecycle: disposing a page or retrying rapidly can no
      longer leak local reader servers, attach a WebView after the page is
      gone, overwrite a newer boot's error state, or run concurrent retry
      loads.
- [x] Dialog lifecycle and async safety: dialogs that create text controllers
      (clone repository, add repository credentials, rename a book chapter,
      create a book from a directory tree) dispose them after the route fully
      closes, guard clipboard/file-picker/key-generation callbacks after
      dismissal, and canceling chapter rename keeps the original title.
- [x] Backup setting type coverage: every key in `AppPrefs` backup allowlist
      has a supported value type, so language, saved searches, repository
      bookshelf visibility, read-aloud speed and auto-hide header preference
      survive backup export/import.
- [x] Settings search coverage: interface language, reading paper color, TOC
      chapter numbering and background sync schedule are searchable from the
      settings search page, and selecting language opens its settings page.
- [x] Metadata decoding safety: malformed or partially restored `.meta` field
      types are ignored instead of crashing repository cards, reading progress,
      bookmarks, stars, recents or read-aloud resume, and the next save rewrites
      the affected state cleanly.
- [x] Selection menu ownership: Android native selection actions route to the
      active reader page, covered pages cannot disable the top page's menu and
      disposing a pushed reader no longer breaks Highlight/Note in the reader
      underneath.
- [x] Code viewer async safety: repeated code-block copy taps restart the
      copied indicator timer, the timer is cancelled on dispose, and stale file
      decode loads cannot overwrite a newer encoding choice.
- [x] Local-folder mirror resilience: unreadable source directories or files
      (revoked permissions, missing mount, transient read errors) keep the
      existing mirror content, skip pruning, and retry on the next sync instead
      of aborting or deleting notes.

## Release procedure (every milestone)

1. Ensure `flutter analyze --fatal-infos` and `flutter test` pass locally; CI
   must be green on `main`. Confirm `AppStrings` English/Chinese key parity and
   that no new hardcoded UI strings were introduced.
2. Update `pubspec.yaml` version to the next strict SemVer `X.Y.Z+N` and add a
   user-facing section `## vX.Y.Z (YYYY-MM-DD)` to `CHANGELOG.md` **in English**. The release
   workflow extracts that section as the GitHub Release body and fails if it is
   missing or empty, so never rely on auto-generated commit notes.
3. Commit as an English Conventional Commit (e.g.
   `chore(release): v2.3.0`) and merge it to `main` via a pull request.
4. Create matching tag `vX.Y.Z` and push it; let the Release workflow build and
   publish the required Android assets: arm64-v8a (`v8a`) and universal
   Android. The unsigned iOS IPA is optional and is attached to the same
   release when the macOS job succeeds; it must not block the release. Do not
   push prerelease tags.
5. Check the published Release includes the `CHANGELOG.md` notes and the two
   required Android assets (plus the optional iOS IPA when built), then update
   this plan's checkboxes and note the released version/date.
