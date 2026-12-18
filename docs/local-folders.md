# Local folders and the Markdown editor

> 细节文档：SAF 授权、增量镜像、编辑器写回与待写回队列。

- **Local folder reading** (`lib/src/local/local_folder_service.dart`): Android uses
  the `saf` package to authorize a tree URI (persisted; no real path, so `dart:io`
  cannot read it) and **incrementally mirrors** it to `<docs>/local/<name>`, then
  reuses `RepoPage` and the whole rendering pipeline — treat it as a repository, do
  not invent a second content-source abstraction. A `.pullread_local` marker
  distinguishes local sources; "sync" means
  re-mirror. Mirror only md/ipynb/code/images (skip files >32 MB); append a numeric
  suffix on name collisions.
- **iOS** cannot keep access to a picked path across launches. `IosFolderAccess`
  (`lib/src/local/ios_folder_access.dart`) calls the native `pullread/folder` channel
  (`ios/Runner/FolderAccess.swift`): `UIDocumentPickerViewController` for folders,
  a security-scoped bookmark stored with the folder record (`LocalFolder.bookmark`,
  encoded as `uri||name||bookmark`), and balanced
  `startAccessingSecurityScopedResource()` / `stopAccessingSecurityScopedResource()`
  around every mirror sync, source stat and write-back. `file_selector` on iOS has no
  directory picker and no bookmark support, so it must not be used for this path.
  When the bookmark cannot be resolved, keep the existing mirror instead of pruning
  it; the user can still read and re-authorize later.
- Incremental sync compares source-side `(size, mtime)` snapshots stored in
  `.pullread_manifest.json` at the mirror root.
- SAF authorization **must request write permission**
  (`pickDirectory(writePermission: true)`), otherwise the editor cannot write back.
- `.txt` is mirrored and opened as an ordinary code file, with no special case. Text
  decoding goes through `lib/src/utils/text_encoding.dart` (BOM-aware UTF-8 /
  UTF-16 LE/BE first, strict UTF-8, then GBK fallback; pure Dart). The editor keeps
  the detected encoding and BOM when saving.
- **Local Markdown editor** (`lib/src/ui/markdown_editor.dart`): opened from the
  reader's "edit" action for mirrored Markdown. Source/preview toggle, manual save,
  unsaved-changes prompt on exit. Saving writes both the mirror (dart:io) and the
  original folder (Android SAF `writeFileBytes(overwrite:)`, resolving each path
  segment with `child()`). Returning to the reader
  reloads automatically. Repository files remain read-only and are never committed.
- **Source highlighting and find/replace**: the source `TextField` uses
  `MarkdownEditingController`, which tokenizes Markdown with the `highlight` package
  and maps tokens to the GitHub / Atom One Dark palettes. Parse results are cached per
  text + brightness; it falls back to plain text while an IME composition is active,
  for texts over 100 KiB, or if parsing fails. The app bar "查找替换" action (or Ctrl+F /
  Ctrl+H on desktop) opens a bar with find query, hit count, case-sensitive toggle
  (`Aa`, off by default), previous/next, replace current and replace all; matches are
  marked in the editor, and replacers preserve the exact replacement string.
- **Local note create/rename** (`LocalFolderService.createNote` /
  `renameNote`, wired in `RepoPage`): local mirrors show "更多 → 新建笔记", which
  validates the filename (auto-appends `.md`, rejects separators / illegal characters)
  and writes the mirror first, then the source (`mkdirp` + `writeFileBytes(overwrite:
  false)` on SAF, path write on iOS/desktop). A source failure keeps the mirror copy
  and records it in `.pullread_pending.json`. Long-pressing a Markdown note renames it
  in the same directory in both mirror and source; if the source rename fails the
  mirror rename is rolled back. Renaming a pending new note writes the mirror content
  to the new source path and clears the pending entry.
- If write-back fails, record the file in `.pullread_pending.json` next to
  `.pullread_manifest.json`. Later incremental syncs **skip** those files and retry
  the write-back; never overwrite the mirror with stale source content. Settings →
  Storage & data → "pending write-backs" lists them, allows retry, or force-overwrites
  from the mirror.

---

