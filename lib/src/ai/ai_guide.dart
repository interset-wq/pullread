/// Built-in offline guide that Lumi can consult when helping users understand
/// PullRead. It describes user-facing behavior and where settings live; it
/// never contains secrets or repository content.
const String kAiAppGuide = r'''
# PullRead quick guide

PullRead is an offline-first mobile reader for Git repositories and local
folders. Repositories and mirrored folders are read-only; metadata such as
reading progress, bookmarks, annotations, collections and generated books is
kept outside the repository in `.meta`.

## Home and navigation
- The Repositories tab lists cloned Git repositories. The Local folders tab lists
  folders mirrored into app storage. Use the `+` button to add either.
- The Bookshelf tab collects user books and detected ebooks. The Tabs tab keeps
  several notes open in a reader-like tab strip. Settings is always the last tab.
- When AI is enabled, a Lumi tab appears in the bottom bar / navigation rail
  before Settings.
- The home app bar has global search, the updates inbox and a More menu
  (tags, starred, bookmarks, reading queue, collections, annotations, update all,
  theme).
- Pull to refresh a repository to sync updates. Update markers show files that
  arrived in the latest sync.
- Repository cards open on tap; More or a long press offers pin, create ebook,
  pre-cache images, check broken links, switch branch, remote address, commit
  history, convert to local folder and delete. Local-folder cards use More or a
  long press for refresh and remove. The Opened files folder keeps the newest 50
  files (up to 100 MB) and can be cleared from its card menu.

## Reading
- Tap a note to open the reader. The reader is an offline WebView renderer with
  Markdown, GFM, HTML, math, syntax highlighting and Mermaid diagrams.
- The top bar opens the table of contents (highlights the current heading and
  can temporarily toggle heading numbering), typography/appearance, search,
  bookmarks, annotations, and the article menu (summarize with AI, export PDF,
  copy full text, share, read aloud where available).
- Selecting text shows highlight, note and (when AI is enabled) Explain.
- Reading progress is saved automatically and appears in Continue reading.
- Long articles can be paged by `##` sections from the reader menu or
  Settings → Reading.
- Local Markdown files can be edited in source or preview mode; saves write to
  the mirror and to the authorized original folder when possible.

## Books and ebooks
- Bookshelf shows user books and detected ebooks. Detected books can be bookmarked
  or exported as EPUB/PDF.
- With AI enabled, Bookshelf → Build ebook index asks Lumi to inspect the
  source directory and existing Markdown notes, then generate a docsify-style
  `_sidebar.md` index saved as a user book in `.meta/user_books` without
  changing repository files. Lumi can also do this from a normal chat message.
- Book detail shows progress, reading status, chapters and export actions.

## Organization
- Bookmarks mark a reading position; annotations attach a note/highlight to a
  passage; collections group files across a repository.
- The reading queue keeps files for later. Tags are derived from notes and can
  be managed from More → Tags.
- Updates inbox lists new/updated files after sync.

## Data, privacy and diagnostics
- Settings → Data includes metadata backup/restore, storage usage and the
  diagnostics log. Backups contain `.meta` and allowlisted preferences, never
  repository files, credentials or AI keys.
- Settings → Diagnostics log (inside Data) lets you view, copy, share or clear
  redacted app logs. Common token/password patterns are masked before storage.
- Credentials and API keys use platform secure storage and are excluded from
  `.meta`, backups, exports, logs and diagnostics.
- Local folders are authorized once; Android uses SAF and data is mirrored to
  app storage with a pending write-back queue if the original is unavailable.

## AI and Lumi
- AI is off by default. Settings → AI Assistant configures an OpenAI-compatible
  base URL, model, API key, connection test and model list. HTTPS is required
  unless insecure HTTP is explicitly enabled.
- Lumi is the built-in assistant. It can explain text/code, summarize, keep
  persistent local conversations, answer app usage and settings questions,
  inspect the redacted diagnostics log, help draft GitHub issues and (when the
  related permission is enabled) save annotations/bookmarks or ebook indexes
  in `.meta`, read repository/local-folder documents for ebook indexes, or
  create and update notes in authorized local folders.
- AI permissions are separate switches in Settings → AI Assistant: write
  metadata (`.meta`), write local folders, and read diagnostics. All default off.
  The metadata permission also lets Lumi read repository/local-folder documents
  and save ebook indexes.
- Conversations are stored locally in app-private storage, not `.meta`, and are
  excluded from backups and exports. Use the history button in Lumi to reopen or
  delete them.
- Requests send only the current conversation and any tool result needed for
  that turn to the configured provider. There is no background indexing or
  hosted account.

## Troubleshooting and bug reports
- Ask Lumi to diagnose an issue. With the diagnostics permission on, Lumi can
  read recent redacted logs and app/device version info, identify likely errors,
  and draft a precise GitHub issue (title, summary, reproduction steps,
  expected/actual behavior, app version and relevant log excerpts).
- Never paste API keys or private repository content into a public issue.
- Repository sync failures are also shown on the repository card; check network,
  credentials and remote URL under More → Remote address.
''';
