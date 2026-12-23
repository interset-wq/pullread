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

PullRead clones any Git knowledge repository onto your device so you can read
Markdown, Jupyter notebooks, documentation, diagrams and source code offline.
The repository stays the single source of truth: run `pull`, the content keeps
growing, and the reading experience stays the same.

It serves two reading habits with one pipeline: human-maintained note and
learning repositories that evolve over time, and repositories where a coding
agent commits code, documentation and experiments while you are away from your
desk. Pull the latest commits, see which files changed, read the code and
rendered docs offline on a phone or tablet, and highlight or annotate what
matters. PullRead is a reader first: repository content stays read-only, and
builds, Git writes, issue/PR management and account workflows are intentionally
out of scope.

General-purpose mobile clients such as GitHub Mobile are built primarily for
multi-factor authentication, issues and pull requests, so repository reading is
an incidental, network-bound feature with limited Markdown rendering. PullRead
focuses exclusively on reading repository content well: offline-first, with
browser-grade Markdown rendering and structure-aware navigation.

The body is rendered by default with the **offline WebView frontend bundled in
the app** (markdown-it + DOMPurify + KaTeX + highlight.js, no CDN), so arbitrary
HTML, complex tables, math and code look the way a browser renders them. Books
are read as Docsify-style multi-page sites lazily loaded in the same WebView,
while the Flutter library handles book selection, book roots and chapter lists.
A legacy native Flutter renderer is still available for split view and
`.ipynb` while those paths move to the WebView frontend; it is planned for
removal before 3.0 and receives no new features.

The interface follows the system language by default; English and Simplified
Chinese can be chosen in **Settings → Language**.

## 🔁 Core workflow

```text
clone ──▶ read ──▶ pull ──▶ read ──▶ pull ──▶ …
```

- **clone**: put a complete repository on the device, preserving its directory
  structure.
- **read**: read offline — rendering, search, bookmarks, progress and image
  export all happen locally.
- **pull**: fetch only incremental commits; new and updated files are marked in
  lists.
- **repeat**: the repository keeps evolving while progress and favourites stay
  valid.

This is what separates PullRead from "copy articles into a reader": you still
maintain a Git repository, and PullRead simply gives it a comfortable reading
surface.

| | Traditional online reading | PullRead |
| --- | --- | --- |
| Content organisation | Copy, export, re-layout | Original repository tree, never flattened |
| Updates | Manual copying | Incremental `pull`, changes are marked |
| Network | Online every time | Offline after cloning |
| Data ownership | Platform account | Repository and `.meta` stay on the device |
| Reading experience | Generic web layout | Browser-grade HTML + native structure navigation |

## ✨ Features

### 📄 Body rendering (dual engine)

- **Web rendering (default)**: the offline WebView frontend renders Markdown /
  GFM / raw HTML exactly like a browser; GFM alerts, task lists, footnotes,
  details blocks, nested tables, `<picture>`, `<video>` and inline SVG need no
  special-casing.
- **Ebook Pages mode**: the book root `README.md` (falling back to `readme.md` /
  `index.md`) becomes the `#/` home page; the whole book is lazily loaded chapter
  by chapter in the WebView, with a persistent book header (title, chapter
  position and overall progress), a sidebar table of contents that highlights and
  scrolls to the current chapter, book-wide search with jump-to-hit, previous/next
  chapter pager, book-scoped bookmarks/annotations, and shared reading appearance
  controls. Cross-chapter links and Android back stay inside the book, the next
  chapter is preloaded, and book covers/remote images can be cached for offline
  reading. Per-chapter scroll positions and the book-level "last read" progress
  are stored in `.meta` without losing place on pull updates or missing chapters.
- **Legacy native renderer (to be removed)**: an older Flutter-widget renderer
  remains selectable in Settings → Reading & Display → Body rendering → Native
  only while split view and `.ipynb` move to the WebView frontend; it is planned
  for removal before 3.0 and receives no new features.
- **Math**: KaTeX inline `$...$` and block `$$...$$`; `|` inside table cells does
  not split formulas, and money amounts (`$100`) are not misdetected.
- **Code highlighting**: highlight.js with 190+ languages (including Dart,
  Dockerfile, Nginx, PowerShell, Groovy, CMake, protobuf, Elixir, Scala, Haskell
  and Julia, which are missing from common CDN builds); the language is shown on
  the code block and source can be copied in one tap.
- **Mermaid**: `mermaid@10.9.8` is bundled; fenced diagrams are lazily loaded and
  rendered on demand (light/dark themes switch and redraw automatically). On load
  or syntax errors the source is preserved with a notice, with no CDN involved.
  Both code blocks and diagrams offer one-tap source copy (the Web engine uses
  the Flutter clipboard bridge).
- **Obsidian compatibility (optional)**: enable Settings → Reading & Display →
  Reading behaviour to render `[[note]]` / `[[note|alias]]` / `[[note#heading]]`
  links, `![[image]]` embeds and inline `#tags` in both engines and in Pages
  mode; inline tags are tappable and open the tag page. Code blocks and raw
  source stay untouched.
- **Jupyter notebooks**: `.ipynb` is converted to Markdown, ANSI escapes are
  stripped from stdout/stderr, unsupported rich outputs show placeholders, and
  images are kept in a local side store.

### 📡 Clone, branches and sync

- Only the full repository URL matters: GitHub / Gitee / GitCode / GitLab and
  self-hosted Gitea repositories all work. The platform enum is used only for
  source display and short-URL expansion; no platform REST API is called.
- **Private repositories**: enable **Private repository** in the Add repository
  dialog and enter a read-only personal access token (GitHub/GitLab use default
  usernames; self-hosted servers accept your username). Credentials live in
  system secure storage (Keychain / Keystore) and never appear in URLs,
  `.git/config`, `.meta` or backups; clone, branch listing, pull and update
  checks authenticate automatically. Saved credentials show only host and
  username in Settings → Repositories & Sync and can be deleted there.
- Full-repository clone; optional background auto-pull at startup (off by
  default). The repository page supports pull-to-refresh and button sync.
- **Choose a branch when cloning**: leave the branch empty to follow the remote
  default, or fetch the remote branch list and pick one. Cloning checks out the
  remote HEAD first and then switches to the selected branch; if the switch
  fails, the default branch is kept with a notice.
- **Repository capability notices**: the repository page flags uninitialised
  submodules (empty or missing `.gitmodules` paths) and Git LFS usage
  (`.gitattributes`). Opening an LFS pointer shows a notice instead of treating
  the pointer as content, and the code viewer shows a banner above the pointer
  text (submodules and LFS content are never fetched automatically while
  offline).
- **Background clone and system notifications**: cloning does not block the app;
  the dialog closes after confirmation and you can keep browsing or switch
  apps. On Android a foreground service keeps a progress notification with a
  cancel button and turns it into a tappable "back to app" notification when
  done. In-app banners on the home and repository pages show the same progress;
  platforms without notification channels (iOS) fall back to the in-app banner.
- Clone progress reports objects and size, and can be cancelled; cancelled or
  timed-out clones clean up partial directories.
- **Switch branches**: Repository page → More → Switch branch lists local
  `origin/*` refs and works offline. It is a read-only checkout (no commit/push),
  and progress and favourites are preserved by path.
- **Visible sync**: repository cards show the last sync time; files added or
  updated by a pull are badged; the "update inbox" collects unread updates on a
  single page.
- If the remote rewrote history and a fast-forward is impossible, PullRead asks
  you to re-clone instead of overwriting local progress and favourites.

### 🗂 Browsing and retrieval

- Browse the original directory structure (never flattened); sort files by name
  or modification time and see reading status at a glance.
- Non-Markdown files open read-only with syntax highlighting: synchronised line
  numbers, outline jumps, in-file search and word wrap.
- **In-repository search**: filename or body mode; body results are grouped by
  file with hit counts and highlighted snippets, and paginate with "load more"
  beyond 60 matching files.
- **Cross-repository search**: query every repository and local source at once,
  with search history, source multi-select, title-only mode and per-source
  pagination.
- **Tags**: aggregate front-matter `tags` (including YAML block lists) and,
  with Obsidian compatibility enabled, inline `#tags` in the body; filter across
  repositories with AND semantics and optionally treat directory names as
  implicit tags.
- **Front matter metadata**: show `cover`, `author` / `date`, `description` and
  tags above the body, consistently in both engines and in ebook Pages mode.
- **Broken-link check**: list dead relative links and images, including
  reference-style links and in-page anchor validation (heading slugs, duplicate
  headings, explicit HTML `id`/`name`), with a copyable report.

### 🧭 Reading experience

- Floating article table of contents (TOC) with keyword filtering and
  hierarchical numbering.
- Reading progress is saved per file and restored automatically; the Web
  renderer and legacy native renderer share the same progress.
- Previous/next file in the same directory, with identical ordering in both
  engines and a persistent pager at the bottom.
- In-file search with hit count and previous/next; opening a search result jumps
  to the first hit.
- Paragraph bookmarks added from the reader menu, reachable from the home page
  and the bookmarks page across repositories.
- Raw source view and copy full text (Markdown / plain text).
- Favourites / continue reading aggregated on the home page; recent reading is
  available in Settings.
- Image actions: long-press to save to the gallery, share or copy the address;
  remote images reuse the disk cache.
- Keep screen on: a setting that applies while reading and releases when you
  leave.

### 📁 Local folders

- Read without git: on Android, authorise any folder through SAF (one
  authorisation persists).
- After authorisation the folder is **incrementally mirrored** into app-private
  storage and reuses the same browsing, rendering, search, progress and export
  pipeline as repositories.
- Supports md / ipynb / code / images. `.txt` files are detected as UTF-8 (with
  BOM), UTF-16 LE/BE or GBK, and the original encoding is preserved when saving.
- Local Markdown is editable: source + preview toggle, manual save and an
  unsaved-changes warning on exit. Source editing supports Markdown syntax
  highlighting and find/replace (find, next, previous, case-sensitive, replace
  current/all); saving writes back to both the mirror and the original folder.
- Create notes inside the mirror (More → New note) and long-press to rename
  Markdown notes; mirror and original folder change together. Failed writes or
  renames in the source folder are rolled back or queued for write-back.
- Failed write-backs are queued and retried automatically on the next sync
  (Settings → Storage & Data → Pending write-backs).

### 💾 Data and storage

- Remote image disk cache: instant display on hit (works offline), capped at
  200 MB with least-recently-used eviction.
- Storage usage page: separate totals for repositories, local mirrors, image
  cache and metadata, with one-tap image cache cleanup.
- Reading progress, favourites, recent reading and update markers live in
  `.meta/` next to the repository; `pull` never touches them.

## 🚀 Run from source

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get

flutter run                  # with a device/emulator connected
flutter analyze --fatal-infos
flutter test

flutter build apk --split-per-abi --target-platform android-arm64
```

## 🧱 Architecture

- **Framework**: Flutter / Dart 3 (Flutter 3.47+); Android and iOS/iPadOS share
  the same UI and business code.
- **Git layer**: libgit2 FFI (`git2dart`) using only read-only capabilities such
  as clone / fetch / pull / checkout. Git operations run in a background
  isolate, and native errors are converted to ordinary exceptions before
  crossing the isolate boundary.
- **Body rendering**: offline WebView frontend with all assets bundled; notes and
  repository images are served by a loopback HTTP server with a random token,
  and repository content is sanitised with DOMPurify first. The legacy native
  renderer (`markdown_widget` + `flutter_math_fork` + `mermaid_flutter`) is
  planned for removal before 3.0.
- **Local capabilities**: `saf` (Android SAF), `path_provider`,
  `shared_preferences`, `flutter_secure_storage` (Keychain / Keystore for
  private repository tokens), `gal` / `share_plus` (image saving and sharing),
  `webview_flutter`.
- **Storage**: preferences use `shared_preferences`; reading progress,
  favourites, recent reading and update markers are stored as JSON in `.meta/`
  next to each repository.
- **Localization**: all user-facing strings go through the in-app
  `AppStrings` layer (English and Simplified Chinese, system language by
  default). New UI must not hardcode display text.

```text
lib/
├── main.dart               # entry point (libgit2 / CA init order: see AGENTS.md)
└── src/
    ├── git/                # clone / pull / branch switching, repository metadata (.meta/)
    ├── platforms/          # platform detection and repository source display
    ├── notes/              # scanning, TOC, GFM, ipynb, math, tags, broken links
    ├── local/              # SAF / security-scoped bookmarks, incremental mirror, write-back queue
    ├── search/             # in-repository and cross-repository body search
    ├── books/              # book outline parsing and user book lists
    ├── i18n/               # AppStrings, locale resolution and localization delegate
    ├── ui/
    │   ├── reader/         # WebReaderPage (default + Pages mode), ReaderPane (legacy, to be removed),
    │   │                   # BookReaderPage library, loopback server, wakelock, split view
    │   ├── books/          # ebook tab and book editor
    │   └── …               # home, repository page, editor, code viewer, settings
    ├── theme/              # theme and AppPrefs
    └── utils/              # sorting, text encoding, directory size, …
assets/reader/              # offline web frontend (index.html / reader.js / vendor/)
```

## 🤝 Contributing

Contributions, bug reports and feature ideas are welcome. Please read
[`CONTRIBUTING.md`](CONTRIBUTING.md) before opening an issue or pull request,
follow the [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md), and report security
issues privately as described in [`SECURITY.md`](SECURITY.md).

## 📄 License

[MIT](LICENSE)

- **pub dependencies**: mostly BSD-3-Clause, MIT and Apache-2.0; see
  [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for the full inventory.
- **Frontend libraries**: markdown-it (MIT), DOMPurify (Apache-2.0),
  highlight.js (BSD-3-Clause) and KaTeX (MIT), bundled under
  `assets/reader/vendor/`.
- **libgit2**: packaged through `git2dart_binaries`, GPL-2.0 + linking
  exception; full text in [`LICENSES/libgit2-COPYING.txt`](LICENSES/libgit2-COPYING.txt).
- **JetBrains Mono**: SIL OFL-1.1; full text in
  [`LICENSES/JetBrainsMono-OFL.txt`](LICENSES/JetBrainsMono-OFL.txt).
