# Changelog

Official release notes for PullRead. Add entries under the matching version
heading before releasing; CI extracts the `vX.Y.Z` section as the GitHub Release
body.

## v2.5.0 (2026-12-20)

### Offline reading and data safety

- Added "Pre-cache remote images" to the repository page: scans remote images in
  notes (Markdown, reference-style links, HTML `<img>`/`srcset`, ignoring code
  samples and badges), shows progress, supports cancellation, skips
  already-cached entries, retries failures and summarises the result.
- Remote images in the reader now go through the local read-only proxy and reuse
  the 200 MB disk cache; ETag/Last-Modified conditional refresh is supported,
  cached copies are replayed offline, and missing or failed images show a
  retryable placeholder instead of issuing direct external requests.
- Added backup and restore: export/share a ZIP containing `.meta` metadata and
  allowlisted settings; importing takes a safety snapshot, validates paths,
  symlinks and entry conflicts, then merges the data (overwriting present files
  and keeping extra local records) and refreshes settings immediately. Backups
  contain neither local-folder authorisation nor repository content.
- Added an optional weekly local auto-backup that keeps the latest 5 copies;
  settings search now covers export backup / import backup / weekly auto-backup.
- Improved large-repository sync: cloning reports progress and supports
  cooperative cancellation; pull and remote checks show progress with a more
  sensible no-progress timeout. Sync errors are translated into actionable
  messages (empty repository, private repository/authentication failure, bad
  URL, network failure, out of storage, …).
- Git LFS and uninitialised submodule notices on the repository page are now
  tappable, opening guidance with copyable commands; the reader and code viewer
  clearly mark LFS pointer files and explain how to obtain the real content.
- Fixed storage usage accounting: metadata now covers both `repos/.meta` and
  `local/.meta`, and `.meta` is excluded from content size to avoid double
  counting.

## v2.4.0 (2026-12-20)

### Reading typography and comfort

- Added body font family, alignment, paragraph spacing and first-line indent
  settings, with per-repository/per-book overrides on top of global defaults.
- Added an extra dynamic-type multiplier that works with system text scaling and
  stays within a readable range.
- The reader and code pages now apply paper colours (white/sepia in light mode,
  soft dark/OLED black in dark mode) and typography preferences.
- Unified the image lightbox/gallery, zoom, save and share interactions, and
  improved footnote return positioning.
- Added semantic labels and accessibility details to reader controls.

## v2.3.0 (2026-12-19)

### Annotations, bookmarks and reading records

- Added a paragraph-level annotation data model with local storage, selection
  capture, exact/prefix/suffix re-anchoring and annotation list/editing.
- Bookmarks support excerpts; annotations and bookmarks are included in search
  and in Markdown/JSON export.
- The WebView reader gained a selection action bar and annotation highlight
  interaction, split into bridge, toolbar, link and control modules.
- The release pipeline now publishes all three assets: iOS, Android arm64-v8a
  and universal Android.

## v2.2.0 (2026-12-19)

### Diagnostics and engineering guardrails

- Added an in-app diagnostic log ring buffer with redaction and an export/share
  page.
- Added a 1500-line Dart source file limit check and CI validation.
- Refined engineering conventions, the development roadmap and stable SemVer
  release rules.
- Cleaned up stale documentation, assets and icons, and unified in-app page
  identifiers.
