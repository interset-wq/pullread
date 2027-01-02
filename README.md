<div align="center">

<img src="design/icons/splash_animated.svg" width="112" alt="PullRead logo"/>

# PullRead

**Clone once. Read, pull, repeat.**

Offline reader for Git knowledge repositories — Android & iPadOS

![Platform](https://img.shields.io/badge/platform-Android%20%7C%20iPadOS-4c8f56)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Release](https://img.shields.io/github/v/release/interset-wq/pullread?sort=semver&label=release&color=f5b301)](https://github.com/interset-wq/pullread/releases)
[![Website](https://img.shields.io/badge/website-pullread-1F6F54)](https://interset-wq.github.io/pullread/)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

English · [简体中文](README.zh-CN.md) · [Website](https://interset-wq.github.io/pullread/)

</div>

---

PullRead turns a Git repository into a calm, offline library on your phone or
tablet. Clone a docs or notes repository once, read Markdown, notebooks and
attachments without a network connection, then `pull` new commits when you want
them. Repository files stay read-only; your reading progress, bookmarks and
annotations live in local `.meta/`.

<p align="center">
  <img src="website/screenshots/home.png" width="31%" alt="PullRead home screen with cloned repositories"/>
  <img src="website/screenshots/reader.png" width="31%" alt="PullRead reading a Markdown book offline"/>
  <img src="website/screenshots/bookshelf.png" width="31%" alt="PullRead bookshelf with detected books"/>
</p>

Works with real repositories like `sindresorhus/awesome`, `rust-lang/book`,
`docsifyjs/docsify` and `jwasham/coding-interview-university` — and with your
own public or private repositories.

## Why PullRead

GitHub is great for issues, pull requests and code review — not for reading a
long repository on a phone. PullRead focuses on the reading part:

- **Your structure, preserved** — browse the original directory tree, files
  and books; nothing is flattened or re-hosted.
- **Offline by design** — clone once, then read on a plane, train or slow
  connection. The bundled WebView renders content without CDNs.
- **Updates without losing your place** — `pull` fetches incremental commits;
  progress, bookmarks and notes stay keyed to file paths.
- **Read-only repositories** — PullRead never edits or pushes repository files.
  Personal data sits in `.meta/` beside each source.
- **No account, no cloud lock-in** — use any Git host directly; export a backup
  and move to a new device whenever you want.

## Features

### Read

- **Browser-grade offline renderer**: Markdown/GFM, raw HTML, Jupyter
  notebooks, KaTeX math, syntax highlighting and Mermaid diagrams — all bundled
  offline, with no CDN and no native Markdown fallback.
- **Real reading tools**: table of contents, chapter paging, bookmarks,
  annotations, tags, collections, reading queue, read-aloud with Android
  background playback, typography controls and light/dark/sepia paper.
- **More than Markdown**: PDF and Office previews in a bundled offline viewer,
  safe code/text views, and standalone HTML/SVG with a source/preview switch.
- **Bookshelf & Pages mode**: docsify, mdBook, GitBook, MkDocs, Docusaurus and
  VuePress repositories become shelf books with covers, chapter progress, book
  search and PDF/EPUB export.

### Organize and sync

- **Git-first library**: clone public or private repositories with HTTPS tokens
  or SSH keys; choose branches; pull updates; review commit history and diffs
  offline; edit the local remote URL; convert a clone into a managed local
  folder.
- **Search everything**: in-repository and cross-repository full-text search,
  saved searches, tags with local overrides, recent reading and an update inbox
  with changed-file diffs.
- **Local and shared files**: Android SAF local-folder mirrors, plus a
  persistent **Opened files** folder for Markdown, text, notebooks and HTML
  shared from other apps.
- **Phone, tablet and system integration**: navigation rail and split panes on
  wide screens; Android home-screen widget and Android/iOS app shortcuts.

### Optional AI, on your terms

- **Lumi assistant** (adds the Lumi tab when AI is enabled): persistent
  on-device conversations, offline app/settings help, diagnostics-based
  troubleshooting and issue drafting.
- **Build ebook indexes from your docs**: ask Lumi to read repository or
  local-folder documents and save a validated docsify-style `_sidebar.md` index
  as a user book, without touching repository files.
- **Bring your own key**: OpenAI-compatible endpoint with HTTPS enforcement or
  explicit localhost/HTTP opt-in; keys stay in platform secure storage. AI is
  off by default, requests are explicit, and permissions for `.meta` writes,
  local-folder notes and redacted diagnostics start off.

## Get started

Download the latest release from
[GitHub Releases](https://github.com/interset-wq/pullread/releases):

- **Android**: `app-arm64-v8a-release.apk` (main package
  `com.intersetwq.pullread`) or `app-universal-release.apk` (separate package
  `com.intersetwq.pullread.universal` for non-arm64 devices).
- **iPadOS / iOS**: unsigned IPA attached when the optional macOS CI job
  succeeds.

Or run from source:

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get
flutter run
```

Useful checks:

```bash
flutter analyze --fatal-infos
flutter test
flutter build apk --release --target-platform android-arm64
```

## Docs

| Document | Contents |
| --- | --- |
| [Website](https://interset-wq.github.io/pullread/) | Screenshots, downloads and feature tour |
| [Features](docs/features.md) | Full feature reference |
| [Architecture](docs/architecture.md) | Rendering, storage, source layout |
| [Backup](docs/backup.md) | Move metadata/settings to another device |
| [Plan](PLAN.md) | Current baseline, roadmap and non-goals |
| [Security](SECURITY.md) | Vulnerability reporting and security model |
| [Contributing](CONTRIBUTING.md) | Setup and contribution workflow |
| [Changelog](CHANGELOG.md) | Release notes |
| [Third-party notices](THIRD_PARTY_NOTICES.md) | Licenses for dependencies/assets |

## License

[MIT](LICENSE). Third-party notices: [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
