# Reading Performance Baseline

PullRead reads notes through the bundled offline WebView frontend. This
document describes the manual baseline used before a release to catch
regressions in page load, scrolling and memory in that stack.

## Baseline test

The baseline lives in `integration_test/render_perf_test.dart`. It runs on a
real Android or iOS device in profile mode, where engine and WebView timings
are representative; debug builds and desktop test hosts are not used for
numbers.

```bash
# Full default sizes: warm-up (300 lines) then 500 / 2000 / 5000 lines.
flutter drive --profile -d <deviceId> \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/render_perf_test.dart

# Single size for a cleaner memory run (also sets the sample size).
flutter drive --profile -d <deviceId> \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/render_perf_test.dart \
  --dart-define=PERF_SIZES=2000
```

Each run generates a deterministic Markdown document (headings, paragraphs,
inline math, fenced code, tables, lists and `<details>` blocks), starts a real
`LocalReaderServer` and loads the document in a real `WebViewWidget` using the
bundled `assets/reader/` frontend. A warm-up case runs first and is not
reported.

The test prints one line per size:

```text
PERF|lines=2000|docKB=...|contentChars=...|coldStartMs=...|webLoadMs=...|scrollFrames=39|scrollP50Ms=...|scrollP95Ms=...|scrollMaxMs=...|scrollJankPct=...|scrollPx=...|rssBeforeMB=...|rssAfterLoadMB=...|rssAfterScrollMB=...|rssDeltaMB=...
```

## What is measured

| Metric | Definition | Check |
| --- | --- | --- |
| `coldStartMs` | Wall time from starting `LocalReaderServer` through `loadRequest` until the frontend posts its `ready` message | Cold-start responsiveness |
| `webLoadMs` | Wall time from `loadRequest` to `ready` (excludes server bind) | WebView page load and first render |
| `contentChars` | Rendered `#content` text length read back through JavaScript | Confirms content actually rendered, not just `ready` |
| `scrollP50Ms`, `scrollP95Ms`, `scrollMaxMs` | Frame intervals from a 40-step `requestAnimationFrame` scroll probe (39 intervals) | Scrolling smoothness |
| `scrollJankPct` | Percentage of probe intervals above 16.7 ms | Jank baseline |
| `rssBeforeMB`, `rssAfterLoadMB`, `rssAfterScrollMB`, `rssDeltaMB` | Process RSS before the server starts, after `ready`, and after scrolling | Cold-start and memory checks |

Compare rows for the same device, profile build, and line count across commits.
Investigate before release if `coldStartMs` / `webLoadMs` or scroll p95 grow
by more than about 15–20%, or if RSS delta grows noticeably. Record device
model, OS/WebView version and the raw `PERF|` lines in the release PR or
release checklist; do not hardcode hardware-specific thresholds in CI.

CI runs `flutter analyze` and the Linux widget/unit tests. This device test is
intentionally manual because it needs a real WebView engine and profile build.

## Frontend safeguards

- **Mermaid large-diagram guard**: the reader keeps Mermaid lazy-loaded and
  skips parsing/rendering diagrams whose source exceeds 20,000 characters or
  500 lines (`MERMAID_MAX_SOURCE_CHARS` / `MERMAID_MAX_SOURCE_LINES` in
  `assets/reader/reader.js`). Oversized diagrams stay as source with the
  copy-source button and a localized notice (`reader.mermaidTooLarge`), avoiding
  a main-thread stall and memory spike. Tests assert the guard and both
  translations exist.
- Unit/widget tests cover the local server responses, frontend assets and
  labels; the device baseline above covers frame pacing, cold start and RSS.
