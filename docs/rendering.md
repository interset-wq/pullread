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
| ebook chapter (`book != null`) | `ReaderPane` |
| `forceNative` (long-image export, split view panes) | `ReaderPane` |
| platform without a WebView (widget tests, desktop CI) | `ReaderPane` |

Both directions are reachable from the UI: native overflow → 网页渲染, Web overflow →
原生渲染（长图导出）. Switching engines keeps the position because both write the same
`RepoMeta` fraction/heading.

The setting lives in 设置 → 阅读与显示 → 正文渲染 (`AppPrefs.readerEngine`), reset back
to `web` by the page's "restore".

## Web engine

### Frontend bundle (`assets/reader/`)

Vendored, no CDN, no runtime download:

- `index.html` — shell; loads everything from the local origin.
- `reader.js` — render pipeline, link handling, TOC, find, scroll/theme bridge.
- `reader.css` — typographic scale, tables, alerts, task lists, code, figure cards.
- `vendor/` — markdown-it 15, markdown-it-anchor, markdown-it-footnote,
  markdown-it-task-lists, DOMPurify 3, highlight.js 11 + GitHub light/dark themes +
  `hljs-languages.min.js` (Dart, Dockerfile, Nginx, PowerShell, Groovy, CMake,
  protobuf, HTTP, Elixir, Erlang, Scala, Haskell, Julia — omitted by the default CDN
  build), KaTeX 0.19 + local fonts, `katex-auto-render`.

The server sends
`Content-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: http: https:; media-src 'self' http: https:; font-src 'self' data:; connect-src 'self'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'`.

### Data path (`local_reader_server.dart`)

WebView on Android/iOS cannot reliably read a repo through `file://`, and relative
images need a stable origin. The app starts a **read-only loopback HTTP server** on a
random port with a random token:

- `/t/<token>/reader/*` — bundled frontend assets.
- `/t/<token>/api/note` — JSON `{markdown, title, noteBaseUrl, repoBaseUrl}`; the
  Markdown is produced by `ReaderController.load(normalizeHtml: false)`, i.e. front
  matter stripped, ipynb converted, MDX module syntax removed, **raw HTML kept**.
- `/t/<token>/repo/*` — repository media only (image/audio/video extensions,
  canonical-path check, symlink escape denied). HTML/JS files in the repo are never
  served as pages.

The token prevents other local apps or a browser from guessing the endpoint. The
server is closed when the page is disposed.

### Markdown pipeline

1. `protectTableMathPipes()` swaps `|` inside `$...$`/`$$...$$` before parsing so table
   delimiters do not split math (JS counterpart of the native issue-#2 fix).
2. markdown-it renders with `html: true`, linkify off, typographer off; plugins add
   permalink-free heading ids (GitHub-style slug), footnotes and task lists.
3. Fenced code is highlighted by highlight.js with the fence language; unknown
   languages fall back to plain `<pre>`, and `mermaid` fences stay as labeled source.
4. GFM alerts (`> [!NOTE]` …) are converted into colored callout cards after render.
5. KaTeX auto-render covers inline `$…$` and block `$$…$$`; currency like `$100` is not
   misdetected.
6. Relative image/link targets are rewritten against the note directory, falling back
   to the repo root (`xlink:href` included). `<picture>` without `<img>` gets a fallback
   image; `<iframe>` becomes a link card.

### Sanitization

DOMPurify runs on the rendered HTML with `SAFE_FOR_TEMPLATES`-style defaults plus a
profile that keeps `style` attributes (README alignment/colors) but removes
`script/style/link/meta/base`, `form`, `iframe`, event handlers and `javascript:`
URLs. SVG markup is allowed for inline icons. Markdown-it never evaluates JSX, and the
CSP blocks inline script even if something slipped through.

### Bridge contract

JS → Dart (JSON over `PullRead.postMessage`):

- `ready` — document rendered, TOC available.
- `toc` — `[{id, text, level}]`.
- `scroll` — `{fraction, heading, manual}`; `manual` is true only after a user gesture,
  which is the only case Dart persists progress.
- `link` — internal/external link tap; external URLs open in the system browser.
- `findResult` — `{total, index}` for the find bar.
- `error` — render failure with a retry button.

Dart → JS: `window.reader.setTheme(dark)`, `setFontSize(px)`, `setLineHeight(ratio)`,
`setPageMargin(px)`, `scrollToId(id)`, `scrollToFraction(f)`, `scrollByScreens(n)`
(volume keys / buttons), `find(query)`, `findNext()`.

### Opening the document

`LocalReaderServer.documentUri()` carries `path`, `theme`, `font`, `lh`, `margin`,
`progress`, `heading` and `anchor` as query parameters, so the first paint already uses
the saved appearance and position instead of flashing defaults. `lh` is a line-height
multiplier (1.4–2.2) and `margin` is horizontal padding in dp (8–32) — the same ranges
`AppPrefs` clamps to. `reader.js` maps them onto `--reader-line-height` and
`--reader-margin`, which `reader.css` consumes; `setLineHeight`/`setPageMargin` exist so
the values can be re-applied after `ready`.

### Reading features in the Web page

Menu: 导航 (从头读 / 所在目录), 原文源码 (`CodeViewerPage` on the raw
Markdown), 字号, 加书签/书签列表, 复制全文 (Markdown / plain text), 编辑 (local
mirrors only), 分享卡片 (`ShareCard`), 原生渲染（长图导出）, 重新加载, 返回. App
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
- Owns the surfaces the Web engine does not cover yet: ebook chapters
  (`BookReaderPage`), split view panes (`SplitReaderPage`, `forceNative`), long-image
  export/share, and `.ipynb`.
- Rendering rules that still matter here: unknown HTML/JSX stays inert text,
  `protectTableMathPipes()` before `MarkdownGenerator.buildWidgets`, lazy block layout
  with `AutoScrollTag` + contiguous heading slots, line height measured by
  `TextPainter`, mermaid via `mermaid_flutter`, SVG via `SvgPicture`.

## Code viewer

`lib/src/ui/code_viewer.dart` + `code_view.dart` render non-Markdown files: line
numbers synced with scrolling, right-edge scrollbar, wrap toggle, outline jump
(`code_outline.dart`), in-file find, selection copy and line highlighting. It is
shared by the Web page's 原文源码 action, so both engines show the same source view.

## Known gaps (Web engine)

- Mermaid renders as labeled source; `mermaid.js` is not bundled (it is the last
  native-only rendering feature).
- Long-image export and share card remain on the native renderer; the WebView is a
  platform view, so `RepaintBoundary` cannot capture it.
- `/repo/*` has no HTTP Range support, so seeking inside large audio/video is not
  available.
- Ebook chapters and split view still use the native engine.
- Hardware volume keys never reach Flutter on some devices (the system volume panel
  handles them), so volume paging is best-effort and unverified on those devices.
