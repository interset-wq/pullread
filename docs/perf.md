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
PERF|lines=2000|docKB=...|contentChars=...|coldStartMs=...|webLoadMs=...|scrollFrames=39|scrollP50Ms=...|scrollP95Ms=...|scrollMaxMs=...|scrollJankPct=...|scrollJankThresholdMs=...|scrollPx=...|rssBeforeMB=...|rssAfterLoadMB=...|rssAfterScrollMB=...|rssDeltaMB=...
```

## What is measured

| Metric | Definition | Check |
| --- | --- | --- |
| `coldStartMs` | Wall time from starting `LocalReaderServer` through `loadRequest` until the frontend posts its `ready` message | Cold-start responsiveness |
| `webLoadMs` | Wall time from `loadRequest` to `ready` (excludes server bind) | WebView page load and first render |
| `contentChars` | Rendered `#content` text length read back through JavaScript | Confirms content actually rendered, not just `ready` |
| `scrollP50Ms`, `scrollP95Ms`, `scrollMaxMs` | Frame intervals from a 40-step `requestAnimationFrame` scroll probe (39 intervals) | Scrolling smoothness |
| `scrollJankPct`, `scrollJankThresholdMs` | Share of probe intervals above 1.5× the median frame interval (about 25 ms at 60 Hz), and that threshold | Jank baseline |
| `rssBeforeMB`, `rssAfterLoadMB`, `rssAfterScrollMB`, `rssDeltaMB` | Process RSS before the server starts, after `ready`, and after scrolling (process-wide and noisy on Android) | Cold-start and memory checks |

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
  500 lines (the defaults in `markdown-reader-kit`, passed as `maxSourceChars`
  and `maxSourceLines` from `assets/reader/reader.js` and `print.js`). Oversized
  diagrams stay as source with the copy-source button and a localized notice
  (`reader.mermaidTooLarge`), avoiding a main-thread stall and memory spike.
  Tests assert the guard and both translations exist.
- Unit/widget tests cover the local server responses, frontend assets and
  labels; the device baseline above covers frame pacing, cold start and RSS.

## Recorded device baseline

Measured 2026-12-24 on a physical DIO AN00 (Android 12, API 31), profile build,
with the default `PERF_SIZES=500,2000,5000` run:

```text
PERF|lines=500|docKB=16|contentChars=15456|coldStartMs=841|webLoadMs=779|scrollFrames=39|scrollP50Ms=16.7|scrollP95Ms=16.8|scrollMaxMs=16.8|scrollJankPct=0.0|scrollJankThresholdMs=25.1|scrollPx=7200|rssBeforeMB=366|rssAfterLoadMB=386|rssAfterScrollMB=406|rssDeltaMB=40
PERF|lines=2000|docKB=62|contentChars=61312|coldStartMs=2261|webLoadMs=2202|scrollFrames=39|scrollP50Ms=16.7|scrollP95Ms=16.8|scrollMaxMs=16.8|scrollJankPct=0.0|scrollJankThresholdMs=25.1|scrollPx=7200|rssBeforeMB=403|rssAfterLoadMB=387|rssAfterScrollMB=415|rssDeltaMB=12
PERF|lines=5000|docKB=155|contentChars=153587|coldStartMs=4305|webLoadMs=4246|scrollFrames=39|scrollP50Ms=16.7|scrollP95Ms=33.5|scrollMaxMs=50.3|scrollJankPct=28.2|scrollJankThresholdMs=25.1|scrollPx=7200|rssBeforeMB=412|rssAfterLoadMB=393|rssAfterScrollMB=420|rssDeltaMB=8
```

An initial device run used a fixed 16.7 ms jank cutoff, which wrongly counted
normal 60 Hz frames (about 16.7 ms) as jank; the probe now defines jank as
intervals above 1.5× the median frame interval and reports that threshold.
The 5000-line sample still shows visible scroll jank (p95 33.5 ms), so very
long single notes remain the main scrolling risk to watch against this
baseline. RSS is process-wide and noisy on Android; treat `rssDeltaMB` as a
rough indicator rather than a precise per-document measurement.
