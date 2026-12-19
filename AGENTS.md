# AGENTS.md

**PullRead** is a mobile-first, offline reader for note repositories. It clones a
public Git repository (or mirrors an authorized local folder) onto the device and
renders it with an **offline WebView frontend bundled in `assets/reader/`**:
Markdown, GFM, raw HTML, Jupyter notebooks, math, highlighted code and mermaid
diagrams, plus article TOC, the original directory tree, tags, bookmarks, reading
progress and full-text search. A native Flutter renderer (`ReaderPane`) remains as a
compatibility fallback.

This file is the engineering contract for agent changing the
code. It is descriptive *and* prescriptive: rules marked **must** exist because
ignoring them caused real regressions or data loss. Keep it in sync with the code in
the same commit.

---

## Stack and identity

- **Framework**: Flutter, Dart 3 / Flutter 3.47+. Android and iOS is the release target;
- **Package id**: `com.intersetwq.pullread` for Android `applicationId`/`namespace`
  and the iOS bundle id. Kotlin `MainActivity` lives in
  `android/app/src/main/kotlin/com/intersetwq/pullread/`.
- The Git layer (`git2dart`) is the riskiest part; the reader frontend is vendored,
  not fetched at runtime.
- **Dependency licenses are tracked in `THIRD_PARTY_NOTICES.md`.** When
  `pubspec.lock` or `assets/reader/vendor/` changes, update the inventory; new
  bundled binaries, fonts or JS must be registered in `main.dart`'s
  `LicenseRegistry`. GPL/LGPL/MPL additions need a distribution review before merge.

## Development workflow

### Conventions

- Commits: English Conventional Commits (`feat/fix/chore/docs/test/…`), atomic.
  Push directly without asking for approval.
- Using the GitHub CLI (`gh`) requires explicit user permission.
- Releases use strict semantic versions; never publish prerelease versions.
- Format codes before commit.
- Temporary files go in `temp/` (git-ignored), not the system tmp directory.

**Never build multiple ABIs, a fat APK, or run two builds concurrently** — it OOMs the local machine. 
