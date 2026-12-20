# PullRead Development Plan

Status: active. This plan drives the next major development cycle. It is a living
document: update the checkboxes and dates as work lands.

## Vision

PullRead should be the best mobile reader for Git-backed Markdown knowledge bases:

- **One rendering stack**: offline WebView frontend is the only Markdown renderer.
  Markdown rendering by hand-written Flutter widgets is too fragile and is being
  removed.
- **A real reading experience**: highlights, excerpts, annotations, typography,
  accessibility and long-form comfort — not just file browsing.
- **Complete offline usage**: cached remote images, reliable large-repo sync and
  exportable/backupable reading metadata.
- **Fast, precise retrieval**: search syntax, filtering, ranking and annotation
  search.
- **A maintainable codebase**: small Dart files, clear boundaries, tested
  migrations and regular strict-SemVer releases.

## Engineering rules for this cycle

- **No Dart file over 1500 lines.** New files should stay small (prefer < 800
  lines); split widgets, bridges, models and helpers before they grow. Existing
  oversized files are listed in the ratchet table below and must shrink when
  touched. Never add lines to a file already over the limit.
- **WebView is the Markdown engine.** Do not add features or fix rendering bugs in
  `reader_pane.dart`; only changes required to delete it are allowed there.
- **Dependencies are allowed.** Add what improves quality, but every change to
  `pubspec.lock` or `assets/reader/vendor/` must update `THIRD_PARTY_NOTICES.md`,
  and bundled binaries/fonts/JS must be registered in `LicenseRegistry`.
- **Releases are strict SemVer.** Bump `pubspec.yaml` (`X.Y.Z+N`), commit, create
  the matching `vX.Y.Z` tag and push the tag. GitHub Actions builds the arm64 APK
  and publishes the Release; no prerelease tags, ever. Use `gh` only with explicit
  user permission, so the tag-push workflow is the normal release path.
- **Temporary files** go in `temp/`.

### File-size ratchet (must not grow)

| File | Current lines | Action |
| --- | ---: | --- |
| `lib/src/ui/reader/reader_pane.dart` | ~2706 | To be deleted with native renderer |
| `lib/src/ui/reader/reader_pane_blocks.dart` | part file | To be deleted with native renderer |
| `lib/src/ui/reader/web_reader_page.dart` | ~790 | Split into bridge/chrome/links/annotations parts |
| `lib/src/ui/home_feed.dart` | ~1341 | Keep under limit |
| `lib/src/ui/repo_page.dart` | ~1350 | Keep under limit |
| `lib/src/ui/markdown_editor.dart` | ~1006 | Preview migration target |
| `lib/src/local/local_folder_service.dart` | ~1034 | Keep under limit |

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
- [ ] Optional list of interface languages (extract hardcoded strings, add
      English first). Deferred: optional, not blocking v2.4.0.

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

## Phase 4 — Search and organization

- [ ] Search syntax: quoted phrases, AND/OR, field filters (`title:`, `path:`,
      `tag:`), regex mode; relevance ranking and better snippets.
- [ ] In-document find improvements where practical (whole word, wrap, count).
- [ ] Tag management: rename, merge, delete with index rebuild; tag picker.
- [ ] Collections / reading queue / saved searches; annotation search.
- [ ] Notebook conversion: richer `.ipynb` outputs where WebView can safely
      render them (sanitized HTML/table), keep placeholders for unsupported
      types.

Release: **v2.6.0**.

## Phase 5 — WebView-only rendering (native renderer removal)

Native renderer removal is a continuous track interleaved with the phases
above; it must be complete before 3.0.

- [ ] **5.1 Freeze and hide**: no new features in `ReaderPane`; remove the
      reading setting entry for choosing the native engine and the reader menu
      entry; make WebView the only normal path except explicit compatibility
      call sites.
- [ ] **5.2 Migrate `.ipynb`**: render converted notebook Markdown in WebView
      (with notebook-specific sanitization and side-store images); verify math,
      images, ANSI cleanup and placeholders.
- [ ] **5.3 Migrate split-view / book cases**: replace every remaining
      `ReaderPane` call site in `markdown_viewer.dart`, `web_reader_page.dart`
      and book pages with `WebReaderPage` instances or a shared WebView host.
- [ ] **5.4 Migrate editor preview**: replace `markdown_widget` /
      `mermaid_flutter` preview in `markdown_editor.dart` with WebView preview
      (reuse `assets/reader/` frontend).
- [ ] **5.5 Delete native rendering code**: remove `reader_pane.dart`,
      `reader_pane_blocks.dart`, `reader_mermaid.dart` and renderer-only
      helpers/parsers; remove engine preference migration (force WebView);
      remove native-only tests.
- [ ] **5.6 Remove dependencies**: drop `markdown_widget`, `mermaid_flutter`,
      `flutter_math_fork`, `scroll_to_index` (and evaluate `flutter_highlight`
      for code viewer/editor) once no references remain; update
      `THIRD_PARTY_NOTICES.md` and `LicenseRegistry`.
- [ ] **5.7 Frontend hardening**: WebView frame/performance baseline tests,
      Mermaid large-diagram limits, cold-start and memory checks.

Release for deletion complete: **v3.0.0** (breaking internal cleanup; public
behavior preserved).

## Phase 6 — Content sources, sync and distribution

- [ ] Private repositories: token/basic auth (GitHub/GitLab/Gitee/self-hosted),
      secure credential storage, clear auth error UX.
- [ ] Scheduled/background pull policy and conflict/update inbox refinements.
- [ ] Cross-device sync or documented backup workflow for `.meta/` (design after
      export/import exists).
- [ ] TTS / read-aloud with background playback and position persistence.
- [ ] Export to PDF/EPUB if evaluation shows clear value.

Release: **v3.1.0+** per feature.

## Release procedure (every milestone)

1. Ensure `flutter analyze --fatal-infos` and `flutter test` pass locally; CI
   must be green on `main`.
2. Update `pubspec.yaml` version to the next strict SemVer `X.Y.Z+N` and add a
   user-facing section `## vX.Y.Z (YYYY-MM-DD)` to `CHANGELOG.md`. The release
   workflow extracts that section as the GitHub Release body and fails if it is
   missing or empty, so never rely on auto-generated commit notes.
3. Commit as an English Conventional Commit (e.g.
   `chore(release): v2.3.0`), push `main`.
4. Create matching tag `vX.Y.Z` and push it; let the Release workflow build and
   publish the three required assets: iOS, Android arm64-v8a (`v8a`), and
   universal Android. Do not push prerelease tags.
5. Check the published Release includes the `CHANGELOG.md` notes and all three
   assets, then update this plan's checkboxes and note the released version/date.
