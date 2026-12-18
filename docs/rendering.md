# Rendering and reading surface

> 细节文档：正文渲染（Web 引擎与原生回退）、安全边界、前端包、桥接协议、代码查看。
> 红线规则见 `AGENTS.md` §5.2；阅读流程见 `docs/reading.md`。

## Why a Web engine

Note repositories contain arbitrary Markdown/HTML: quoted `>` inside attributes,
nested tables, `<details>`, `<picture>` without `<img>`, `<svg>/<video>`, four-backtick
fences, HTML entities, unknown JSX-ish tags. The native pipeline normalized that with
regexes and was inherently lossy, so complex documents lost content or leaked raw
tags. The reading surface is now a bundled browser frontend; the native Flutter
renderer stays as a fallback only.

## Engine routing

`lib/src/ui/markdown_viewer.dart` is the single decision point (`_useWebReader`):

| Condition | Engine |
| --- | --- |
| `AppPrefs.readerEngine == web` (default), Markdown note, Android/iOS | `WebReaderPage` |
| `readerEngine == native` | `ReaderPane` |
| `.ipynb` note (images live in `IpynbImageStore`) | `ReaderPane` |
| `forceNative` (split view panes) | `ReaderPane` |
| platform without a WebView (widget tests, desktop CI) | `ReaderPane` |

Both directions are reachable from the UI: native overflow → 网页渲染, Web overflow →
原生渲染. Switching engines keeps the position because both write the same
`RepoMeta` fraction/heading. Ebook books bypass this routing and always open in the
WebView through `BookPagesPage` (Pages mode, see below).

The setting lives in 设置 → 阅读与显示 → 正文渲染 (`AppPrefs.readerEngine`), reset back
to `web` by the page's "restore".

## Web engine

### Frontend bundle (`assets/reader/`)

Vendored, no CDN, no runtime download:

- `index.html` — shell; loads everything from the local origin, plus the book
  sidebar/pager containers.
- `reader.js` — render pipeline, link handling, TOC, find, scroll/theme bridge, and
  the Pages-mode site router/sidebar/search/pager.
- `reader.css` — typographic scale, tables, alerts, task lists, code, figure cards,
  book sidebar/search/pager.
- `vendor/` — markdown-it 15, markdown-it-anchor, markdown-it-footnote,
  markdown-it-task-lists, DOMPurify 3, highlight.js 11 + GitHub light/dark themes +
  `hljs-languages.min.js` (Dart, Dockerfile, Nginx, PowerShell, Groovy, CMake,
  protobuf, HTTP, Elixir, Erlang, Scala, Haskell, Julia — omitted by the default CDN
  build), KaTeX 0.19 + local fonts, `katex-auto-render`, and
  `mermaid.min.js` (`mermaid@10.9.8`, lazy-loaded only for mermaid fences).

The server sends
`Content-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: http: https:; media-src 'self' http: https:; font-src 'self' data:; connect-src 'self'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'`.

### Data path (`local_reader_server.dart`)

WebView on Android/iOS cannot reliably read a repo through `file://`, and relative
images need a stable origin. The app starts a **read-only loopback HTTP server** on a
random port with a random token:

- `/t/<token>/reader/*` — bundled frontend assets.
- `/t/<token>/api/note` — JSON `{markdown, title, meta, noteBaseUrl, repoBaseUrl}`;
  the Markdown is produced by `ReaderController.load(normalizeHtml: false)`, i.e.
  front matter stripped, ipynb converted, MDX module syntax removed, **raw HTML
  kept**; `meta` carries the front-matter display fields (`tags`, `date`, `author`,
  `description`, `cover`).
- `/t/<token>/api/site` — Pages-mode book metadata: title, root/home/initial paths,
  numbering flag and `pages[]` (`path`, `route`, `title`, `depth`, `number`,
  `isHome`).
- `/t/<token>/api/page?path=…` — lazily reads one chapter **outside**
  `ReaderController.load()` (no recents/progress side effects): front matter
  stripped, MDX module syntax removed, raw HTML kept, plus `title`, `meta`,
  `chapterTitle`, `prev`/`next` and the chapter-relative `noteBaseUrl`. Reads are
  cached by mtime/size and verified against the repository boundary. Only pages in
  the `BookSite` are served.
- `/t/<token>/api/search?q=…` — searches every page's title and body, returns
  `{path, route, title, count, snippet}` sorted by hit count then page order.
- `/t/<token>/repo/*` — repository media only (image/audio/video extensions,
  canonical-path check, symlink escape denied). HTML/JS files in the repo are never
  served as pages. Responses advertise `Accept-Ranges: bytes`; a single-range
  `Range: bytes=start-end|start-|-suffix` request returns `206 Partial Content`
  with `Content-Range`, while malformed/multi-range/out-of-bounds requests return
  `416 Range Not Satisfiable` with `Content-Range: bytes */<size>`.

The token prevents other local apps or a browser from guessing the endpoint. The
server is closed when the page is disposed.

### Markdown pipeline

1. `protectTableMathPipes()` swaps `|` inside `$...$`/`$$...$$` before parsing so table
   delimiters do not split math (JS counterpart of the native issue-#2 fix).
2. markdown-it renders with `html: true`, linkify off, typographer off; plugins add
   permalink-free heading ids (GitHub-style slug), footnotes and task lists.
3. Fenced code is highlighted by highlight.js with the fence language; unknown
   languages fall back to plain `<pre>`, and `mermaid` fences start as labeled source
   blocks that are replaced by rendered diagrams (see Mermaid below). Every code block
   and Mermaid diagram carries a top-right copy button and a top-left language
   label (fence language, or `text` when omitted; unknown languages keep their
   declared label); the click posts a `copy`
   message over the JS bridge and Flutter writes the system clipboard, because
   `navigator.clipboard` is not available in every system WebView.
   Front-matter `meta` (cover / author / date / description / tags) is inserted as a
   `.doc-meta` header built with `textContent` before the rendered body; relative
   cover paths resolve like body images and the header is excluded from in-text find.
4. Obsidian compatibility (`AppPrefs.obsidianCompat`, default off) is applied on the
   Dart side before the Markdown reaches either engine: `[[note|alias]]` /
   `[[note#heading]]` become standard relative links (with `.md` appended when
   missing), `![[image.png]]` becomes a Markdown image, and inline `#tag` becomes a
   `pullread-tag:<encoded>` link that opens the tag page. Fenced code, inline code,
   `<pre>` blocks and `\[[` are preserved; raw source and editor content are untouched.
   In the Web engine `pullread-tag:` is explicitly allowed by DOMPurify's URI regexp
   and styled as a tag chip; both engines route clicks through their link bridge.
5. GFM alerts (`> [!NOTE]` …) are converted into colored callout cards after render.
6. KaTeX auto-render covers inline `$…$` and block `$$…$$`; currency like `$100` is not
   misdetected.
7. Relative image/link targets are rewritten against the note directory, falling back
   to the repo root (`xlink:href` included). `<picture>` without `<img>` gets a fallback
   image; `<iframe>` becomes a link card.

### Mermaid

- `assets/reader/vendor/mermaid.min.js` (`mermaid@10.9.8`, MIT) is bundled and loaded
  lazily with a same-origin `<script>` only when the rendered document actually has
  `mermaid` fences; documents without Mermaid never pay for the 3.2 MB bundle. The
  loopback CSP (`script-src 'self'`) already permits it; no network fetch is involved.
  Version 10 is used because its bundle is ES2020-compatible, unlike Mermaid 11's ES2022
  syntax (`static {}` blocks), which fails to parse on older system WebViews such as
  Huawei WebView 12. Before loading, reader.js polyfills `structuredClone` (deep clone),
  `Object.hasOwn` and `String.prototype.replaceAll` when missing.
- Each `mermaid` fence keeps its source block visible while loading and after a load or
  parse failure (with a tip explaining the state). Valid diagrams are checked with
  `mermaid.parse` first, rendered sequentially with `mermaid.render`, then a
  `.mermaid-diagram` wrapper replaces the source block.
- A rendered diagram keeps the source block's top-right copy button, so the Mermaid
  source can be copied without opening the raw view; failed blocks keep both the
  source and the copy button.
- Mermaid runs with `securityLevel: 'strict'` and a `default`/`dark` theme matching
  the reader theme. DOMPurify is configured with `HTML_INTEGRATION_POINTS:
  { foreignobject: true }` so labels inside Mermaid's `<foreignObject>` elements are
  kept (and still sanitized as HTML). The generated SVG is sanitized
  through DOMPurify before insertion: `style` and `foreignObject` are allowed (Mermaid
  `htmlLabels` need them) while `script/link/meta/base/form/object/embed/iframe` and
  `srcdoc`/`formaction` are still stripped. Theme changes rerender existing diagrams.
- `ready` waits until Mermaid rendering settles (or all blocks fall back to source), so
  heading positions and progress restore run against the final layout. A document with
  no Mermaid fences settles on a microtask.

### Sanitization

DOMPurify runs on the rendered HTML with `SAFE_FOR_TEMPLATES`-style defaults plus a
profile that keeps `style` attributes (README alignment/colors) but removes
`script/style/link/meta/base`, `form`, `iframe`, event handlers and `javascript:`
URLs. The allowed URI regexp is DOMPurify's default plus `pullread-tag:` for inline
Obsidian tags. SVG markup is allowed for inline icons; Mermaid's SVG gets a separate DOMPurify
pass that additionally permits `style` and `foreignObject` (see Mermaid). Markdown-it
never evaluates JSX, and the CSP blocks inline script even if something slipped
through.

### Bridge contract

JS → Dart (JSON over `PullRead.postMessage`):

- `ready` — document rendered, TOC available. Pages mode adds `mode: "book"` plus
  `path`, `route`, `index`, `chapterTitle`, `bookTitle`, `total` and the pending
  `anchor`.
- `toc` — `[{id, text, level}]`.
- `scroll` — `{fraction, heading, manual}`; `manual` is true only after a user gesture,
  which is the only case Dart persists progress. Pages mode adds `path`, `route`,
  `index` so late events from the previous chapter are ignored.
- `pageMarkdown` — Pages mode reply to `requestMarkdown()` with the current
  chapter's raw Markdown for copy/share-card.
- `link` — internal/external link tap; external URLs open in the system browser.
- `findResult` — `{total, index}` for the find bar.
- `error` — render failure with a retry button.

Dart → JS: `window.reader.setTheme(dark)`, `setFontSize(px)`, `setLineHeight(ratio)`,
`setPageMargin(px)`, `scrollToId(id)`, `scrollToFraction(f)`, `scrollByScreens(n)`
(volume keys / buttons), `find(query)`, `findNext()`. Pages mode also uses
`openSidebar()`, `toggleSidebar()`, `openSearch()`, `loadPath(path)`,
`loadRoute(route, anchor)`, `nextPage()`, `prevPage()`, `requestMarkdown()` and
`restoreProgress(fraction, heading)`.

### Opening the document

`LocalReaderServer.documentUri()` carries `path`, `theme`, `font`, `lh`, `margin`,
`progress`, `heading` and `anchor` as query parameters, so the first paint already uses
the saved appearance and position instead of flashing defaults. `lh` is a line-height
multiplier (1.4–2.2) and `margin` is horizontal padding in dp (8–32) — the same ranges
`AppPrefs` clamps to. `reader.js` maps them onto `--reader-line-height` and
`--reader-margin`, which `reader.css` consumes; `setLineHeight`/`setPageMargin` exist so
the values can be re-applied after `ready`.

### Pages mode (ebooks)

A book is opened as one multi-page site inside the same WebView:

- `BookReaderPage` stays the Flutter library entry: choose a book, switch book
  roots, toggle numbering and see the chapter list/continue-reading card. Tapping
  continue or a chapter builds a `BookSite` and pushes `BookPagesPage`; from then
  on chapter navigation, book TOC and whole-book search live inside the WebView.
- `BookSite.fromOutline()` turns the `BookOutline` into site pages. The book-root
  `README.md` / `readme.md` / `index.md` (in that order) is the homepage: if it is
  not in the outline a leading `首页` page is added; the homepage route is `#/` and
  it is excluded from TOC numbering. Other pages get extension-less routes relative
  to the book root (collisions get `-2`, `-3`, …). Chapter numbering is optional
  (`RepoMeta.readBookNumbering`, falling back to `AppPrefs.tocNumbering`).
- `reader.js` fetches `/api/site` on boot and routes by `#/route?id=anchor`. Pages
  are fetched lazily from `/api/page`, rendered through the exact same
  markdown-it/DOMPurify/KaTeX/highlight.js pipeline as single notes, and reuse the
  existing `reader.css` typography. Markdown links to another site page switch
  routes without leaving the WebView (including `#anchor`), and the pager renders
  previous/next from the page payload.
- The book sidebar (left edge swipe, edge button, AppBar book button or menu
  "书目录") lists all pages with numbering; its search field queries `/api/search`
  and shows hit counts/snippets. Menu "全书搜索" opens the sidebar focused on search.
- `WebReaderPage(book: site)` bridges progress: `RepoMeta.saveProgressInfo` keeps
  per-chapter fraction + heading, `RepoMeta.saveBookProgress` tracks the current
  chapter for the library's continue card. Flutter updates title/star/bookmark
  scope to the active chapter on each `ready`, restores that chapter's saved
  position unless an anchor/find target was requested, and requests raw Markdown
  for copy/share card.
- The Pages-mode menu keeps 书目录 / 全书搜索, 原文源码 (active chapter), 字号,
  bookmarks (scoped to the active chapter), 复制全文, 编辑 (local mirrors),
  分享卡片, 重新加载 and 返回; the native-engine switch is hidden because a book
  is always WebView. Per-chapter TOC/find remain available in the AppBar.

### Reading features in the Web page

Menu: 导航 (从头读 / 所在目录), 原文源码 (`CodeViewerPage` on the raw
Markdown), 字号, 加书签/书签列表, 复制全文 (Markdown / plain text), 编辑 (local
mirrors only), 分享卡片 (`ShareCard`), 原生渲染, 重新加载, 返回. App
bar: star toggle, TOC sheet, in-text find.

A persistent footer bar switches to the previous/next note in the same directory.
The ordering comes from `siblingsInDirectory()` — the same helper the native reader
uses, so both engines always turn to the same note — and the tap goes through
`MarkdownViewerPage`, which keeps the engine routing intact (an adjacent `.ipynb`
falls back to native). Navigation uses `pushReplacement`, so flipping through a
directory never grows the back stack.

Bookmarks are paragraph-level (`RepoMeta.bookmarks`) and can be jumped to from the
sheet or the cross-source bookmarks page. Search results and bookmarks open the page
with `initialFindQuery`/`initialFraction`.

## Native fallback (`reader_pane.dart`)

- Same reading contract as above where it applies: TOC, find with heading-slot
  targeting, bookmarks, raw source, share card, wakelock (through
  `ReadingWakelock`), "read from start".
- Owns the surfaces the Web engine does not cover yet: `.ipynb` notebooks. Ebook
  chapters are no longer routed here; books open in Pages mode.
- Notebook conversion (`lib/src/notes/ipynb.dart`): markdown/code/raw cells become
  Markdown; stdout/stderr ANSI control sequences are stripped; images go to
  `IpynbImageStore` as short `pullread-ipynb://` references; simple `text/html` tables
  degrade to Markdown tables; unsupported rich outputs and unknown output types render
  visible placeholders instead of disappearing.
- Rendering rules that still matter here: unknown HTML/JSX stays inert text,
  `protectTableMathPipes()` before `MarkdownGenerator.buildWidgets`, lazy block layout
  with `AutoScrollTag` + contiguous heading slots, line height measured by
  `TextPainter`, mermaid via `mermaid_flutter` (fallback only), SVG via `SvgPicture`.
  Obsidian compatibility is applied by `ReaderController` (the same transform as the
  Web server's Pages reader), and `pullread-tag:` links open `TagPage` preselected.

## Code viewer

`lib/src/ui/code_viewer.dart` + `code_view.dart` render non-Markdown files: line
numbers synced with scrolling, right-edge scrollbar, wrap toggle, outline jump
(`code_outline.dart`), in-file find, selection copy and line highlighting. It is
shared by the Web page's 原文源码 action, so both engines show the same source view.

## Known gaps (Web engine)

- Mermaid is rendered client-side lazily; on very old/low-memory WebViews, or if
  `vendor/mermaid.min.js` fails to load, blocks stay as readable source with a tip.
- Long-image export is intentionally not offered (removed). Share cards render
  off-screen from the raw Markdown via `ShareCard`, independent of the WebView.
- Split view still uses the native engine; books use Pages mode in the WebView.
- Hardware volume keys never reach Flutter on some devices (the system volume panel
  handles them), so volume paging is best-effort and unverified on those devices.
