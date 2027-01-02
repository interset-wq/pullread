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

PullRead clones a Git knowledge repository to your device and turns it into an
offline reading library. It keeps repository content read-only; `pull` brings
new commits while reading progress, bookmarks and annotations stay in local
`.meta/`.

## Features

- **Git-first library**: Clone public/private repos (HTTPS token or SSH key),
  pick/switch branches, pull updates, review commit history and diffs, edit the
  `origin` remote URL locally, and convert a clone into a managed local folder.
- **Browser-grade reader**: Bundled offline WebView renders Markdown/GFM, raw
  HTML, Jupyter notebooks, KaTeX, highlighted code and Mermaid. No CDN, no
  native Markdown fallback.
- **Built for reading**: File tree, multi-tab repository sessions, article
  TOC, search (repo/cross-repo, saved searches), tags, bookmarks, annotations,
  collections, queue, progress, read-aloud, typography controls, and
  EPUB/PDF/share export.
- **Phone and tablet**: Bottom navigation becomes a navigation rail on tablets,
  with wide-screen split repository previews, a side TOC panel and constrained
  reader sheets.
- **More than Markdown**: Open PDF/Office files in the bundled offline viewer,
  preview code/text safely, and handle standalone HTML/SVG with a
  source/preview switch.
- **Local & loose files**: Read Android SAF folders and keep files opened from
  other apps in a persistent “Opened files” folder with automatic retention
  limits and one-tap cleanup.
- **Optional AI, BYOK**: Explain/summarize or ask Lumi to build a docsify-style
  ebook index from existing repository notes with your own OpenAI-compatible
  endpoint. Enabling AI adds a **Lumi** tab with
  persistent on-device conversations, app/settings help, diagnostics-based bug
  reports and explicit permission switches (all off by default) for `.meta`
  writes, authorized local-folder notes and redacted diagnostics. Requests are
  explicit; keys stay in secure storage.
- **System integration**: Android widget and Android/iOS app shortcuts for
  continue reading, bookshelf, search and update inbox.

## Get started

Download from [GitHub Releases](https://github.com/interset-wq/pullread/releases),
or run from source:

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
