<div align="center">

<img src="design/icons/splash_animated.svg" width="128" alt="PullRead logo"/>

# PullRead

**Clone once. Read, pull, repeat.**

Mobile offline reader for Git knowledge repositories · Android / iPadOS

![Platform](https://img.shields.io/badge/platform-Android%20%7C%20iPadOS-4c8f56)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Release](https://img.shields.io/github/v/release/interset-wq/pullread?sort=semver&label=release&color=f5b301)](https://github.com/interset-wq/pullread/releases)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

English · [简体中文](README.zh-CN.md)

</div>

---

PullRead is a mobile-first, offline reader for Git knowledge repositories.
Clone a repository onto your device, then read its Markdown, notebooks,
documentation, diagrams and source code without a network connection. The
repository stays the single source of truth: run `pull`, and the content keeps
growing while reading progress, bookmarks and annotations remain intact.

It serves two complementary workflows: human-maintained note and learning
repositories, and repositories where coding agents commit code, documentation
and experiments between visits. PullRead is a reader, not a Git client or IDE:
repository content stays read-only, and builds, Git writes, issue/PR management
and account workflows are intentionally out of scope.

Rendering uses the **WebView frontend bundled in the app** (the published
`markdown-reader-kit` runtime with markdown-it, DOMPurify, KaTeX, highlight.js
and Mermaid; no CDN), so arbitrary HTML, complex tables, math, diagrams and
code look the way a browser renders them. Jupyter
notebooks convert to Markdown and render in the same WebView with embedded
images served from a tokenised side store; safe rich HTML outputs are sanitized
into Markdown tables, text and formatting while scripts and interactive widgets
are discarded. This WebView pipeline is the only
Markdown renderer; there is no native Flutter rendering fallback.

The interface follows the system language by default; English and Simplified
Chinese can be selected in **Settings → Language**.

## ✨ Highlights

- **Offline library**: clone complete repositories with their original
  directory structure; pull incremental updates with change markers and an
  update inbox with search, change-type filters, per-item read actions and
  review progress. The Bookshelf tab can be hidden from the appearance settings
  when you only read repositories.
- **Browser-grade rendering**: Markdown, GFM, raw HTML, Jupyter notebooks,
  KaTeX math, syntax-highlighted code and Mermaid diagrams, plus Docsify-style
  ebook Pages mode. Standalone `.html`/`.svg` files get a safe source/preview
  toggle with JavaScript off by default and explicit per-file permission.
- **Repository-aware navigation**: original file tree, article TOC, tag
  management (rename/merge/delete with local overrides), front matter,
  in-repository and cross-repository search with phrase/AND/OR, field filters,
  regex syntax and saved searches, a read-only code viewer with outlines,
  find/go-to-line, encoding and line-ending status, offline commit history
  with per-file unified diffs, and local `origin` remote URL viewing/editing.
- **Documents and media**: PDF, DOCX, XLSX/XLS/ODS and PPTX (text preview) open
  in a bundled offline viewer (rendered locally with pdf.js, docx-preview,
  SheetJS and JSZip) with an external-app action; audio/video, archives and
  other binaries stay visible in the tree, open in the platform viewer when
  available, and fall back to a paged hex view without modifying the repository.
- **Reading tools**: auto-hiding reader chrome (scroll to hide bars, scroll
  up/tap/system back to restore; can be disabled to keep the header always
  visible), bookmarks,
  named collections, searchable highlights and annotations, reading queue,
  progress (with optional per-article `##` chapter paging in the footer),
  favourites, typography controls, read-aloud with background
  playback and saved position, raw source view, copy/export actions, sharing
  original note/code files through the system share sheet, and EPUB/PDF export
  for books and notes.
- **Optional AI reading assistant (Lumi)**: disabled by default and
  bring-your-own-key with any OpenAI-compatible endpoint. Enabling AI adds a
  **Lumi** tab with persistent on-device conversations for app/settings help,
  bug diagnosis and drafting GitHub issues, and permitted local actions
  (`.meta` annotations/bookmarks, Markdown notes in authorized local folders,
  redacted diagnostics) with every permission switch off by default. From the
  reader, explain a selection or summarize a note/chapter, follow up in an
  in-memory sheet, explain a code file or selected lines, and draft complete
  ebooks from a topic plus explicitly selected source notes (saved as virtual
  chapters under `.meta`, leaving repository files untouched). Responses stream
  with Stop/Retry/Copy and Save as annotation; only the context required for
  that turn is sent, with HTTPS required unless you explicitly opt in to a
  plain-HTTP localhost/LAN provider.
- **System integration**: an Android home screen widget resumes the latest
  note or ebook with progress, and Android/iOS app-icon long-press shortcuts
  open Continue reading, Bookshelf (when the tab is shown), Search and the
  Update inbox.
- **Loose single-file reading**: share or open one Markdown, plain text,
  Jupyter notebook or standalone HTML file from the system share sheet or Files
  app without cloning a repository; PullRead keeps the copy in a dedicated
  **Opened files** local folder so it can be read again later with progress and
  bookmarks preserved.
- **Flexible sources**: public repositories, HTTPS-token private repositories
  and SSH-key private repositories (save an OpenSSH key once in Settings—paste,
  import or generate an ed25519 key—with built-in addresses for mainstream Git
  hosts, copy its public key now or later, and host key pinning), branch
  selection and offline switching, and Android local folders through SAF.
- **Offline data safety**: remote image cache, `.meta/` backup and restore, and
  all reader assets bundled in the app.

## 🚀 Get started

Download a build from [GitHub Releases](https://github.com/interset-wq/pullread/releases)
or run from source:

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get
flutter run
```

Local checks and platform build rules are in
[`CONTRIBUTING.md`](CONTRIBUTING.md). In short:

```bash
flutter analyze --fatal-infos
flutter test
flutter build apk --release --target-platform android-arm64
```

## 📚 Documentation

| Document | Contents |
| --- | --- |
| [Features](docs/features.md) | Detailed feature reference and reading workflows |
| [Architecture](docs/architecture.md) | Rendering pipeline, source layout, storage and third-party components |
| [Backup workflow](docs/backup.md) | Moving reading metadata and settings to another device |
| [Development plan](PLAN.md) | Roadmap, phases and release targets |
| [Engineering contract](AGENTS.md) | Conventions for contributors and coding agents |
| [Changelog](CHANGELOG.md) | User-facing release notes |
| [Contributing](CONTRIBUTING.md) | Setup, local checks, coding guidelines and PR process |
| [Security policy](SECURITY.md) | Private vulnerability reporting |
| [Third-party notices](THIRD_PARTY_NOTICES.md) | Dependency, font and bundled asset licenses |

## 🤝 Contributing

Contributions, bug reports and feature ideas are welcome. Read
[`CONTRIBUTING.md`](CONTRIBUTING.md) first, follow the
[`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md), and report security issues privately
as described in [`SECURITY.md`](SECURITY.md).

## 📄 License

PullRead is released under the [MIT License](LICENSE). Third-party components,
bundled frontend libraries, libgit2 (GPL-2.0 with linking exception) and the
bundled JetBrains Mono font (SIL OFL-1.1) are documented in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
