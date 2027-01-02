# AGENTS.md

**PullRead** is a mobile-first, offline reader for Git knowledge repositories,
including human-maintained note/learning repositories and repositories written by
coding agents. It clones a Git repository (or mirrors an authorized local folder)
onto the device and renders it with an **offline WebView frontend bundled in
`assets/reader/`**: Markdown, GFM, raw HTML, Jupyter notebooks, math, highlighted
code and mermaid diagrams, plus article TOC, the original directory tree, tags,
bookmarks, reading progress and full-text search. Repository content is read-only;
the WebView frontend is the only Markdown renderer.

This file is the engineering contract for agent changing the
code. It is descriptive *and* prescriptive: rules marked **must** exist because
ignoring them caused real regressions or data loss. Keep it in sync with the code in
the same commit.

---

## Stack and identity

- **Framework**: Flutter, Dart 3 / Flutter 3.47+. Android and iOS is the release target;
- **Package id**: `com.intersetwq.pullread` for Android `applicationId`/`namespace`
  and the iOS bundle id. The dedicated universal Android release APK uses
  `com.intersetwq.pullread.universal`. Kotlin `MainActivity` lives in
  `android/app/src/main/kotlin/com/intersetwq/pullread/`.
- The Git layer (`git2dart`) is the riskiest part; the reader frontend is vendored,
  not fetched at runtime.
- **Dependency licenses are tracked in `THIRD_PARTY_NOTICES.md`.** When
  `pubspec.lock` or `assets/reader/vendor/` changes, update the inventory; new
  bundled binaries, fonts or JS must be registered in `main.dart`'s
  `LicenseRegistry`. GPL/LGPL/MPL additions need a distribution review before merge.

## Development workflow

### Language policy

- **All repository documentation is written in English**, including `README.md`,
  `PLAN.md`, `AGENTS.md`, `CHANGELOG.md` release notes, `THIRD_PARTY_NOTICES.md`
  and `design/` notes. The Chinese README lives in `README.zh-CN.md` and must
  stay in sync with `README.md`.
- **The app interface is English-first.** English is the default locale;
  Simplified Chinese is available through the in-app language setting and the
  system-following option. Every user-facing string must go through the
  `lib/src/i18n/` `AppStrings` layer (`context.s('key')` / `AppStrings` keys);
  never hardcode display text in widgets, dialogs or error messages. New keys
  must exist in both the English and Chinese tables.
- **Incremental migration is allowed, but must not grow.** Existing hardcoded
  Chinese UI strings are being migrated phase by phase; when you touch a screen
  or error path, move its user-facing strings to `AppStrings` instead of adding
  more literals.

### Conventions

- Commits: English Conventional Commits (`feat/fix/chore/docs/test/…`), atomic.
- Branch workflow: **never push directly to `main`**. Work on a topic branch
  and merge changes through a pull request after CI passes.
- GitHub CLI (`gh`): use sparingly to avoid rate limits and account risk
  control. Do not poll, watch or repeatedly query Actions runs/logs, and do
  not trigger or rerun workflows via `gh` unless specifically needed. Combine
  related changes into one pull request where practical.
- Good first issues: at most a few (2–3) small, well-scoped, non-blocking
  `good first issue` tasks may be opened per day; tie them to the roadmap or
  cleanup work and keep them independently completable.
- Releases use strict semantic versions; never publish prerelease versions.
- Every release **must** include a `CHANGELOG.md` section headed
  `## vX.Y.Z (YYYY-MM-DD)` with user-facing release notes **in English**. The
  release workflow extracts that section for the GitHub Release body and fails
  if it is missing; do not rely on GitHub's auto-generated "Full Changelog" link.
- Every release **must** publish the two Android assets: arm64-v8a (`v8a`)
  and universal Android APK. The arm64 asset keeps the main package
  `com.intersetwq.pullread`; the universal asset is named
  `app-universal-release.apk` and uses the dedicated package
  `com.intersetwq.pullread.universal`. Both APKs **must** share the same
  monotonic `versionCode` from the `pubspec.yaml` build number; never build
  the arm64 asset with `--split-per-abi`, because Flutter adds a `+2000` ABI
  offset that makes upgrades fail (`-25`). The unsigned
  iOS IPA is optional because GitHub-hosted macOS runners are not guaranteed
  for free accounts; when the iOS job succeeds it is attached to the same
  release, and a cancelled or failed iOS job must not block the Android
  release.
- No Dart source file may exceed 1500 lines; split before growing. Existing
  oversized files must shrink when touched.
- The WebView frontend is the only Markdown renderer; do not reintroduce a
  native Flutter rendering path or keep legacy engine preferences.
- Follow `PLAN.md` for the active development roadmap and release cadence.
- Format codes before commit.
- Temporary files go in `temp/` (git-ignored), not the system tmp directory.

**Never build multiple ABIs, a fat APK, or run two builds concurrently** — it OOMs the local machine. This applies to local development builds; in release CI the Android job must build the universal APK in a separate sequential step after the arm64-v8a APK (never concurrently).
