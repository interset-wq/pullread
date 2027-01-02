# PullRead Development Plan

Status: current release **v4.1.1** (2027-01-02); active development on `main`.

This document keeps the product direction, current baseline and open backlog.
Shipped history lives in [`CHANGELOG.md`](CHANGELOG.md), the engineering contract
in [`AGENTS.md`](AGENTS.md), and development/release steps in
[`CONTRIBUTING.md`](CONTRIBUTING.md).

## Product direction

PullRead is an offline-first mobile reader for Git knowledge repositories,
whether maintained by people or written by coding agents. General-purpose Git
clients are organised around accounts, issues and pull requests; PullRead
focuses on reading repository content well on a phone or tablet.

- **Offline and read-only**: clone or mirror a source once, then read without a
  network. Repository files are read-only; reading metadata stays in local
  `.meta/`.
- **One rendering stack**: the bundled offline WebView frontend is the only
  Markdown renderer. Notes, notebooks, code, documents and previews stay useful
  without CDNs or native Markdown fallbacks.
- **A real reading experience**: structure-aware navigation, search, tags,
  annotations, bookmarks, collections, reading queue, read-aloud, typography,
  export and backup.
- **First-class books**: docsify/mdBook/GitBook/MkDocs/Docusaurus/VuePress
  repositories work as bookshelf books with a Pages-mode reader.
- **Flexible sources**: Git repositories with HTTPS/SSH credentials, mirrored
  local folders, files opened from other apps, and optional conversion of a
  clone into a managed local folder.
- **Optional, private AI**: bring your own OpenAI-compatible provider. Explicit
  requests, local persistent Lumi conversations, opt-in permissions, no hosted
  account and no background indexing.

## Current baseline (v4.1.1)

- **Repositories and sync**: clone with optional branch, private HTTPS/SSH
  credentials in secure storage, background clone with progress/cancel, pull
  updates and scheduled sync, failure/diverged banners, update inbox with diff
  review, offline commit history and diffs, local `origin` editing, LFS and
  submodule guidance.
- **Reading**: WebView Markdown/GFM/raw HTML, KaTeX math, highlighted code,
  lazy Mermaid with size guards, Jupyter notebooks, PDF/Office/other artifact
  previews, standalone HTML/SVG source/preview, code viewer with outline/find/
  encoding controls, immersive chrome, TOC, chapter paging, typography and
  read-aloud.
- **Organisation**: bookshelf and detected book formats, pages mode, docsify
  routes, book editor/user books, EPUB/PDF export, in-repo/cross-repo search
  with query syntax and saved searches, tags with local overrides, annotations,
  bookmarks, collections, reading queue and broken-link checks.
- **Local content**: Android SAF local-folder mirroring with editable Markdown,
  pending write-back, loose-file intake into the persistent **Opened files**
  folder (automatically trimmed to the newest 50 files / 100 MB with a card
  cleanup action), and repository-to-local-folder conversion.
- **AI and Lumi**: opt-in provider settings with HTTPS enforcement, model
  discovery, connection test, Explain/Summarize, code explanation, Lumi ebook
  index tools, persistent Lumi conversations, offline app guide and permissioned
  local tools (`metaWrite`, `localWrite`, `diagnosticsRead`; all off by default),
  with stable streaming Markdown sizing and scroll following.
- **Platform and data**: Android widget and launcher shortcuts, tablet/wide
  layouts with navigation rail and split views, home card action sheets with
  shared repository management actions, Settings always last across navigation
  layouts, metadata backup/restore with weekly local auto-backup, image cache,
  diagnostics export, package-aware in-app updates with mirror fallback and
  SHA-256 verification, English/Simplified Chinese UI.

## Open backlog

### Verification

- [ ] Android physical-device smoke for the home-screen widget and launcher
      shortcuts: warm/cold routing, empty and progress states, dark theme and
      both languages.
- [ ] Android/iOS device smoke for local-folder mirroring and pending
      write-back, source rename rollback, PDF/EPUB export, read-aloud background
      playback and Android notification controls.
- [ ] Manual real-provider smoke test for AI/Lumi: Explain/Summarize, code
      explanation, Lumi ebook index tools, persistent conversations, diagnostics-based
      bug-report drafting and each permission-gated tool, using temporary test
      credentials that are never committed.
- [ ] Physical iOS/iPadOS pass on the unsigned macOS CI build (no local iOS
      device is available in the development environment).
- [ ] Re-run the manual device performance baseline in
      [`docs/perf.md`](docs/perf.md) after significant reader changes.

### Maintenance and quality

- [ ] Keep the Dart file-size ratchet shrinking; split tracked files when
      touching them instead of adding lines.
- [ ] Audit accessibility (semantics labels, touch targets, dynamic type) and
      tablet/wide-screen layouts after UI changes.
- [ ] Keep `README.md`, `README.zh-CN.md`, `docs/`, the bundled Lumi app guide
      (`lib/src/ai/ai_guide.dart`) and `website/` in sync with shipped behavior.
- [ ] Update dependency notices and licenses whenever `pubspec.lock` or
      bundled web assets change.
- [ ] Review large-note scrolling and cold-start performance against the
      recorded baseline; keep frontend safeguards covered by tests.

### Candidate work (not committed)

- Lumi permission/configuration UX and richer guided troubleshooting or issue
  drafting, without adding a hosted account or background indexing.
- Reading, search and export polish driven by real usage feedback.
- Continued local-folder, document-viewer and Android system-integration
  reliability work.

## Non-goals

- No cloud account, hosted AI service, forced AI usage, background repository
  upload, embeddings or semantic index.
- No issue/PR management, MFA/account workflows, Git writes, builds or IDE
  features.
- No regression to offline reading, repository read-only guarantees, or existing
  `.meta`/backup compatibility.
- No prerelease tags or direct pushes to `main`.

## File-size ratchet (must not grow)

These ceilings are enforced by `tool/check_file_sizes.dart` and must stay in
sync with `kRatchetCeilings` there. Growing a listed file fails CI, and shrinking
one requires lowering its ceiling and this table in the same change. Files above
the hard 1500-line limit are not allowed at all.

| File | Current ceiling (lines) | Notes |
| --- | ---: | --- |
| `lib/src/ui/reader/web_reader_page.dart` | 567 | Boot/actions split into parts; keep under limit |
| `lib/src/ui/reader/local_reader_server.dart` | 484 | Thin `webview_content_kit` adapter; sources/data/media split |
| `lib/src/ui/markdown_editor.dart` | 458 | Controller, find bar and find/replace logic split |
| `lib/src/local/local_folder_service.dart` | 431 | Thin package adapter; models, adapters and note ops split |
| `lib/src/ui/repo_page.dart` | 214 | App bar, lists, actions and controls split into parts |
| `lib/src/ui/home_feed.dart` | 99 | Entries, cards and controls split into parts |

## Documentation map

| Document | Purpose |
| --- | --- |
| [`README.md`](README.md) / [`README.zh-CN.md`](README.zh-CN.md) | Project overview and quick start (kept in sync) |
| [`docs/features.md`](docs/features.md) | User-facing feature reference |
| [`docs/architecture.md`](docs/architecture.md) | Components, rendering, storage and native integration |
| [`docs/backup.md`](docs/backup.md) | Cross-device backup and restore workflow |
| [`docs/perf.md`](docs/perf.md) | Manual reading performance baseline |
| [`AGENTS.md`](AGENTS.md) | Engineering contract and conventions |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Setup, checks, PRs and release procedure |
| [`SECURITY.md`](SECURITY.md) | Vulnerability reporting and security model |
| [`website/`](website/) | Public landing page deployed to GitHub Pages |
