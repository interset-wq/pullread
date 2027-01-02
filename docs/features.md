# PullRead Features

This reference expands the summary in the [README](../README.md). It covers the
reader, synchronization, local-folder and storage workflows supported by
PullRead. For screenshots and a quick tour, visit the
[website](https://interset-wq.github.io/pullread/).

## Why PullRead

General-purpose mobile clients such as GitHub Mobile are built primarily around
multi-factor authentication, issues and pull requests, so repository reading is
an incidental, network-bound feature with limited Markdown rendering. PullRead
focuses on reading repository content well: offline-first cloning and sync,
browser-grade Markdown/HTML rendering, and structure-aware navigation. Issue/PR
management, account workflows, builds and Git writes are intentionally out of
scope.

| | Traditional online reading | PullRead |
| --- | --- | --- |
| Content organisation | Copy, export, re-layout | Original repository tree, never flattened |
| Updates | Manual copying | Incremental `pull`, changes are marked |
| Network | Online every time | Offline after cloning |
| Data ownership | Platform account | Repository and `.meta` stay on the device |
| Reading experience | Generic web layout | Browser-grade HTML + repository-aware navigation |

## Core workflow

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

## Rendering

### WebView frontend

- The offline WebView frontend renders Markdown, GFM and raw HTML the way a
  browser does. GFM alerts, task lists, footnotes, details blocks, nested
  tables, `<picture>`, `<video>` and inline SVG need no special-casing.
- **Math**: KaTeX inline `$...$` and block `$$...$$`. A `|` inside a table cell
  does not split a formula, and currencies such as `$100` are not misdetected as
  math.
- **Code highlighting**: highlight.js with the common language set plus Dart,
  Dockerfile, PowerShell, Nginx, HTTP, Groovy, CMake, protobuf, Elixir, Erlang,
  Scala, Haskell and Julia. The language is shown on the code block, and the
  source can be copied in one tap.
- **Mermaid**: `mermaid@13.0.0` is bundled. Fenced diagrams load and render on
  demand, switch/redraw with light and dark themes, and preserve the source with
  a notice on load or syntax errors. Oversized diagrams (over 20,000 characters
  or 500 source lines) are not parsed; they stay as source with a localized
  notice instead of stalling the page. No CDN is involved. Code blocks and
  diagrams both offer one-tap source copy (the Web engine uses the Flutter
  clipboard bridge).
- **Immersive reading**: scrolling down hides the reader chrome and scrolling
  up reveals it; tapping the reading surface toggles full screen and system
  back restores the chrome across note, book Pages and code views. Reaching the
  bottom of a note reveals its previous/next pager automatically even while the
  header remains hidden, and scrolling up, tapping to hide chrome or reloading
  hides it again. No floating exit button is shown, and the WebView keeps a
  constant layout size while header/footer visibility is applied through
  internal content insets, so auto-hiding cannot resize the viewport or reverse
  an in-flight scroll.
  Settings → Reading & Display → Reading behavior has an **Auto-hide reader
  header** switch for readers who prefer the header always visible. Links,
  images, annotations, task controls, selection toolbars and active selections
  do not trigger the tap toggle.
- **Loose single-file reading**: share or open one Markdown, plain text
  (`.txt`), Jupyter notebook (`.ipynb`) or standalone HTML file from the system
  share sheet or Files app without cloning a repository. The file is copied
  into a dedicated **Opened files** folder under **Local folders** (20 MB
  limit), opened with the normal offline reader, read-only text/code viewer or
  HTML preview (JavaScript remains disabled by default), and kept there for
  later reading; progress, bookmarks and annotations use the same metadata
  pipeline as other local sources. Opening a file with the same name keeps both
  copies, while the folder retains at most 50 newest files or 100 MB in total
  and prunes the oldest copies automatically. The **Opened files** card offers
  **Clear opened files** from its More button or long press without touching
  the original files. Unsupported files, multiple files and read failures show
  localized English/Simplified Chinese notices.
- **Obsidian compatibility (optional)**: enable **Settings → Reading & Display
  → Reading behaviour** to render `[[note]]`, `[[note|alias]]` and
  `[[note#heading]]` links, `![[image]]` embeds and inline `#tags` in the WebView
  engine and Pages mode. Inline tags are tappable and open the tag page; code
  blocks and raw source stay untouched.
- **Jupyter notebooks**: `.ipynb` files are converted to Markdown and rendered
  in the same WebView, in single-note and book Pages modes. ANSI escapes are
  stripped from stdout/stderr, unsupported rich outputs show placeholders, and
  embedded notebook images are kept in a tokenised in-memory side store and
  served as same-origin images (tap to open the gallery, save or share).

### Ebook Pages mode

The book root `README.md` (falling back to `readme.md` or `index.md`) becomes
the `#/` home page and the whole book is read lazily, chapter by chapter, in the
same WebView.

- A persistent book header shows the title, chapter position and overall
  progress.
- A sidebar table of contents highlights and scrolls to the current chapter.
- Book-wide search supports jump-to-hit, and a previous/next chapter pager sits
  at the bottom.
- Bookmarks, annotations and reading appearance controls are scoped to the book
  or shared with the article reader.
- Cross-chapter links and Android back stay inside the book; the next chapter is
  preloaded, and book covers/remote images can be cached for offline reading.
- Per-chapter scroll positions and book-level "last read" progress are stored in
  `.meta`, so pull updates or missing chapters do not lose the reader's place.
- **Export as PDF**: from **Book details** or the reader menu, render the book
  or current note into a fixed-layout A4 PDF through the same offline WebView
  engine. Math, Mermaid diagrams, tables, images and highlighted code blocks
  keep their layout, long code lines wrap, chapters start on new pages and
  every export begins with a cover/title page: the repository cover image when
  present, otherwise the same generated cover palette as the bookshelf, with
  title, author/date, description, tags and a localized PullRead footer (app
  name, tagline, "Generated with PullRead" and project URL). Single-note exports
  use the note's metadata cover when available and no longer repeat the title
  and byline above the article body. Export runs
  in the background without blocking the app: an in-app banner and Android
  progress notification show chapter progress and PDF-writing status with
  cancel, long books continue without a fixed timeout, and the file opens in
  the system share sheet when ready. Output is independent of screen size and
  reader appearance.
- **Export as EPUB**: from **Book details**, package the book into a
  self-contained EPUB 3 file for another e-reader. Local images and the cover
  are embedded, chapter links point at the generated spine files, raw HTML is
  escaped into well-formed XHTML, and the archive opens in the system share
  sheet without modifying repository files.

## Clone, branches and sync

- **Any Git host**: GitHub, Gitee, GitCode, GitLab and self-hosted Gitea
  repositories all work from their full repository URL. The platform enum is used
  for source display, short-URL expansion and built-in SSH endpoints; no
  platform REST API is called.
- **Private repositories**: save read-only HTTPS tokens once in **Settings →
  Repositories & Sync → Add credential** (GitHub/GitLab can use default
  usernames; self-hosted servers accept your username). The Add repository
  dialog only asks for the repository address and an optional branch; it shows
  which saved credential will be used and links to Settings when a token or SSH
  key is missing. Credentials live in system secure storage (Keychain / Keystore)
  and never appear in URLs, `.git/config`, `.meta` or backups. Clone, branch
  listing, pull and update checks authenticate automatically. Saved credentials
  show only host and username in Settings and can be deleted there.
- **SSH private repositories**: use any `git@host:owner/repo.git`,
  `git+ssh://` or `ssh://git@host[:port]/owner/repo.git` address. Save the key
  once under **Settings → Repositories & Sync → Add SSH key**: mainstream
  platforms (GitHub, GitLab, Gitee, GitCode, AtomGit) have built-in SSH
  addresses and usernames, so only the key (paste, import or **Generate key**)
  and an optional passphrase are needed; GitHub uses the built-in
  `ssh.github.com:443` endpoint and stored GitHub keys also work for
  `github.com`. **Other** reveals custom host/port/username fields. The public
  key is derived immediately for one-tap copying, and saved OpenSSH keys in
  Settings also expose a copy-public-key action. Short `owner/repo` or repo
  input only expands to an HTTPS URL for the default platform; SSH always needs
  a full address. Saved SSH keys are keyed by host/port/username and work for
  clone, branch listing, pull, update checks and re-clone. Server host keys are
  accepted on first connection and pinned (trust on first use); a changed host
  key fails with the server fingerprint until the pin is forgotten in Settings.
  Private keys, passphrases and pins stay in platform secure storage and never
  appear in URLs, `.git/config`, `.meta` or backups.
- **Full clone and auto-pull**: cloning puts a complete repository on the
  device. Optional background sync is off by default and can run on launch or
  repeat every 15 minutes, hourly, every 6 hours or daily while the app is open
  (startup and foreground resumes). Failed syncs, including diverged remote
  histories, are kept on the repository card and a repository-page banner with
  Retry/Re-clone actions until a sync succeeds. The repository page also
  supports pull-to-refresh and button sync.
- **Choose a branch when cloning**: leave the branch empty to follow the remote
  default, or fetch the remote branch list and pick one. Cloning checks out the
  remote HEAD first and then switches to the selected branch; if the switch
  fails, the default branch is kept with a notice.
- **Repository capability notices**: the repository page flags uninitialised
  submodules (empty or missing `.gitmodules` paths) and Git LFS usage
  (`.gitattributes`). Opening an LFS pointer shows a notice instead of treating
  the pointer as content, and the code viewer shows a banner above the pointer
  text. Submodule and LFS content are never fetched automatically while offline.
- **Background clone and notifications**: cloning does not block the app; the
  dialog closes after confirmation and you can keep browsing or switch apps. On
  Android a foreground service keeps a progress notification with a cancel
  button and turns it into a tappable "back to app" notification when done.
  In-app banners on the home and repository pages show the same progress;
  platforms without notification channels (iOS) fall back to the in-app banner.
- **Clone progress and cancellation**: progress reports objects and size, and
  the clone can be cancelled. Cancelled or timed-out clones clean up partial
  directories.
- **Switch branches**: **Repository page → More → Switch branch** lists local
  `origin/*` refs and works offline. It is a read-only checkout (no commit or
  push), and progress and favourites are preserved by path.
- **Remote address and mirrors**: **Repository page → More → Remote address**
  shows the local `origin` URL and lets you edit or copy it (for example to a
  mirror host). Saving updates `.git/config` and the repository metadata without
  fetching or deleting local files; saved credentials are only sent to their
  own host. The entry is hidden for local folder mirrors and opened files.
- **Offline commit history**: **Repository page → More → Commit history** reads
  the local Git history without network access: branch or detached-HEAD header,
  commit rows with author, relative time, short SHA and merge markers, load more
  and pull-to-refresh, commit details with message, parents and first-parent
  changed files, and per-file unified diffs with compact GitHub-style
  line-number gutters, binary/truncation notices and copy full SHA. The entry is
  hidden for local folder mirrors and opened files; history stays read-only.
- **Visible sync**: repository cards show the last sync time; files added,
  updated or deleted by a pull are badged, and the "update inbox" collects unread
  changes on a single page. Each source in the inbox shows changed-line totals
  and links to an offline **Review changes** page with a unified diff view,
  compact GitHub-style line-number gutters, previous/next change jumps,
  deleted/binary/truncated states and local reviewed markers stored in `.meta`.
- **Diverged history**: if the remote rewrote history and a fast-forward is
  impossible, PullRead asks you to re-clone instead of overwriting local
  progress and favourites.
- **Convert to local folder**: **Repository page → More → Convert to local
  folder** removes Git history and sync from a clone and keeps its files as a
  managed local folder. The conversion is irreversible and asks for
  confirmation first; local folders and opened files do not offer this action.

## Browsing and retrieval

- Browse the original directory structure (never flattened). Sort files by name
  or modification time and see reading status at a glance.
- **Startup splash**: the animated Lottie PullRead logo plays once, reveals the
  app name beneath it, and settles into a static final logo while the home page
  finishes loading so startup does not flicker or loop.
- **Home cards**: repository cards open on tap, and their More button or a long
  press exposes pin, create ebook, pre-cache network images, check broken links,
  switch branch, edit the remote address, open commit history, convert to a
  local folder and delete. Local-folder cards use the same action sheet for
  refresh and remove. Home repository, local-folder and opened-files cards omit
  the trailing chevron.
- **Multi-tab reading**: the **Tabs** destination keeps several complete
  repository or local-folder sessions open at once, including multiple tabs for
  the same source. Each tab keeps its own navigation stack while you move
  between its file tree, search, commits and reader pages; a floating tab-count
  button opens a grid overview for switching, adding, closing or exiting tabs.
  Tab sessions last for the current app run and are not persisted.
- **Tablet and wide-screen layouts**: at tablet widths the main destinations
  move from the bottom navigation bar to a navigation rail. Wide repository
  pages use a split list/preview layout, the article table of contents docks as
  a right-side panel, reader sheets become centered constrained dialogs, book
  details open as a dialog and the bookshelf grid expands to more columns.
- **Bookshelf tab (optional)**: the Bookshelf tab can be hidden from **Settings
  → Appearance → Navigation** when it is not used, shortening the bottom bar
  and removing its launcher shortcut; existing books and reading progress stay
  untouched.
- **Bookshelf**: a responsive cover grid shows three books per row on phones
  (with a continue-reading hero card, a horizontal recent row, search, status/
  format/repository filters and pin/sort controls) above the compact "Detected
  in repositories" cards for books not yet added. Shelf, continue, recent,
  detail and detected covers all keep the same 3:4 aspect ratio with 8 px
  corners and no shadow, and generated covers use a deterministic title-based
  palette.
- **PDF, Office and media artifacts**: PDF, Office/ebook documents,
  audio/video, archives, fonts, design files and other binaries stay visible in
  the file tree (and in mirrored local folders). On Android/iOS, PDF, DOCX,
  XLSX/XLS/ODS and PPTX (text preview) open in a bundled offline WebView viewer
  with local pdf.js, docx-preview/JSZip and SheetJS runtimes; the original file
  stays in the repository and is served only to the tokenised viewer route.
  The app bar still offers **Open with system app** and other artifacts try the
  platform viewer on a temporary read-only copy — Android `ACTION_VIEW` through
  a FileProvider cache copy, iOS Quick Look — and always keep a paginated hex
  preview with offsets, hexadecimal bytes and ASCII as fallback. Legacy binary
  `.doc`/`.ppt`, unsupported platforms, missing viewers and open failures show a
  localized notice; repository files are never modified.
- **Standalone HTML and SVG preview**: `.html`, `.htm` and `.svg` files open
  with source/preview switching. Preview loads through a tokenised loopback
  route limited to a fixed asset whitelist, with a strict CSP that blocks
  external resources, frames, objects and form submission. JavaScript is
  disabled by default; an explicit confirmation enables it for the current file
  only and turns it off when the page closes. Navigation stays inside the
  preview, and external `http`/`https`/`mailto`/`tel` links open in the system
  browser or app. Source mode shows decoded markup with encoding and line-ending
  status and the 5 MB preview bound.
- Non-Markdown files open read-only with syntax highlighting, synchronised line
  numbers, outline jumps (Dart, Python, JS/TS, Java/Kotlin, Go, Rust, C/C++,
  C#, Ruby, PHP, Swift, SQL, Lua, R, shell, YAML, INI/TOML), in-file search
  with case/whole-word/regex options, word wrap, go-to-line and a 5 MB preview
  limit with a clear truncation banner. The info chip shows encoding and line
  endings and opens a panel to reopen the read-only preview with another
  encoding (display-only; repository files are never modified).
- **In-repository search**: filename or body mode. Body results are grouped by
  file with hit counts and highlighted snippets, and paginate with "load more"
  beyond 60 matching files.
- **Cross-repository search**: query every repository and local source at once,
  with search history, source multi-select, title-only mode and per-source
  pagination.
- **Tags**: aggregate front-matter `tags` (including YAML block lists) and, with
  Obsidian compatibility enabled, inline `#tags` in the body. Filter across
  repositories with AND semantics and optionally treat directory names as
  implicit tags.
- **Front matter metadata**: show `cover`, `author` / `date`, `description` and
  tags above the body in the WebView engine and Pages mode.
- **System integration**: Android offers a home screen widget showing the
  current continue-reading note or ebook (or a short empty-state prompt) with
  reading progress and one-tap resume. The app icon long-press menu on Android
  and iOS offers localized shortcuts for Continue reading (when a note or
  shelf book is in progress), Bookshelf (when the tab is shown), Search and
  Updates; shortcuts and
  widget taps route into the running app and work from cold starts.
- **In-app updates**: Android checks GitHub Releases and downloads the release
  asset matching its installed package: `app-arm64-v8a-release.apk` for the
  main `com.intersetwq.pullread` package and `app-universal-release.apk` for
  the dedicated `com.intersetwq.pullread.universal` package. Release checks and
  APK downloads automatically probe GitHub and public mirror channels
  concurrently, use the fastest healthy channel with fallback to the others,
  and verify the release asset's SHA-256 digest before handing the APK to the
  system installer.
- **Broken-link check**: list dead relative links and images, including
  reference-style links and in-page anchor validation (heading slugs, duplicate
  headings, explicit HTML `id`/`name`), with a copyable report.

## Reading and annotations

- A floating article table of contents (TOC) supports keyword filtering and
  hierarchical numbering, highlights and scrolls to the current heading, and
  lets you temporarily toggle heading numbering while reading. On wide screens
  it opens as a right-side panel instead of a bottom sheet.
- Reading progress is saved per file and restored automatically.
- Previous/next file in the same directory uses one ordering across modes, with
  a persistent pager at the bottom. Enable **Chapter paging** in reading
  settings to make the footer buttons jump between `##` sections inside the
  current article for long notes; the reader's top-right menu can also toggle
  this per article. Articles with fewer than two `##` sections keep file-by-file
  paging.
- In-file search shows a hit count and previous/next controls; opening a search
  result jumps to the first hit.
- **Highlights and annotations**: select text in the reader to create highlights
  with optional notes, browse annotations per note or across the library, and
  export annotations as Markdown or JSON. Search and backups include
  annotations. On Android, Highlight and Note are merged into the system
  text-selection menu next to Copy, Share, Select all, Translate and any
  OEM/translation/AI items; on other platforms the WebView selection bar docks
  to the opposite edge of the selection so the native edit menu cannot cover it.
- **Share original files**: share the real Markdown, notebook, code or text file
  from the reader menu, the code viewer, or by long-pressing a file in the
  repository page. Sharing goes through the system share sheet (for example
  WeChat, email or another file handler), keeps the original filename, and never
  modifies repository files or leaves permanent copies.
- **Paragraph bookmarks**: add bookmarks from the reader menu and reach them
  from the home page and the bookmarks page across repositories.
- **Reading appearance**: configure font family, size, line height, page
  margins, alignment, paragraph spacing/indent and extra text scaling globally
  or override them per repository or book. A separate code font is available for
  code blocks, and the **Wide tables scroll** switch controls whether oversized
  tables scroll horizontally or wrap inside the viewport.
- **Read aloud**: start text-to-speech from the reader menu. The rendered
  headings, paragraphs, list items and table cells are read in order (code
  blocks and diagrams are skipped), the active paragraph is highlighted and
  scrolled into view, and a compact bar controls pause/resume, stop, restart and
  0.5×–2.0× speed. Narration continues in the background or with the screen
  locked (Android foreground media service with notification controls; iOS
  playback audio session), remembers the current paragraph per note/chapter in
  `.meta`, and continues into the next readable chapter in book Pages mode.
- **Favourites and history**: the home page aggregates favourites and continue
  reading; recent reading is available in Settings.
- Raw source view and copy full text (Markdown / plain text); the reader menu
  also exports the current note as a fixed-layout A4 PDF (see the book/note
  export workflow above).
- Image actions: long-press to save to the gallery, share or copy the address;
  remote images reuse the disk cache.
- **Keep screen on** applies while reading and releases when you leave.

## AI reading assistant (opt-in)

- **Disabled by default.** Configure an OpenAI-compatible base URL, model and
  API key under **Settings → AI Assistant**; **Load models** fetches the
  provider's `/models` list with the saved API key so a supported model can be
  selected instead of typed manually, and **Test connection** sends a small
  non-streaming request to verify the endpoint and key. Requests identify
  themselves with a `PullRead` User-Agent, and OpenCode Go gateway requests
  include the per-conversation `x-opencode-session` header the gateway
  requires. Base URL and API key fields offer clipboard paste and clear
  actions; focusing an empty field auto-fills from the clipboard when the
  content is a valid HTTP/HTTPS base URL or a non-empty single-line key.
  Existing content is never overwritten, and auto-filled API keys have
  whitespace removed. Copied API keys also have whitespace removed, and
  malformed values such as pasted `NAME=value` assignments or quoted strings
  are rejected with a localized error. The API key is stored in
  `flutter_secure_storage`, while AI settings use dedicated preference keys. AI
  configuration and keys are excluded from `.meta/`, backups, exports,
  diagnostics and logs; credentials are redacted before logging.
- **HTTPS by default.** Plain HTTP is rejected unless the user enables the
  insecure-HTTP switch after seeing a warning, intended for localhost or LAN
  endpoints. URLs with embedded credentials, queries or fragments are rejected.
- **Per-request context only.** No repo-wide indexing, embeddings, background
  upload or cloud account is used. **Explain** sends the selected text plus a
  bounded amount of surrounding context; **Summarize** sends the current note or
  chapter, truncated to a character budget. Source text is wrapped in explicit
  boundaries and treated as material, not instructions.
- **Reader workflow.** When enabled, **Explain** appears in the selection
  toolbar (and the Android native text-selection menu), and **Summarize** appears
  in the reader menu. The result sheet streams the response and offers Stop,
  Retry, Copy and **Save as annotation**; saving writes only to `.meta/` and
  never modifies repository files. The result sheet also supports follow-up
  questions: earlier turns stay only in memory for that open sheet and are
  discarded when it closes or the app restarts.
- **Code explanation.** The code viewer adds **Explain this file with AI** and
  an AI action in the line-selection toolbar for selected lines. Prompts include
  a bounded file or selection excerpt with surrounding lines and keep the same
  Stop/Retry/Copy/follow-up workflow.
- **AI ebook index builder in Lumi.** Ask Lumi to build an ebook index, or use
  **Bookshelf → Build ebook index with Lumi**, which opens Lumi with a prepared
  prompt for the selected source. With metadata writes enabled, Lumi explores
  the repository/local-folder directory structure and reads existing
  Markdown/Notebook notes through bounded read-only listing and file-reading
  tools, then saves a validated docsify-style `_sidebar.md` index as a user
  book in `.meta/user_books/`; repository files are never created or modified.
  Saved indexes open in the book reader, appear in full-text book search, edit
  in the book editor, and export through EPUB/PDF like other user books.
  Repeated saves update the Lumi-created index for that source. Legacy
  AI-generated virtual chapters already stored in `.meta` remain readable.
- **Lumi assistant tab.** When AI is enabled, a **Lumi** tab appears in the
  bottom navigation bar (or navigation rail). Lumi keeps persistent
  on-device conversations in app-private storage outside `.meta`, with
  history, new chat, delete, streaming replies, stop, retry and compact tool
  activity chips. It answers PullRead usage and settings questions from an
  offline guide and can read basic app info without extra permissions.
- **Explicit permissions.** **Settings → AI Assistant → Permissions** has
  three independent switches, all off by default: write metadata to `.meta`
  (annotations, bookmarks and ebook indexes; also allows reading repository/
  local-folder documents with the index tools), read/create/update Markdown
  notes in authorized local folders, and read the redacted diagnostics log.
  The permission set is validated again in the tool layer before every action;
  repository files, `.git` and hidden paths are read-only, local writes are
  limited to `.md`/`.markdown`/`.mdx`, and the system prompt only lists tools
  the user enabled.
- **Bug reports and diagnostics.** With diagnostics access enabled, Lumi can
  inspect recent redacted log entries, identify concrete errors with
  timestamps and tags, and draft a precise GitHub issue from app version,
  platform, reproduction steps and relevant excerpts. Conversations and
  tool results are never included in diagnostics exports.
- **Limitations.** Output quality and privacy depend on the configured provider;
  very long notes are truncated, prompts are not a security boundary, and the
  assistant is unavailable when no key/endpoint is configured. A real-provider
  smoke test requires the user's own provider credentials.

## Local folders

- Read without Git: on Android, authorise any folder through SAF (one
  authorisation persists).
- Authorised folders are **incrementally mirrored** into app-private storage and
  reuse the same browsing, rendering, search, progress and export pipeline as
  repositories.
- Supports Markdown, `.ipynb`, code and images. `.txt` files are detected as
  UTF-8 (with BOM), UTF-16 LE/BE or GBK, and the original encoding is preserved
  when saving.
- Local Markdown is editable: source and preview toggle, manual save and an
  unsaved-changes warning on exit. Preview renders the current unsaved text
  through the same offline WebView frontend as the reader. Source editing
  supports Markdown syntax highlighting and find/replace (find, next, previous,
  case-sensitive, replace current/all); saving writes back to both the mirror
  and the original folder. CRLF files keep their line endings, and
  **Encoding & line endings** converts the saved file to another
  encoding/line-ending style when needed.
- Create notes inside the mirror (**More → New note**) and long-press to rename
  Markdown notes; mirror and original folder change together. Failed writes or
  renames in the source folder are rolled back or queued for write-back.
- Failed write-backs are queued and retried automatically on the next sync under
  **Settings → Storage & Data → Pending write-backs**.

## Data, backup and storage

- **Repository metadata**: reading progress, favourites, recent reading, update
  markers, bookmarks, annotations and book data live in `.meta/` next to the
  repository. `pull` never touches them.
- **Backup and restore**: export or import a `.zip` backup of `.meta/` records
  (progress, bookmarks, annotations, favourites and allowlisted settings; never
  local-folder authorization). Imports validate the archive and merge records,
  and create a rotating safety snapshot first. Optional weekly local auto-backup
  keeps the latest five snapshots; the export row shows the latest manual or
  automatic backup time. The in-app **Move to another device** guide and the
  [cross-device backup workflow](backup.md) walk through exporting, sharing and
  restoring on a new phone or tablet, including what is and is not included.
- **Remote image cache**: instant display on a cache hit (including offline),
  capped at 200 MB with least-recently-used eviction.
- **Storage usage**: separate totals for repositories, local mirrors, image
  cache and metadata, with one-tap image cache cleanup.
- **Diagnostics**: an in-app diagnostics log can be viewed, copied, exported or
  cleared for troubleshooting.
