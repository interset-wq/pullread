# Changelog

Official release notes for PullRead. Add entries under the matching version
heading before releasing; CI extracts the `vX.Y.Z` section as the GitHub Release
body.

## v4.2.0 (2027-01-02)

![PullRead v4.2.0](https://raw.githubusercontent.com/interset-wq/pullread/v4.2.0/docs/releases/v4.2.0-hero.png)

### Changed

- Repository and title-only search now reuse cached file metadata and
  front-matter tags, removing repeated disk reads when filtering and sorting
  large libraries.
- AI ebook generation is now part of Lumi and builds a docsify-style
  `_sidebar.md` index for existing repository documents instead of drafting
  new chapters. Lumi explores repositories/local folders through bounded
  read-only directory listing and file-reading tools, saves validated indexes
  as user books in `.meta` while leaving repository files unchanged, and the
  Bookshelf AI action opens Lumi with a prepared prompt. Previously generated
  virtual chapters in `.meta` remain readable.

### Fixed

- AI replies in the Lumi conversation and the AI result sheet can now be
  dragged up and down freely; auto-follow pauses during user scrolling instead
  of snapping back to the bottom.
- The PullRead wordmark on the startup splash now keeps the same font when the
  animated splash hands over to the home page.
- Starting read-aloud on Android now enters the foreground service before
  initializing the system TTS engine and declares the TTS service query, so
  narration starts instead of failing or crashing on Android 11+ devices.
- AI settings text fields no longer rebuild during focus transitions, so the
  software keyboard can appear normally when entering provider settings. Base
  URL and API key fields now offer paste/clear actions and auto-fill from the
  clipboard when focused while empty.

## v4.1.1 (2027-01-02)

### Added

- Home repository cards now expose management actions from their More button or
  a long press: pin, create ebook, pre-cache network images, check broken links,
  switch branch, edit the remote address, open commit history, convert to a
  local folder and delete. Local-folder cards open refresh and remove from a
  long press as well.
- The Opened files folder now automatically prunes the oldest saved copies
  beyond 50 files or 100 MB, and its card offers **Clear opened files** to remove
  all saved copies without touching the original files.

### Fixed

- Android 4.0.0 → 4.1.0 in-app or manual updates no longer fail with `-25`
  ("cannot install a downgrade"). The arm64-v8a APK keeps the main package
  `com.intersetwq.pullread`, while the universal fallback APK
  (`app-universal-release.apk`) now uses the dedicated package
  `com.intersetwq.pullread.universal`; both share the same monotonic
  `versionCode` and in-app updates select the asset matching the installed
  package. Non-arm64 devices using the old universal package need to install
  the new universal package and restore a backup if they want to move data.
- AI streaming replies no longer flash or jump in height when a finished
  message switches to rendered Markdown. The WebView snippet measures its
  actual height, crossfades in only when ready, and follows the bottom of the
  conversation only when the user is already near it.

### Changed

- Settings is now always the last tab in the bottom navigation bar and
  navigation rail, including when the Bookshelf tab is hidden or the optional
  Lumi tab is enabled.
- Home repository, local-folder and opened-files cards no longer show a trailing
  chevron.

## v4.1.0 (2027-01-02)

### Added

- **Lumi**, the built-in AI assistant tab (shown automatically when AI is
  enabled): persistent on-device conversations with history, new chat, delete,
  streaming replies, stop/retry and tool activity chips. Lumi answers app and
  settings questions from an offline guide and has explicit per-tool
  permissions under **Settings → AI Assistant → Permissions** (all off by
  default): read redacted diagnostics to diagnose bugs and draft GitHub
  issues, write annotations and bookmarks to `.meta`, and read/create/update
  Markdown notes in authorized local folders. Every write is checked again at
  execution time; repository files, `.git` and hidden paths are never modified.
  Conversations are stored in app-private storage and stay excluded from
  `.meta`, backups, exports and diagnostics.

### Fixed

- Reloading a web reader page now performs a full bootstrap so the page no
  longer hangs on the loading spinner.
- AI result messages render Markdown on supported platforms instead of showing
  raw Markdown text after completion, and size their block height adaptively
  so short and medium replies are neither cramped nor oversized.
- Unified diff line numbers use compact GitHub-style gutters with a subtle
  separator before the change marker.
- Opening the annotations page no longer crashes when a repository or local
  folder has no annotation entries.
- The clear reading history action now lives on the Recent reading settings
  page instead of Data settings.
- The reader table of contents highlights the current heading, scrolls to it
  when opened, and allows temporarily toggling heading numbering.
- Task-list checkboxes now stay aligned and scale with the reading font size.

### Changed

- The startup splash now reveals the PullRead name below the animated logo
  after the entrance animation settles, and keeps the same static logo and
  name while the home page finishes loading.
- Credentials settings now show host, credential kind, username and which
  local repositories use each saved credential, making HTTPS tokens and SSH
  keys easier to distinguish. Repository sync now falls back to a
  URL-matched saved credential when a repository has no stored credential id.
- Repository page header now shows at most two actions, moving secondary
  actions into the More menu.
- Adding a local folder now uses the same bottom-right `+` floating action
  button as adding a repository.
- Repositories can be converted to local folders (irreversible): Git history
  and sync are removed and the files remain available as a managed local
  folder.
- Tablet and wide-screen layouts now use a navigation rail instead of the
  bottom navigation bar, keeping repository, bookshelf, tabs and settings
  reachable without a cramped bottom bar.
- The reader table of contents opens as a right-side panel on wide screens
  instead of a full-width bottom sheet.
- Reader bookmarks, appearance, typography, annotations and AI sheets use a
  centered constrained dialog on wide screens instead of edge-to-edge bottom
  sheets.
- Book detail opens as a centered dialog on wide screens, and the bookshelf
  grid expands to more columns on very wide layouts.
- On wide screens the repository page uses a split layout with the file list
  on the left and an inline file preview on the right.

## v4.0.0 (2027-01-01)

### Added

- Offline commit history on the repository page (**More → Commit history**):
  browse local commits with author, relative time and short SHA, load more
  pages, inspect commit metadata and merge parents, and open per-file unified
  diffs with binary/truncation notices. Everything stays on-device and
  read-only, and is hidden for local folder mirrors and opened files.
- View and change a repository's `origin` remote URL from **More → Remote
  address** (for example to switch GitHub to a mirror host). The dialog shows
  the current URL, validates and copies it, updates the local Git config and
  repository metadata without fetching, and keeps saved credentials bound to
  their original host.
- Optional Bookshelf tab switch (Settings → Appearance → Navigation): hide the
  Bookshelf tab, its bottom-bar slot and its launcher shortcut if you do not use
  bookshelves; existing books and reading progress are kept.
- Optional chapter paging for long articles (Settings → Reading, or the
  reader's top-right menu for a single article): the footer previous/next
  buttons can move between `##` sections inside the current article instead of
  switching files; articles with fewer than two `##` sections keep file-by-file
  paging.
- AI assistant expansion: the result sheet keeps an in-memory multi-turn
  follow-up conversation with Stop, Retry, Copy and Save preserved; the code
  viewer explains a whole file or selected line ranges with AI; and the
  bookshelf's **Create an ebook with AI** builder plans chapters and drafts
  Markdown into virtual `.meta` user-book content that flows through the
  reader, search, editor and EPUB/PDF export without modifying repositories.

### Changed

- PullRead now consumes stable hosted 1.0.0 releases of its own libraries:
  `local_folder_mirror: ^1.0.0` and `webview_content_kit: ^1.0.0`, exact
  vendored `markdown-reader-kit` 1.0.0 assets checked by CI, and `i18n_guard`
  1.0.0 in CI. Local-folder grants, mirror layouts, `.meta`, backups and
  repository data remain compatible.
- Internal cleanup split remaining large UI and service files into focused part
  files (including `local_folder_service.dart`, which shrank from 597 to 442
  lines), migrated imports to standalone `material_ui`/`cupertino_ui`, and
  tightened the file-size ratchet without changing public behavior.

### Fixed

- The animated splash icon now stops after its first play instead of
  continuing to animate in the background.

## v3.9.0 (2026-12-30)

### Added

- Built-in offline preview for common documents on Android/iOS: PDF (pdf.js),
  DOCX (docx-preview + JSZip), XLSX/XLS/ODS (SheetJS) and PPTX text preview
  (JSZip), with an **Open with system app** action still available. All viewer
  runtimes are vendored under `assets/reader/viewer/` with their licenses.
- Share original files to other apps (for example WeChat or email) through the
  system share sheet: Markdown/notebook chapters from the reader menu, code and
  text files from the code viewer, and any file from the repository page by
  long-pressing it. PullRead shares the real repository or local-mirror file by
  its original filename without modifying it.

### Changed

- Files opened from other apps are now kept in a dedicated **Opened files**
  folder on the home Local folders tab instead of being deleted when the reader
  closes. The folder uses the normal local-source reader pipeline, so files can
  be reopened later with reading progress, bookmarks and annotations preserved;
  opening another file with the same name keeps both copies.
- In-app update checks and APK downloads now probe GitHub and public mirror
  channels concurrently, use the fastest healthy channel with automatic fallback,
  and verify the release asset's SHA-256 digest before installing. This greatly
  improves update reliability on networks where GitHub is slow or intermittent.

### Fixed

- The **Wide tables scroll** reading setting now reaches the WebView reader.
  Turning it off constrains tables to the viewport width and wraps header and
  cell text instead of leaving every table horizontally scrollable.
- AI assistant providers that require the OpenCode Go session header now work
  for **Test connection**, streaming requests and retries; the sender includes
  a stable per-conversation `x-opencode-session` value and identifies itself
  with a `PullRead` User-Agent. Copied API keys have stray whitespace removed
  and pasted `NAME=value` or quoted values are rejected with a clear message.
  **Load models** now fetches available models from the provider's
  OpenAI-compatible `/models` endpoint with the configured API key so they can
  be selected in settings.
- Plain `.txt` files shared from chat/download apps or opened through another
  app now open in PullRead's read-only text/code viewer instead of failing as
  unsupported. Shared `text/plain` files without an extension are inferred as
  `.txt`.

## v3.8.0 (2026-12-29)

### Added

- Optional AI reading assistant (disabled by default): connect any
  OpenAI-compatible provider with a base URL, model and API key in **Settings →
  AI Assistant**, verify it with **Test connection**, and read a localized notice
  explaining that the text needed for each request is sent to that provider. The
  API key lives in platform secure storage; AI settings and keys stay out of
  `.meta/`, backups, exports, logs and diagnostics.
- Selection → **Explain** and reader menu → **Summarize** with a streaming result
  sheet that supports Stop, Retry, Copy and **Save as annotation** (stored only
  in `.meta/`, never modifying repository files). Prompts include explicit source
  boundaries and a character budget, and requests keep no cross-request history,
  indexing or background uploads.
- HTTPS is required by default; connecting to a plain-HTTP localhost/LAN provider
  requires an explicit warning and opt-in switch.

## v3.7.0 (2026-12-28)

### Added

- In-app update checks: PullRead checks GitHub Releases at launch and from
  About → Check for updates, compares versions, shows release notes and
  downloads the Android APK with progress, asking for the unknown-apps
  permission when needed before handing it to the system installer; iOS opens
  the release download page in the browser.
- SSH key public-key copy: pasting, importing or generating an OpenSSH private
  key in the Add repository or Add SSH key dialog now shows its derived public
  key with one-tap copy, and saved SSH keys in Settings offer a copy-public-key
  action without exposing the private key.
- System integrations: an Android home screen widget shows the current
  continue-reading note or ebook with progress and opens directly into it, and
  the app icon long-press menu on Android and iOS offers localized shortcuts
  for Continue reading, Bookshelf, Search and Updates. Continue reading appears
  only when something is in progress, and shortcut/widget actions route into
  the running app (including cold starts) instead of launching a duplicate
  task.
- PDF cover pages: every exported book and single-note PDF now opens with a
  cover/title page. It uses the repository's cover image when present, otherwise
  the same deterministic generated cover palette as the bookshelf, followed by
  the title, author/date, description and tags, and a localized PullRead footer
  with the app name, tagline, "Generated with PullRead" and the project URL.

### Changed

- The WebView reader loopback server and page bridge now run on the published
  `webview_content_kit` 0.4.1 package: token-guarded mounts and content
  policies serve reader assets, config scripts, repo media, notebook images and
  standalone previews with range/ETag/security handling, JSON routes provide
  note/book data, a raw route proxies remote images, and the versioned JSON
  bridge runtime carries page events for the reader page and editor preview.
  PullRead keeps only its domain handlers, bridge adapter and lifecycle leases.
- The WebView reader and PDF print pipeline now run on the published
  `markdown-reader-kit` 0.4.0 package: a deterministic script syncs the
  published browser bundle, CSS, KaTeX fonts, Mermaid runtime and license texts
  into `assets/reader/vendor/` with a CI drift check, and the duplicated
  vendored markdown-it/DOMPurify/highlight.js/KaTeX/Mermaid libraries are gone.
  Rendering, sanitization, GFM alerts, task lists, math, lazy Mermaid, code
  copy, offline image placeholders, labels, theme and in-document find now
  come from the package while PullRead keeps its bridge protocol, annotations,
  read-aloud, book pages, TTS, selection menu and print layout.
- Local-folder mirroring now runs on the published `local_folder_mirror`
  package: existing folder grants, bookmarks, mirror directories and pending
  edits are preserved, mirror state writes are atomic, corrupt state is
  quarantined instead of silently overwritten, and a failed source rename
  rolls back both sides.
- The bookshelf keeps its responsive cover grid instead of switching to a plain
  list, shows three covers per row on phones, and its cards adopt the compact
  "Detected in repositories" cover style: 3:4 covers with 8 px corners and no
  shadow across grid, continue, recent and detail views, sharing the
  generated-cover palette with PDF export.
- PDF export now runs in the background like repository cloning: the blocking
  progress dialog is gone, an app-wide banner and Android progress notification
  show per-chapter rendering and print progress with a cancel action, the user
  can keep navigating or reading while the PDF builds, and the share sheet opens
  when the file is ready.
- Clone and SSH credential flow is simpler: the Add repository dialog now only
  asks for the address and optional branch, automatically uses credentials saved
  in Settings, shows which saved SSH key or token will be used, keeps inline
  validation errors in the dialog, and links to Settings when an SSH key is
  missing. Add SSH key has built-in SSH addresses and usernames for GitHub,
  GitLab, Gitee, GitCode and AtomGit (only the key is needed; custom host/port/
  username fields appear for Other), GitHub uses `ssh.github.com:443` and stored
  GitHub keys work with both `github.com` and `ssh.github.com:443`, and
  `owner/repo` shortcut input only expands to HTTPS, never SSH.

### Fixed

- Detected-book cards no longer overflow their action buttons on narrow
  (320 px) screens; the Add to shelf/Open buttons stack end-aligned when they do
  not fit on one line.
- Long book PDF exports no longer fail at a fixed 60-second timeout: the
  timeout was removed, exports report progress as chapters render and during
  PDF writing, can be cancelled from the banner or notification, and keep
  their local print server alive if the reader page is closed mid-export.
- Reaching the bottom of a note now reveals the previous/next pager
  automatically even when the reader header is hidden; scrolling up or tapping
  to enter full screen hides it again.
- Note reader titles can wrap onto two lines so long English titles are
  readable instead of being truncated on the first line.
- Reader chrome now uses the same paper background as the rendered page for
  the app bar and the area behind the transparent system status bar; hiding
  the header no longer leaves a different-colored strip above the note.
- The note reader header no longer shows a redundant "Web render" subtitle
  under the note title, leaving more room for the title itself.
- Reader overflow menu is streamlined: font size and typography now live only
  in Reading appearance (which shows the current size and opens typography and
  layout), duplicate table-of-contents and Back entries are removed (book
  contents stays on the app bar and page contents stays in the book menu), and
  raw source moves under Rendering.
- Web reader loading now guards against page disposal and rapid retries:
  overdue boot steps close their local server instead of leaking it or
  attaching a WebView to a dead page, and repeated retry taps no longer start
  parallel loads.
- Dialogs that create text controllers (clone repository, add repository
  credentials, rename a book chapter, create a book from a directory tree) now
  dispose them after the dialog route closes, and async clipboard/file-picker/
  key-generation callbacks no longer touch a dismissed dialog.
- Canceling the chapter rename dialog no longer applies the edited title.
- Settings backup/restore now carries interface language, saved searches,
  repository bookshelf visibility, read-aloud speed and the auto-hide reader
  header preference; these keys were already allowlisted but were skipped when
  building the backup.
- Settings search now finds interface language, reading paper color, TOC chapter
  numbering and background sync schedule, and the language result opens its
  own language page.
- Reading metadata no longer crashes when a `.meta` file has malformed field
  types: repository info, progress, read-aloud position, stars, bookmarks and
  recent-reading entries are decoded defensively and healed on the next save.
- Android text-selection Highlight and Note actions now stay bound to the
  visible reader page: opening a linked note on top of another page and closing
  it again no longer leaves the underlying reader with a dead selection menu,
  and a covered route no longer disables the active page's menu.
- Tapping the code-block copy button again restarts its 2-second copied state
  instead of letting an earlier timer clear it early, and switching code
  viewer encodings quickly can no longer apply an older decode after the
  latest choice.
- Local-folder sync now keeps the existing mirror when the source folder or a
  source file becomes unreadable: revoked permissions, missing mounts and
  transient read errors no longer abort the sync or delete mirrored notes,
  and unreadable files are retried on the next sync.

## v3.2.0 (2026-12-27)

### Added

- SSH clone and private-repository support: paste/import an OpenSSH private key
  (with optional passphrase) or generate a new ed25519 key pair in the app and
  copy its public key, use SCP-style `git@host:owner/repo.git`, `git+ssh://` or
  `ssh://` addresses, save SSH keys per host/account in Settings, and pin server
  host keys on first use with mismatch protection. Clone, branch listing, pull,
  update checks and re-clone all work over SSH; private keys, passphrases and
  pins stay in system secure storage.

### Fixed

- Immersive reader chrome no longer janks or reverses scrolling when the
  header hides: the floating exit button is removed and the WebView keeps a
  constant platform-view size, with header/footer clearance applied via CSS
  insets and scroll compensation instead of resizing the WebView mid-scroll.
  Added an **Auto-hide reader header** switch (Settings → Reading & Display →
  Reading behavior) for readers who prefer the header always visible.
- Selection actions no longer get covered by the system text-selection menu.
  On Android, Highlight and Note are merged into the native ActionMode menu
  alongside Copy, Share, Select all, Translate and OEM/translation/AI entries;
  on other platforms the WebView toolbar docks to the edge opposite the
  selection so the native edit menu cannot overlap it.

## v3.1.0 (2026-12-26)

### Added

- Read aloud: the reader menu narrates the current note or book chapter from
  the rendered WebView content, highlights and scrolls to the active paragraph,
  and offers an in-app bar with pause/resume, stop, restart and 0.5×–2.0× speed.
  Playback keeps running in the background or with the screen locked through
  Android `TextToSpeech` in a foreground media service and iOS
  `AVSpeechSynthesizer` background audio, with Android notification controls.
  Position is saved per note/chapter in `.meta`, and book mode automatically
  continues into the next readable chapter.
- Cross-device backup workflow: the backup section shows the latest manual or
  automatic backup time and adds a localized “Move to another device” guide with
  export, share, import and restore steps; `docs/backup.md` documents what is
  included and excluded when moving `.meta` and settings to another device.
- Book PDF export and note PDF export: **Book details** and the reader menu can
  render a book or note into a fixed-layout A4 PDF and open the share sheet.
  Export uses the same offline WebView engine as reading, so KaTeX math, Mermaid
  diagrams, tables, images and highlighted code blocks keep their layout;
  long code lines wrap, chapters start on new pages, and books get a title page
  with their cover, author and description. PDF output does not depend on
  screen size or reader appearance settings.
- Book EPUB export: the Book details sheet can package a book into a
  self-contained EPUB 3 file and open the share sheet. Chapters render with
  Markdown headings, tables, task lists and code blocks as well-formed XHTML,
  local images and the cover are embedded, chapter-to-chapter links are
  rewritten, and missing or repository-escaping images are skipped safely.
- Background sync schedule and conflict handling: background sync can now run on
  launch, every 15 minutes, hourly, every 6 hours or daily while PullRead is
  open, including when returning to the app after an elapsed interval. Failed
  or diverged syncs are saved per repository and stay visible on the home
  repository card and a repository-page banner with Retry or Re-clone actions,
  clearing automatically after the next successful sync.
- Collections: add or remove a note from named collections in the reader menu
  (create new collections inline), browse cross-source collections grouped by
  name with opening and per-item removal, stored in each source's `.meta`
  metadata and included in backup/restore.
- Update inbox refinements: search changed files, filter by change type
  (added/modified/deleted), mark a single row read without opening it, and see
  per-source review progress. Empty filter results offer a localized reset
  action.
- Saved searches: global search can save the current query, content/title
  mode and source filter under an optional name, listed on the empty search
  screen for one-tap reuse or removal and included in `.meta` backup settings.
- Reading queue: the reader menu can add or remove a note from a cross-source
  reading queue stored in the local `.meta` metadata (preserving other meta
  fields), and a Reading queue page in the home overflow menu groups queued
  notes by source for one-tap opening or removal.
- Rich Jupyter notebook outputs: safe HTML outputs now convert to sanitized
  Markdown (headings, paragraphs, emphasis, inline/preformatted code, links,
  lists, blockquotes and horizontal rules) instead of showing a placeholder.
  Scripts, styles, iframes, forms, images, event handlers and unsafe URL schemes
  are discarded, and unsupported/interactive outputs keep the existing
  placeholder or fall back to `text/plain`.
- Annotation search: the cross-repository Annotations page now has a live
  text filter matching highlight quotes, notes, headings, paths and source
  names with case-insensitive AND terms, localized match counts and
  empty-result guidance while export still covers every saved annotation.
- Search syntax across repository and global search: quoted phrases, implicit
  and explicit AND, OR / `|`, `title:` / `path:` / `tag:` field filters and
  `/regex/` patterns, with localized syntax help, invalid-query feedback,
  path/tag-aware relevance ranking and snippets ranked by matched terms.
- Reader find improvements: the WebView find bar now offers whole-word and
  wrap-search toggles, reports the active match position, disables previous or
  next at the ends when wrap is off, and the Markdown editor's find and
  replace-all support whole-word matching.
- Tag management and editing: the Tags page can rename, merge and delete tags
  using local `.meta` override rules (rebuilt on every scan without modifying
  repository files), and the metadata is applied consistently to the tag index,
  reader and book metadata. The Markdown editor adds a tag picker that writes
  front matter tags while preserving other fields and line endings.
- Single-file loose entry: Markdown, Jupyter notebook and standalone HTML
  files shared from the system share sheet or opened from the Files app are
  read offline as a temporary copy without cloning a repository. Native code
  copies the selected file into the app cache, validates supported extensions
  and a 20 MB limit in English and Simplified Chinese, opens the existing
  reader/preview pages from an isolated temporary workspace, and removes the
  copy, progress and metadata when the reader is closed; system back/history
  relaunches do not reopen stale files.
- Immersive reading chrome: scrolling down hides reader bars and scrolling up
  reveals them, tapping the reading surface toggles full screen, and a floating
  exit control stays available across note, book Pages and code views. System
  back exits full screen first, and interactive content, selection toolbars and
  active text selections do not trigger the tap toggle.
- Common repository artifacts: PDF, Office/ebook documents, audio/video,
  archives, fonts, design files and other binaries remain visible in the file
  tree and local-folder mirrors. Opening one tries the platform viewer
  (Android intent / iOS Quick Look) on a read-only cache copy and falls back to
  a paginated hex preview with offsets and ASCII; unsupported platforms or
  missing viewers show a localized notice without touching repository files.
- Code viewer: go to line (toolbar button or Ctrl/Cmd+G) with range validation,
  and find options for match case, whole word and regular expressions with an
  invalid-pattern hint in both English and Simplified Chinese.
- Update review: pulls now capture changed-file line summaries and size-limited
  unified diffs in `.meta` (including deletions), and the update inbox links to
  an offline **Review changes** page with file switching, previous/next change
  navigation, deleted/binary/truncated states and local reviewed markers in
  English and Simplified Chinese.
- Live HTML and SVG preview: standalone `.html`, `.htm` and `.svg` files open
  with source/preview switching, keep JavaScript disabled by default behind an
  explicit per-file permission prompt, and are served read-only from a
  tokenised loopback route with a strict CSP, a fixed asset whitelist and a
  navigation policy that blocks leaving the preview while opening external
  `http`/`https`/`mailto`/`tel` links in the system browser or app. Source mode
  shows UTF-8/GBK-aware decoding, encoding and line endings.
- Code reading depth: the code viewer shows encoding and line-ending status,
  lets you reopen a read-only file with an explicit encoding, and relies on a
  clear 5 MB preview limit; outlines cover more languages (C#, Ruby, PHP,
  Swift, SQL, Lua, R), more extensions map to the right highlighter, and the
  local Markdown editor preserves CRLF and can convert encoding/line endings on
  save from the new **Encoding & line endings** dialog.

### Changed

- Jupyter notebooks (`.ipynb`) now render through the offline WebView frontend
  in both single-note and book Pages modes, with embedded notebook images
  served from a tokenised in-memory side store that supports image gallery,
  saving and sharing. ANSI cleanup, table conversion and unsupported-output
  placeholders are preserved.
- Removed the legacy renderer choice from **Settings → Reading & Display** and
  the reader menu; `.ipynb` notes no longer route to the native renderer.
- Markdown editor preview now uses the same offline WebView frontend as the
  reader (with KaTeX, Mermaid, code highlighting and copy support) and renders
  unsaved editor text through a temporary local server.
- Removed the legacy native Flutter renderer and its renderer-only helpers;
  all Markdown, notebook and preview reading now uses the WebView frontend,
  and the obsolete `readerEngine` preference is no longer read, exported or
  imported.
- Dropped the now-unused native rendering dependencies `markdown_widget`,
  `mermaid_flutter`, `flutter_math_fork` and `scroll_to_index`, updated the
  third-party notice inventory (127 hosted packages), and kept
  `flutter_highlight` for code viewer and source editor highlighting.
- Hardened the WebView reader: Mermaid diagrams over 20,000 characters or 500
  source lines keep their source with a localized notice instead of parsing,
  and the device performance baseline now measures WebView cold start, page load,
  scroll frame pacing and RSS (`docs/perf.md`).

### Fixed

- Immersive reading chrome no longer auto-scrolls or flickers between hidden
  and visible states: WebView viewport/resize/reflow changes are excluded from
  scroll-direction chrome toggles, breaking the resize → scrollY adjustment →
  chrome toggle feedback loop.
- Startup splash animation is no longer cut off by the fast bootstrap path:
  the app stays on the animated brand splash until the Lottie entrance finishes
  (or immediately proceeds when system animations are disabled).
- WebView Markdown task lists: multi-line checklist items no longer duplicate
  their first line or show raw Markdown (`labelAfter` bug in
  markdown-it-task-lists), and checklists flow as normal inline content instead
  of table-like columns when items contain inline code, emphasis or line breaks.

### Documentation

- Expanded the product goal to cover repositories maintained by coding agents
  alongside human-authored note and learning repositories; added Phase 6.5 to
  `PLAN.md` for agent-written code and document reading.

## v2.7.0 (2026-12-23)

### Localization

- Localized every Settings subpage (reading, appearance, repositories, file
  display, storage/data, recent reading, diagnostics, about and storage usage)
  and the settings search index, including English and Chinese search aliases;
  all new labels follow the active interface language.
- Localized the reader typography sheet and font/alignment labels, and improved
  English label wrapping at large text scales.
- Localized the bundled WebView reader frontend: it receives the active
  language and translated labels through `/reader/ui.js`, updates `<html lang>`,
  and localizes book sidebar/search/pager, selection toolbar, footnote label,
  alerts, copy buttons, image placeholders, Mermaid status/errors and reader
  annotation/link hints while keeping Chinese behaviour.
- Localized the home feed and repository browsing surfaces: continue-reading
  cards, repository/local-folder tabs and menus, clone progress banner and
  pull-progress dialog, repository file browser and search, branch/re-clone
  dialogs, capability hints and guidance dialogs, offline image pre-cache, and
  recent-reading timestamps now follow the active interface language.
- Localized content pages and shared actions: global search, tags, bookmarks,
  annotations and export sheets, update inbox, image save/share menus,
  Mermaid export, annotation editor/detail widgets, bookmark sheets and
  reader copy-full-text/previous-next controls.
- Localized the Markdown editor, code viewer and shared code view (find,
  replace, outline, wrap, selection tools and limit banners), ebook creation
  and chapter editing pages, reader font-size sheet, LFS pointer notice and
  annotation export content (Markdown titles, labels and highlight color names).
- Localized sync, clone, branch, pull and delete errors, local-folder note
  create/rename errors, backup export/import validation errors, Jupyter notebook
  parser/output placeholders, GFM alert labels, book outline/site fallback
  titles, the self-hosted platform label and annotation export content; callers
  now pass the active `AppStrings` through background isolates.
- Added an audit test that fails on new hardcoded Chinese display literals in
  `lib/src` and the bundled WebView reader JavaScript (with documented
  exclusions for localization tables, the bilingual settings search catalog,
  the legacy native reader pane and the internal clone-cancel sentinel).

### Startup

- Added an animated Lottie brand splash compiled from
  `design/icons/splash_animated.svg` with svg2lottie, with a static SVG fallback
  while loading and when system animations are disabled.

### Repositories and books

- Hidden the repository-page “Books in this repository” section by default and
  added a Settings → Repositories & Sync toggle to show it.
- Tightened automatic book detection: generic `docs/` and `doc/` folders and
  ordinary repository roots are no longer treated as ebooks; docsify, mdBook,
  MkDocs, Docusaurus, VitePress/VuePress, manifests and ordered chapter links
  still detect real books.
- Added private repository support with read-only HTTPS token credentials stored
  in system secure storage, optional session-only credentials, and actionable
  authentication errors.
- Removed the share-card feature and updated legacy native-renderer copy to
  clarify that it is planned for removal before 3.0.

## v2.6.0 (2026-12-21)

### Ebook mode

- Added automatic repo-as-book discovery for cloned repositories and local
  mirrors: recognizes docsify sites, mdBook/GitBook layouts, `SUMMARY.md` books
  and documentation folders, persists the index in `.meta`, refreshes it
  incrementally and surfaces detected books with one-tap "Add to shelf"
  onboarding while keeping manual chapter lists and the book editor.
- Improved docsify compatibility with a safe JS-literal config parser (no
  `eval`), supporting root and nested site roots plus `loadSidebar`,
  `basePath`, `alias`, `homepage`, `ext`, `relativePath`, `loadNavbar`,
  `coverpage`, `subMaxLevel`, `maxLevel`, `notFoundPage` and `auto2top`.
  Sidebar entries, relative `.md` links, `#/` routes, aliases and anchors stay
  inside Pages mode; missing or unknown routes show an actionable placeholder.
- Redesigned the Bookshelf with a "Continue reading" hero card, recent row,
  responsive cover grid, generative/real covers, progress and status badges,
  in-shelf search, filters, sorting, pinning and a book detail sheet with
  chapter progress and actions. Shelf metadata is persisted in `.meta` and
  cross-links to the source repository; Repositories remains the primary
  library and Tabs keeps its browser-style session model.
- Reworked ebook Pages reading: persistent header with book title, chapter
  position and overall progress; TOC highlighting and auto-scroll; book-wide
  search with jump-to-hit; previous/next chapter pager and next-chapter preload;
  loading shimmer; missing-chapter and unknown-route placeholders; notebook
  chapters rendered in Pages mode; shared reading appearance controls; and
  Android back that returns through chapter history, book home, then exits.
- Book progress now tracks per-chapter scroll positions and overall book
  progress without regressing on reopen, pull updates or moved chapters, and
  updates shelf/Continue-reading state immediately. Bookmarks, highlights and
  annotations can be browsed scoped to the book, and covers/remote images can
  be pre-cached for the whole book.
- Browser-style Tabs overview now switches tabs when tapping cards, updates
  live as tabs close, preserves each tab's navigation stack with stable session
  ids and keeps an explicit exit affordance and Simplified Chinese labels.

### Reading experience and localization foundation

- Added the English-first localization layer (`AppStrings` with English and
  Simplified Chinese tables, locale resolution, delegate and `context.s`),
  defaulted the app to English with an in-app language selector, and migrated
  the app shell, navigation, settings index, bookshelf/tabs titles and reader
  chrome to localized strings.
- Added whole-book image prefetch scoped to the selected book's chapters,
  reusing the existing offline image cache and progress/retry flow.
- Switched repository documentation and release notes to English (keeping
  `README.zh-CN.md` in sync), relicensed PullRead under the MIT License, and
  documented the topic-branch/PR workflow and community guidelines.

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
