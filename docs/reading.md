# Reading flow, search and data

> 细节文档：首页、电子书、阅读流程（双引擎）、书签与进度、索引/搜索、标签、断链、
> 存储与设置。渲染细节见 `docs/rendering.md`。

## Home (`home_page.dart`, `home_feed.dart`)

- Three width modes: phone `<600`, tablet portrait `600–1000` (centered content
  band, two-column grids) and tablet landscape `≥1000` (left reading column +
  right repo/local pane with segmented tabs). The landscape header is drawn inside
  the two columns, so `HomePage` has no global `AppBar` there.
- Continue reading is a quiet divider row on phone and a large hero card on
  tablets. Recent reading is capped at five entries, deduped against the current
  continue-reading file, with a "全部 ›" list page.
- Repository and local-folder tabs are mutually exclusive (`HomeSegmentedTabs`).
  The add-repository entry is the FAB on the repo tab only; local folders use the
  dashed "添加本地文件夹" card and never show the FAB.
- Pin/delete (repos) and refresh/remove (local folders) live in each card's `⋮`
  menu; destructive actions confirm first. Cross-source 收藏 and 书签 stay reachable
  from the home `⋮` menu.
- Landscape single-repo mode shows a large repo card plus up to four "仓库内热门
  目录" cards derived from `NoteIndexCache` (hidden when the cache is empty) and a
  light guidance card.
- Tokens (paper/card/divider/green tint/pin/red) are defined once in `HomeTokens`
  inside `home_feed.dart`, with paired light/dark values; see `docs/style.md`.

## Ebook mode (`ui/books/`, `reader/book_reader_page.dart`, `reader/book_pages_page.dart`, `books/`)

- **Entry**: home footer NavigationBar with 阅读/电子书 tabs. The ebook tab
  (`BooksHomePage`) lists user-created books across all repos and local mirrors;
  the FAB opens the editor. Repo pages keep the AppBar ebook button as a
  manifest/SUMMARY-driven entry, and split reading accepts book chapters as
  pane entries.
- **Outline priority**: user-created books (`.meta/user_books/<来源名>.json`,
  never written back to the repo) win over `.pullread-book.json` manifest,
  mdBook `SUMMARY.md`, docsify `_sidebar.md`, then directory inference. Only the
  user can guarantee stable chapter order, so auto-inferred outlines are a
  fallback for reading, never the source of an "official" book.
- **Creation** (`BookEditorPage`): pick a source, then either one-tap scan of
  `docs/` / `doc/` Markdown (natural-sorted) or manual multi-select from the
  file list; chapters reorder by drag and are stored in `.meta`. `README.md`
  chapters are titled with their parent directory so a docs tree does not turn
  into a list of identical "README" rows. Switching source resets the scan
  scope and discards any in-flight scan from the previous source.
- **User-book storage**: `UserBookStore` writes `.meta/user_books/<来源名>.json`
  via a flushed temporary file + rename, and reads the temp file if the final
  rename was interrupted. Duplicate chapter paths are dropped on read.
- **Reading (Pages mode)**: this page remains the Flutter library entry (book
  selection, book-root switching, chapter list, numbering toggle, continue-reading
  card). Tapping a chapter or 继续阅读/开始阅读 builds a `BookSite` and opens
  `BookPagesPage` — the whole book as a Docsify-style multi-page site in the
  WebView. Book-root `README.md` / `readme.md` / `index.md` is the homepage at
  `#/` (prepended as 首页 if the outline omits it) and is skipped by numbering;
  other chapters get extension-less `#/<route>` routes. Inside the WebView, the
  book sidebar (edge swipe / edge button / AppBar / menu 书目录) lists all pages
  with numbering, its search field queries the whole book, and the bottom pager
  moves between adjacent pages; chapter links switch routes in place. The menu
  keeps whole-book search, active-chapter raw source/copy/share/edit, bookmarks
  scoped to the active chapter and reload.
- **Engine**: Pages mode always runs on the WebView (never the native fallback),
  reusing the same markdown-it + DOMPurify + KaTeX + highlight.js pipeline (and lazy
  Mermaid rendering) and CSS as single notes. Chapters are fetched lazily from
  `/api/page` without touching recents or progress; `/api/site` and `/api/search`
  drive the TOC and book search.
  Per-chapter progress is written with `RepoMeta.saveProgressInfo` (fraction +
  heading) and the current chapter with `RepoMeta.saveBookProgress` for the
  continue card. Discovered roots are cached in `.meta` `bookRoots` for instant
  switcher display, recomputed from real files on every open so stale entries never
  win. TOC numbering treats the shallowest chapter as level 1 (a `docs/` scan starts
  at 1, not 1.1), skips the homepage, and its on/off preference is stored per book
  root.
- **Missing chapters**: outlines may reference files deleted by a later pull
  while the note index is stale; opening validates the file first, shows a
  snackbar and rescans in the background instead of crashing. "Continue" skips
  the missing previous chapter and opens the next available one. A user book
  whose chapters are all missing stays an empty book instead of silently
  falling back to an auto-inferred outline from another directory.

## Reading flow (two engines)

- **Shell**: `MarkdownViewerPage` is the thin public page. It chooses the engine
  (see `docs/rendering.md`) and each engine owns its own scaffold, app bar and
  menus: `WebReaderPage` for the WebView surface, `ReaderPane` for the native one.
  Ebook books enter directly through `BookPagesPage` → `WebReaderPage(book)` (Pages
  mode) rather than `MarkdownViewerPage`. `ReaderPane(embedded: true)` drops the
  page `Scaffold`/`AppBar` and renders a compact pane bar so split reading can host
  two independent readers under one route.
- **Multi-open** (`reader/reader_tabs_page.dart`, `reader/reader_tab_controller.dart`):
  a first-class bottom tab ("多开") hosting browser-style tabs. One tab = one
  repository hosting the full `RepoPage`; the same repository may be opened in
  several tabs (each instance gets a `#n` suffix in the overview). Tabs are
  lazily built and kept alive in an `IndexedStack`, each with its own nested
  `Navigator`, so browsing depth and progress stay per tab. A floating
  square-with-count FAB opens a grid overview (switch / close / create tabs);
  when the 多开 tab is active the bottom `NavigationBar` is hidden, and the
  overview's home action returns to the previous tab. Tab sessions are
  in-memory only.
- **Open and resume**: after the first layout, restore the last position (heading
  anchor first, fraction fallback). Both engines offer "read from start" as a SnackBar
  action; the Web reader shows the hint after `ready`, but not when the page was
  opened with an explicit find/bookmark/anchor target. The Web engine restores the
  same `RepoMeta` fraction/heading, so switching engines resumes at the same spot.
- **Same-directory navigation**: both engines show a persistent previous/next bar
  ordered by `siblingsInDirectory()` (`notes/note_index.dart`). The Web page opens
  the neighbour through `MarkdownViewerPage` with `pushReplacement`, so an adjacent
  `.ipynb` still falls back to native and the back stack stays flat. Books use the
  Pages pager/sidebar instead of directory siblings. 从头读 and 所在目录 (a `RepoPage` for
  the note's directory) live in the Web menu's 导航 section.
- **Renderer parity**: star, TOC, find, raw source, copy, bookmarks, font size,
  typography, share card, sibling navigation and native fallback all work in both
  engines. Mermaid renders in both engines (Web loads the bundled `mermaid.js` lazily
  and falls back to a labeled source block on failure); split view still requires the
  native renderer, and books use Pages mode in the WebView.
- **Write progress only for user scrolls**: the native reader restores with
  `animateTo`/`scrollToIndex`, which also fires the `ScrollController` listener, so
  it confirms the round of scrolling was user-initiated
  (`ScrollStartNotification.dragDetails != null`, reset on
  `ScrollEndNotification`) before persisting (observed bug: 87% became 55%). The
  Web engine only persists when the bridge reports `manual: true`.
- **Bookmarks** are paragraph-level: record heading + whole-document fraction in
  `RepoMeta.bookmarks` (100 per repo, dedupe within 1% of the same file). The
  in-article panel can jump/delete; the Web reader has the same add/list/delete
  sheet. The cross-source `BookmarksPage` (home `⋮` → 书签) groups all by
  repository. Opening uses `MarkdownViewerPage.initialFraction` (lower precedence
  than `initialFindQuery`, and it skips resume).
- **Previous/next in the same directory** reuse `NoteIndexCache`; opening an article
  must not trigger a recursive scan. If the cache is missing, scan in the background
  and write it back.
- **In-text find**: the search icon opens a find bar. Native matches are reported by
  line in the same coordinate system as `TocEntry.line` (post-front-matter /
  converted body); jumps interpolate between heading slots and the per-character
  highlight (`MarkdownGenerator.textGenerator`, `_FindHighlightNode`, plain-text
  nodes only) pins the spot. The Web engine uses the browser's own text nodes and
  `<mark>` highlighting, with the same match counting and next/previous behaviour.
- **Search entry**: opening from a body search result passes `initialFindQuery` so
  the find bar opens, counts matches and jumps to the first one (both engines).
- **Raw source / copy**: both engines can open `CodeViewerPage` on the note source
  and copy the full text as Markdown or plain text.
- **Share card**: renderer-independent `ShareCard` (`ui/reader/share_card.dart`)
  draws the card from note title, source and excerpt and opens the system share
  sheet. Long-image export is intentionally not offered (removed in 2.0.0).
- **Recent reading** (`RepoMeta.pushRecent` / `readRecentEntries`): recorded per
  source root, not per repo. Git repos share `<reposRoot>/.meta/recents.json`;
  local mirrors must pass `recentsRoot: <docs>/local` so they share
  `<docs>/local/.meta/recents.json`. Entries carry an ISO-8601 timestamp;
  Settings → 最近阅读 merges both roots, sorts newest first and dedupes per
  source, keeping at most 30 entries (fixed capacity, no slider in settings).
  Filtering (`home_feed.dart`) also drops entries whose file no longer exists,
  so deleted/renamed notes never leave unresponsive ghost cards.
- **Repository reading status**: file rows show "read N% / finished" (<0.5% is not
  shown); the toolbar's "unread only" filter hides only files that already have
  reading records. Read all records at once with `RepoMeta.readAllProgress` and
  refresh when returning from the reader.
- **Wakelock**: both engines acquire/release through `ReadingWakelock`, so a Web
  page with a native page on top of it (or two split panes) does not switch the
  screen off early.

## Directory index and search

- **Index cache** (`lib/src/notes/note_index.dart`): repository file lists are
  scanned in a background isolate (never recursive `listSync` on the UI thread),
  cached to `<reposRoot>/.meta/index/<repoName>.json`, and rendered
  stale-while-revalidate. Remove the cache when deleting a repo/local folder or
  switching branches (the list is a snapshot of the old branch).
- **Branch switching** (`lib/src/ui/repo_page.dart` → `GitSyncService.switchBranch`):
  the "切换分支" menu item appears for Git repos only. After a successful switch the
  page clears the index cache and update markers, then rescans; reading progress and
  favorites are path-keyed and survive. Details in `docs/git-sync.md`.
- **Full-text search** (`lib/src/search/`): the repo page can switch between
  filename and body search; the home search icon opens
  `lib/src/ui/global_search_page.dart` across repositories and local folders
  (sequential per source, results stream in per group; local sources are labeled
  `本地 · <name>` so they stay distinct from same-named repos). Supports search
  history (persisted in `AppPrefs`, max 12; tap to search, ✕ to delete), source
  filters (multi-select; none = all) and "body / title only" modes.
  Single-character queries are allowed (the old 2-char gate blocked common CJK
  searches); history is recorded only when a result is actually opened
  (`_openHit`), so partial input like `flut` never becomes a history entry.
  Title-only matches filenames/paths without reading files and does not open with
  a find query.
- Body search reads md/ipynb inside an isolate (max 2 MB per file) and does linear
  matching: split the query on whitespace (including full-width spaces), require
  **all terms** (AND), and produce per-term highlight ranges with
  `SearchSnippet.highlights`. Markdown is searched after stripping front matter and
  normalizing HTML images, i.e. the same body the reader renders. Sort order: path
  matches all terms → match count → path (stable tie-break so pages never overlap
  or skip).
- **Pagination**: `RepoSearchService.searchPageSync/searchPage` returns a
  `RepoSearchPage` (`results`, `totalHitFiles`, `offset`, `hasMore`), 60 hit files
  per page by default. The repo content search shows the total and a 加载更多 button
  when more files match; global search tracks totals per source and appends the next
  page at the end of that source's group. Changing the query, mode or source filter
  bumps the sequence counter so in-flight first pages and load-more requests are
  discarded.
- **Deliberately no inverted index**: for Chinese 2-grams the postings are the same
  order of magnitude as the text, often larger after serialization, while note repos
  hold only a few MB. Page cache + `indexOf` is fast and has no index staleness.

## Tags, link checking, storage, settings

- **Tags** (`lib/src/notes/tag_index.dart`, `lib/src/ui/tag_page.dart`): home `⋮` →
  标签 opens a page aggregating front-matter `tags` from all repos and local mirrors
  (reads only the first 8 KB of each file, scans in an isolate). Selecting multiple
  tags requires ALL of them (AND) across sources. **Implicit directory tags** are a
  toggle (default on, top-right of the tag page).
- **Obsidian compatibility** (`lib/src/notes/obsidian_syntax.dart`): optional switch
  in 设置 → 阅读与显示 → 阅读行为 (default off). When on, the reader transforms
  `[[note]]` / `[[note|alias]]` / `[[note#heading]]` into repo-relative Markdown links
  (`.md` appended when no extension; `/` prefix anchors at repo root), `![[image.png]]`
  into Markdown image embeds, and inline `#tag` into clickable `pullread-tag:` links
  that open the tag page with that tag preselected. Code fences, inline code, `<pre>`
  blocks and escaped `\[[` are left untouched, and the raw/editor source is never
  rewritten. With the switch on, the tag page also scans body text (up to 512 KB per
  file) for inline tags; the tag page's empty-state hint no longer assumes front matter
  only.
- **Front matter** (`lib/src/notes/note_scanner.dart` → `FrontMatter`): strips the
  `---` header (also `...` close, CRLF, UTF-8 BOM; a closing `---` at EOF yields an
  empty body) and parses a YAML subset: scalar fields (`title`, `date`, `author`,
  `description`, `cover`, plus folded block scalars) and `tags` / `tag` in inline
  `[a, b]`, comma/quoted, or YAML block-list form. Both engines and Pages mode render
  `date` / `author` / `description` / `cover` (and tags on Web) as a metadata header
  above the body; it is part of the reading chrome, not body text, so repo search and
  in-text find do not match front-matter fields.
- **TOC filter & numbering**: the TOC sheet/sidebar has a keyword filter
  (display-only, jumps use original indices). Optional hierarchical chapter
  numbering (`AppPrefs.tocNumbering`, default off, settings → 阅读行为) prefixes
  entries with `2.1.3`-style paths computed from heading levels; blank intermediate
  levels count as 1. The Web engine has its own TOC sheet fed by the bridge.
- **Link checking** (`lib/src/notes/link_check.dart`): repo page "more → check broken
  links" validates relative links/images in bulk, including Markdown reference-style
  links (`[text][id]`, collapsed/shortcut, images) and page anchors in Markdown
  targets (ATX/setext headings, duplicate `-1` suffixes, explicit HTML `id`/`name`;
  same-file `#anchor` links included). External URLs and code blocks are skipped,
  percent-encoding is decoded and `../` resolved. Results are grouped by source file,
  show missing anchors as `path#anchor`, and are copyable. Strictly read-only.
- **Settings** (`lib/src/ui/settings/`): two-level Material 3 layout. The root has
  six navigation rows (reading, appearance, repositories, file display, storage/data,
  about) with current values; each subpage owns 2–4 card groups. 阅读与显示 contains
  line height, page margin, font size, 正文渲染 (网页/原生), keep-screen-on, TOC
  numbering and 折叠块默认展开 / Obsidian 兼容 toggles.
  Sliders keep a local draft and persist only on `onChangeEnd`; the fold threshold is
  disabled while long code folding is off; every subpage has "restore this page".
  Settings search (`settings_search.dart`) indexes every row including 正文渲染 and
  Obsidian 兼容.
- **Reading paper** (`lib/src/theme/reading_paper.dart`): the reading surfaces
  (Web reader, native reader, code viewer, editor) resolve their background from
  `AppPrefs.paperLight` (`white`/`sepia`) and `paperDark` (`soft`/`black` for OLED).
  The Web engine receives the resolved colors through `setTheme` and the page CSS
  variables.
- **Storage page** (`lib/src/ui/storage_page.dart`, `lib/src/utils/dir_size.dart`):
  settings → Storage & data → Storage shows disk usage for `repos`, `local`,
  `imgcache` and `.meta` (recursive sizes summed in a background isolate). Image cache
  can be cleared (delete files, keep the directory); the metadata section can clear
  reading history. Repo/mirror deletion stays on the home cards.
- **Storage & data settings** (`lib/src/ui/settings/data_settings_page.dart`): lists
  pending write-backs with a conflict badge and clears search history; reading history
  and favorites live under a separate destructive section with counts. Clearing them
  covers **both** source roots (`<docs>/repos` and `<docs>/local`) and counts come
  from `RepoMeta.countStars`, so local folders are never skipped.
