# PullRead Architecture

PullRead is a Flutter application with an offline WebView reading frontend. This
document describes the main components, source layout and storage model. The
engineering rules for changing the code live in
[`AGENTS.md`](../AGENTS.md) and [`PLAN.md`](../PLAN.md).

## Stack

- **Framework**: Flutter / Dart 3 (Flutter 3.47+). Android and iOS/iPadOS share
  the same UI and business code.
- **Git layer**: libgit2 FFI (`git2dart`) uses only read-only capabilities such
  as clone, fetch, pull and checkout. HTTPS token/password auth and SSH key auth
  (libssh2 bundled by `git2dart_binaries`) both run inside the isolate; SSH
  server host keys are pinned on first use and mismatches are rejected. The
  app can also generate ed25519 key pairs in OpenSSH format locally with the
  pure-Dart `cryptography` package. Git operations run in a background isolate,
  and native errors are converted to ordinary exceptions before crossing the
  isolate boundary. Offline commit history (bounded pages, commit details and
  per-file unified diffs) also runs read-only through `git2dart` in a background
  isolate; editing the local `origin` URL updates only Git config and PullRead
  metadata without fetching or modifying repository content.
- **Body rendering**: the offline WebView frontend in `assets/reader/` renders
  Markdown, GFM, raw HTML, notebooks, math, code and Mermaid diagrams. Notes and
  repository images are served by a loopback HTTP server with a random token;
  embedded notebook images are exposed through a tokenised in-memory side-store
  route with validated content-hash keys; standalone HTML/SVG preview uses a
  matching tokenised route with a whitelisted static-asset set, permission-aware
  CSP and strict navigation policy; and repository content is sanitised with
  DOMPurify first. The WebView pipeline is the only Markdown renderer.
- **Local capabilities**: `local_folder_mirror` for incremental local-folder
  mirroring, atomic state, pending write-back and conflict handling (through a
  thin adapter preserving legacy records, layout and iOS bookmarks), `saf`
  (Android SAF), `path_provider`, `shared_preferences`,
  `flutter_secure_storage` (Keychain / Keystore for
  private repository tokens, SSH private keys/passphrases and pinned host keys),
  `gal` / `share_plus` (image saving and sharing original repository files by
  path and filename) and `webview_flutter`. On Android/iOS, PDF, DOCX,
  XLSX/XLS/ODS and PPTX (text preview) open in a bundled offline WebView viewer
  served by a tokenised, single-file `/doc/` mount with a strict CSP; other
  artifacts use a small native `pullread/artifact` channel: Android copies the
  file into `cache/artifact_preview` and launches `ACTION_VIEW` through a
  read-only FileProvider; iOS copies it into caches and presents
  `QLPreviewController`. The embedded viewer keeps an **Open with system app**
  action and legacy `.doc`/`.ppt`/other binaries fall back to the platform
  viewer or hex preview.
  Loose single-file intake uses `pullread/loose_file` from Android
  `ACTION_VIEW`/`ACTION_SEND` intents and iOS `UIScene` file URLs; native code
  copies the incoming file (20 MB cap) to a cache path, Dart validates and
  stores it in `<docs>/local/opened` (the **Opened files** folder), and opens it
  through the normal reader pages. The folder keeps the same `.meta` progress,
  bookmarks and annotations as local mirrors and is listed on the home Local
  folders tab. Each incoming file prunes the oldest saved copies beyond 50
  files or 100 MB, and the card menu can clear all saved copies. Fixed-layout
  PDF export uses a `pullread/pdf`
  channel (with `cancel` and native-to-Dart progress) plus a
  `pullread/pdf_task` notification channel: Android prints the loopback print
  page with a passive hidden WebView and `PrintDocumentAdapter` while a
  foreground service keeps progress/cancel notifications; iOS paginates an
  offscreen `WKWebView` print formatter with `UIPrintPageRenderer`. System
  integration uses a `pullread/native` channel: Dart pushes localized launcher
  shortcuts and the continue-reading widget payload, and native returns
  shortcut/widget actions through `onAction` or a consumed pending action on
  cold start. Android stores shortcuts with `ShortcutManager` and renders the
  widget through `PullReadWidgetProvider` RemoteViews; iOS publishes dynamic
  `UIApplicationShortcutItem` quick actions. Read-aloud uses a `pullread/tts`
  channel: the WebView extracts readable paragraph chunks, Android speaks them
  through `TextToSpeech` in a foreground `mediaPlayback` service with a wake
  lock and notification controls, and iOS uses `AVSpeechSynthesizer` with a
  playback audio session and the `audio` background mode. Repository files stay
  read-only, and `HexView` provides a paginated fallback. Update checks and APK
  downloads live in `lib/src/update/`; `pullread/updater` opens the unknown-apps
  permission screen and hands the cached APK to the system package installer
  through the app's FileProvider. The `app_icon` channel reports version and
  package info and switches launcher-icon aliases, `app_feedback` plays tap
  sound/vibration, `app_clone` mirrors clone progress into Android foreground
  notifications with cancel actions, and iOS local-folder grants use the
  `pullread/folder` security-scoped bookmark channel.
- **Localization**: all user-facing strings go through the in-app `AppStrings`
  layer in `lib/src/i18n/` (English and Simplified Chinese, following the system
  language by default). New UI must not hardcode display text.

## Rendering pipeline

1. A repository (or mirrored local folder) is stored in app-private storage with
   its original directory tree.
2. When a file is opened, PullRead starts or reuses the tokenised loopback HTTP
   server (a thin adapter over `webview_content_kit`'s `OfflineContentServer`:
   mounts/policies for reader assets, repo media, notebook images and previews,
   config script for UI labels, JSON routes for note/book data and a raw remote
   image proxy route) and loads the bundled WebView frontend with the requested
   file. Page-to-host events travel through the package's versioned JSON bridge
   runtime and `BridgeEndpoint`; host-to-page commands call `window.reader`.
3. The frontend fetches content and assets from the loopback server. Markdown is
   rendered through the vendored `markdown-reader-kit` browser runtime (synced
   from the published npm package by `tool/sync_reader_vendor.dart`, with a CI
   drift check), which handles parsing, DOMPurify sanitization, GFM alerts,
   syntax highlighting, KaTeX math, lazy Mermaid, code copy, offline image
   placeholders and in-document find without CDN requests. `reader.js` and
   `print.js` remain thin PullRead host layers for the bridge protocol,
   annotations, read-aloud, book pages and print layout.
4. Reader settings and translations are served to the page as same-origin
   configuration, and `webview_flutter` channels connect page actions back to
   the Flutter host (selection, annotations, clipboard, navigation, content
   taps and scroll direction). Android's `MainActivity` injects the reader's
   Highlight and Note actions into the system text-selection ActionMode through
   the `pullread/selection` channel; other platforms dock the WebView selection
   bar to the edge opposite the selection. The shared reading-chrome controller
   hides and restores app chrome around the WebView and code view without a
   floating exit control; the reader keeps the WebView platform view at a
   constant size and applies header/footer clearance through CSS insets plus
   scroll compensation (`reader.setChromeInsets`) instead of resizing the
   WebView during scrolling.
5. `.ipynb` notebooks convert to Markdown in Dart and render through the same
   WebView pipeline; embedded images use the tokenised side-store route. The
   Markdown editor preview starts a temporary in-memory `LocalReaderServer`
   with the unsaved editor text and renders it with the same WebView frontend
   (copy bridge and error retry included), closing it when returning to edit.
   PDF export loads the same server's `reader/print.html` page in a hidden,
   touch-passive native WebView, renders the note or all book chapters
   sequentially with progress hooks, waits for math/Mermaid/images/fonts, then
   paginates to A4 without a fixed timeout. Book and note exports start with a
   cover/title page generated from the API's `generatedCover` palette (shared
   with the Flutter `BookCover` widget) or the real cover image, and end the
   cover page with a localized PullRead footer. `PdfExportTaskController` drives an
   app-wide progress banner and Android foreground-service notification with
   cancel, and `LocalReaderServer.retain` leases keep the print server alive if
   the reader page closes mid-export. Single notes, book chapters, notebooks,
   editor preview and raw views all route through the WebView stack or the
   shared code viewer; no native Flutter Markdown renderer remains.
6. Embedded document preview starts a lightweight `LocalReaderServer` session
   with a tokenised single-file `/doc/` mount and no `/repo/` directory mount.
   The bundled page under `assets/reader/viewer/` loads pdf.js (with CMaps and
   standard fonts), JSZip + docx-preview or SheetJS offline to render the file;
   its CSP allows only same-origin assets, workers and local data URLs, with
   frames, objects and external connections blocked.

## Data storage

- User preferences use `shared_preferences`.
- Reading progress, favourites, recent reading, update markers, the latest
  pull review snapshot (line summaries, size-limited diff text and reviewed
  state), per-article chapter paging overrides, bookmarks, annotations,
  read-aloud positions and book metadata are stored as JSON in `.meta/` next to
  each repository. Pulls never overwrite this directory.
- Private repository credentials (HTTPS tokens, SSH private keys and
  passphrases), along with pinned SSH host keys, are stored through
  `flutter_secure_storage` in the platform Keychain / Keystore and are excluded
  from repository files, `.meta/` and backups.
- Optional AI assistant configuration (enabled flag, base URL, model, HTTP
  opt-in and the `.meta`/local-folder/diagnostics permission switches) uses
  dedicated `pullread.ai.*` `shared_preferences` keys that are not in the
  backup allowlist. The AI API key is stored separately through
  `flutter_secure_storage` under `pullread.ai.apiKey.v1`; AI configuration and
  keys are excluded from `.meta/`, backups, exports, logs and diagnostics. The
  `lib/src/ai/` module owns the OpenAI-compatible streaming client, prompt
  boundary builder, redaction, localized error mapping, the offline app guide,
  Lumi's tool loop, which includes bounded read-only repository listing/reading
  tools and a validated docsify-style ebook index save tool. Lumi
  conversations are stored in app-private support
  storage (`ai/assistant/conversations.json`) with atomic writes and bounded
  message count/size, outside `.meta` and excluded from backups, exports and
  diagnostics. Local tool calls are validated twice: unavailable tools are
  omitted from the system prompt, and the toolbox re-checks permissions before
  executing any read or write. Each request carries only the current
  conversation, prompt context and the tool results needed for that turn.
- The in-app diagnostics log is stored in app-private support storage under
  `logs/`, bounded by entry count and excluded from `.meta`, backups and
  repository files; credentials and secrets are redacted before logging.
- The remote image cache lives in app-private storage with a 200 MB
  least-recently-used limit; metadata backups are `.zip` archives validated on
  import.

## Source layout

```text
lib/
├── main.dart               # entry point (libgit2 / CA init order: see AGENTS.md)
└── src/
    ├── annotations/        # annotation storage, search and export
    ├── ai/                 # opt-in OpenAI-compatible client, prompts, Lumi and secret storage
    ├── backup/             # metadata backup and restore
    ├── books/              # book outline parsing, EPUB export and user book lists
    ├── diagnostics/        # bounded in-app diagnostics log
    ├── export/             # PDF export orchestration and print bridge
    ├── git/                # clone / pull / branch switching, repository metadata (.meta/)
    ├── i18n/               # AppStrings, locale resolution and localization delegate
    ├── local/              # SAF / security-scoped bookmarks, incremental mirror, loose-file
    │                       # intake, repo-to-local conversion and write-back queue
    ├── notes/              # scanning and artifact classification, TOC, ipynb, tags, broken links
    ├── platforms/          # platform detection, repository source display and native integration
    ├── reader/             # chapter paging, typography and read-aloud controller
    ├── review/             # pull change review snapshots and unified diff parsing
    ├── search/             # in-repository and cross-repository body search
    ├── share/              # original-file share sheet integration
    ├── theme/              # theme and AppPrefs
    ├── ui/
    │   ├── reader/         # WebReaderPage (default + Pages mode), shared immersive chrome,
    │   │                   # BookReaderPage library, tabs, loopback server, wakelock, split view
    │   ├── books/          # ebook tab and book editor
    │   ├── settings/       # settings pages and search index
    │   ├── update/         # update check/download and update dialog
    │   └── …               # home, repository page, Lumi, editor, code viewer, annotations
    ├── update/             # GitHub Releases check, APK download and installer bridge
    └── utils/              # sorting, text encoding, directory size, …
assets/reader/              # offline web frontend (index.html / reader.js / print.* / vendor/ / viewer/)
```

## Third-party components

- **pub dependencies**: mostly BSD-3-Clause, MIT and Apache-2.0, including
  hosted `local_folder_mirror` and `webview_content_kit`; see
  [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md) for the full inventory.
- **Frontend runtime**: `markdown-reader-kit` 1.0.0 (MIT) and its bundled
  dependencies — markdown-it / markdown-it-footnote / KaTeX / highlight.js /
  Mermaid and transitive packages — plus DOMPurify (Apache-2.0 option) under
  `assets/reader/vendor/`; license texts live in `LICENSES/` and are registered
  in the app license registry.
- **Document viewer runtime**: pdf.js 3.11.174 (Apache-2.0, with BSD-3-Clause
  CMaps and Foxit BSD / Liberation OFL standard fonts), JSZip 3.10.2 (MIT),
  docx-preview 0.4.1 (Apache-2.0) and SheetJS xlsx 0.18.5 (Apache-2.0) under
  `assets/reader/viewer/vendor/`; license texts live in `LICENSES/` and are
  registered in the app license registry.
- **libgit2**: packaged through `git2dart_binaries`, GPL-2.0 with a linking
  exception; full text in
  [`LICENSES/libgit2-COPYING.txt`](../LICENSES/libgit2-COPYING.txt).
- **JetBrains Mono**: SIL OFL-1.1; full text in
  [`LICENSES/JetBrainsMono-OFL.txt`](../LICENSES/JetBrainsMono-OFL.txt).
