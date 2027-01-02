# Third-Party Licenses and Attribution

PullRead itself is released under [MIT](LICENSE). This file lists the
third-party components distributed with the app or used to build it, together
with their licenses, to make distribution, auditing and downstream development
straightforward.

> This inventory is generated from `pubspec.lock` (Flutter 3.47 / Dart 3).
> Update it whenever dependencies change: added, removed or relicensed packages
> must be reflected here.
> In-app "Settings → About PullRead → Open-source licenses" shows the full
> license texts collected automatically by Flutter; this file is the auditable
> inventory kept in the repository.

## 1. Direct runtime dependencies

| Package | Version | License | Purpose |
| --- | --- | --- | --- |
| [`git2dart`](https://pub.dev/packages/git2dart) | 0.5.6 | MIT | Dart FFI bindings for libgit2 (clone / fetch / pull / checkout) |
| [`git2dart_binaries`](https://pub.dev/packages/git2dart_binaries) | 1.14.0 | MIT | libgit2 binaries and CA certificate bootstrap for each platform |
| [`crypto`](https://pub.dev/packages/crypto) | 3.0.8 | BSD-3-Clause | SHA-256 fingerprints for pinned SSH host keys |
| [`cryptography`](https://pub.dev/packages/cryptography) | 2.9.0 | Apache-2.0 | Pure-Dart Ed25519 key generation for in-app SSH keys |
| [`cupertino_ui`](https://pub.dev/packages/cupertino_ui) | 1.1.8 | BSD-3-Clause | Official Flutter Cupertino design widgets and page transitions |
| [`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage) | 11.2.0 | BSD-3-Clause | System secure storage for private repository credentials |
| [`material_ui`](https://pub.dev/packages/material_ui) | 1.14.0 | BSD-3-Clause | Official Flutter Material design widgets, themes and localizations |
| [`markdown`](https://pub.dev/packages/markdown) | 7.3.1 | BSD-3-Clause | Markdown parsing |
| [`flutter_highlight`](https://pub.dev/packages/flutter_highlight) | 0.7.0 | MIT | highlight.js bindings for code highlighting |
| [`highlight`](https://pub.dev/packages/highlight) | 0.7.0 | MIT | highlight.js lexer engine (editor source highlighting) |
| [`flutter_svg`](https://pub.dev/packages/flutter_svg) | 2.3.2 | MIT | SVG image rendering |
| [`lottie`](https://pub.dev/packages/lottie) | 3.8.2 | MIT | Lottie animation playback for the splash |
| [`archive`](https://pub.dev/packages/archive) | 4.5.2 | MIT | Archive/zip handling |
| [`app_settings`](https://pub.dev/packages/app_settings) | 9.0.1 | MIT | Open system settings after a permission denial |
| [`fast_gbk`](https://pub.dev/packages/fast_gbk) | 1.0.0 | BSD-3-Clause | GBK text decoding |
| [`http`](https://pub.dev/packages/http) | 1.6.0 | BSD-3-Clause | Image cache and conditional requests |
| [`path_provider`](https://pub.dev/packages/path_provider) | 2.1.6 | BSD-3-Clause | Application documents/cache directories |
| [`shared_preferences`](https://pub.dev/packages/shared_preferences) | 2.3.2 | BSD-3-Clause | Lightweight preference storage |
| [`shared_preferences_android`](https://pub.dev/packages/shared_preferences_android) | 2.3.2 | BSD-3-Clause | Android preferences implementation |
| [`saf`](https://pub.dev/packages/saf) | 2.1.2 | MIT | Android SAF directory authorisation |
| [`file_selector`](https://pub.dev/packages/file_selector) | 1.1.0 | BSD-3-Clause | Desktop directory selection |
| [`local_folder_mirror`](https://pub.dev/packages/local_folder_mirror) | 1.0.0 | MIT | Incremental local-folder mirror, pending write-back and conflict engine |
| [`share_plus`](https://pub.dev/packages/share_plus) | 13.3.1 | BSD-3-Clause | Image/file sharing |
| [`gal`](https://pub.dev/packages/gal) | 2.3.3 | BSD-3-Clause | Save images to the gallery |
| [`url_launcher`](https://pub.dev/packages/url_launcher) | 6.3.3 | BSD-3-Clause | Open external links |
| [`webview_content_kit`](https://pub.dev/packages/webview_content_kit) | 1.0.0 | MIT | Token-guarded loopback server, mounted content policies, JSON/raw routes and JSON bridge runtime for the WebView reader |
| [`webview_flutter`](https://pub.dev/packages/webview_flutter) | 4.14.1 | BSD-3-Clause | Platform WebView hosting the bundled offline reader frontend (Android/iOS) |
| [`path`](https://pub.dev/packages/path) | 1.9.1 | BSD-3-Clause | Repository link and local path normalisation |
| [`wakelock_plus`](https://pub.dev/packages/wakelock_plus) | 1.8.2 | BSD-3-Clause | Keep the screen on while reading |

## 2. Native components and assets bundled with the app

| Component | Version/source | License | Notes |
| --- | --- | --- | --- |
| Flutter SDK / Dart SDK | Flutter 3.47+ | BSD-3-Clause | App framework and engine; build artifacts include NOTICES |
| libgit2 | Provided by `git2dart_binaries` 1.14.0 | GPL-2.0 **with linking exception** | Local Git implementation; the exception allows distribution together with PullRead. Full text: [`LICENSES/libgit2-COPYING.txt`](LICENSES/libgit2-COPYING.txt); source: <https://github.com/libgit2/libgit2> |
| libssh2 | Provided by `git2dart_binaries` 1.14.0 (1.11.1) | BSD-3-Clause | SSH transport for clone/fetch/pull; unmodified. Full text: [`LICENSES/libssh2-BSD-3-Clause.txt`](LICENSES/libssh2-BSD-3-Clause.txt); source: <https://libssh2.org/> |
| CA certificate bundle | `cacert.pem` bundled with `git2dart_binaries` (from curl / Mozilla) | MPL-2.0 | Used only for HTTPS certificate validation; unmodified |
| JetBrains Mono | 2.211 | SIL OFL-1.1 | Code font; full text: [`LICENSES/JetBrainsMono-OFL.txt`](LICENSES/JetBrainsMono-OFL.txt) |
| Material Icons | Bundled with `material_ui` | Apache-2.0 | UI icons |
| AndroidX Core (`androidx.core:core` 1.17.0) | Maven, already bundled via Flutter plugins | Apache-2.0 | FileProvider for read-only artifact cache copies handed to Android system viewers |
| App icons and logo | This project | MIT | `assets/icons/`, `assets/icon/`, `design/icons/` |
| Animated splash | Compiled from `design/icons/splash_animated.svg` with svg2lottie 0.3.1 | MIT | `assets/lottie/splash.json`; the compiler is build-time only and not bundled |
| markdown-reader-kit | 1.0.0 | MIT | Published npm browser runtime vendored into `assets/reader/vendor/markdown-reader.{js,css}`; full text: [`LICENSES/markdown-reader-kit-MIT.txt`](LICENSES/markdown-reader-kit-MIT.txt) |
| markdown-it | 15.2.1 | MIT | Markdown parsing bundled inside markdown-reader-kit; full text: [`LICENSES/markdown-it-MIT.txt`](LICENSES/markdown-it-MIT.txt) |
| markdown-it-footnote | 4.1.0 | MIT | Footnotes bundled inside markdown-reader-kit; full text: [`LICENSES/markdown-it-footnote-MIT.txt`](LICENSES/markdown-it-footnote-MIT.txt) |
| DOMPurify | 3.5.2 | MPL-2.0 OR Apache-2.0 | HTML/SVG sanitization bundled inside markdown-reader-kit, distributed under the Apache-2.0 option; both texts in [`LICENSES/dompurify-Apache-2.0.txt`](LICENSES/dompurify-Apache-2.0.txt) and [`LICENSES/dompurify-MPL-2.0.txt`](LICENSES/dompurify-MPL-2.0.txt) |
| KaTeX | 0.19.1 | MIT | Math, CSS and 20 local woff2 fonts in `assets/reader/vendor/` (`LICENSES/katex-MIT.txt`) |
| highlight.js | 11.13.0 | BSD-3-Clause | Code highlighting bundled inside markdown-reader-kit (`LICENSES/highlight.js-BSD-3-Clause.txt`) |
| mermaid | 13.0.0 | MIT | Lazy Mermaid runtime (`assets/reader/vendor/mermaid.min.js`); texts: [`LICENSES/mermaid-MIT.txt`](LICENSES/mermaid-MIT.txt), [`LICENSES/mermaid-THIRD_PARTY_NOTICES.txt`](LICENSES/mermaid-THIRD_PARTY_NOTICES.txt) |
| pdf.js | 3.11.174 | Apache-2.0 | Offline PDF preview runtime vendored into `assets/reader/viewer/vendor/pdf.{min.js,worker.min.js}`; full text: [`LICENSES/pdfjs-dist-Apache-2.0.txt`](LICENSES/pdfjs-dist-Apache-2.0.txt) |
| PDF.js CMaps | 3.11.174 | BSD-3-Clause | PDF.js character maps in `assets/reader/viewer/vendor/cmaps/`; full text: [`LICENSES/pdfjs-cmaps-BSD-3-Clause.txt`](LICENSES/pdfjs-cmaps-BSD-3-Clause.txt) |
| PDF.js standard fonts | 3.11.174 | BSD-3-Clause / SIL OFL-1.1 | Foxit and Liberation fonts in `assets/reader/viewer/vendor/standard_fonts/`; texts: [`LICENSES/pdfjs-standard-fonts-Foxit-BSD-3-Clause.txt`](LICENSES/pdfjs-standard-fonts-Foxit-BSD-3-Clause.txt), [`LICENSES/pdfjs-standard-fonts-Liberation-OFL.txt`](LICENSES/pdfjs-standard-fonts-Liberation-OFL.txt) |
| JSZip | 3.10.2 | MIT | DOCX/PPTX archive parsing bundled in `assets/reader/viewer/vendor/jszip.min.js` (MIT option); full text: [`LICENSES/jszip-MIT.txt`](LICENSES/jszip-MIT.txt) |
| docx-preview | 0.4.1 | Apache-2.0 | Offline DOCX rendering vendored in `assets/reader/viewer/vendor/docx-preview.min.js`; full text: [`LICENSES/docx-preview-Apache-2.0.txt`](LICENSES/docx-preview-Apache-2.0.txt) |
| SheetJS xlsx | 0.18.5 | Apache-2.0 | Offline XLSX/XLS/ODS preview vendored in `assets/reader/viewer/vendor/xlsx.full.min.js`; full text: [`LICENSES/xlsx-Apache-2.0.txt`](LICENSES/xlsx-Apache-2.0.txt) |
| argparse | 3.0.5 | PSF-2.0 | Transitive dependency bundled via markdown-it (`LICENSES/argparse-PSF-2.0.txt`) |
| entities | 8.1.0 | BSD-2-Clause | Transitive dependency bundled via markdown-it (`LICENSES/entities-BSD-2-Clause.txt`) |
| linkify-it | 6.1.2 | MIT | Transitive dependency bundled via markdown-it (`LICENSES/linkify-it-MIT.txt`) |
| mdurl | 2.1.0 | MIT | Transitive dependency bundled via markdown-it (`LICENSES/mdurl-MIT.txt`) |
| punycode.js | 2.3.1 | MIT | Transitive dependency bundled via markdown-it/linkify-it (`LICENSES/punycode.js-MIT.txt`) |
| uc.micro | 3.0.0 | MIT | Transitive dependency bundled via linkify-it (`LICENSES/uc.micro-MIT.txt`) |

### About the libgit2 GPL exception

libgit2 uses GPL-2.0 + linking exception: linking **unmodified** libgit2 into
another program and distributing it does not require that program to be licensed
under the GPL as a whole. PullRead does not modify libgit2 sources and only uses
its prebuilt binaries through `git2dart_binaries`; replacing or modifying
libgit2 must continue to comply with GPL-2.0.

## 3. Complete dependency inventory

The table below covers all 132 hosted packages in `pubspec.lock` (excluding
packages shipped with the Flutter/Dart SDK). "Transitive" means pulled in
indirectly by a direct dependency and still bundled with the app; "Development"
means used only for builds, icon generation and tests, and not included in the
app package.

| Package | Version | License | Usage |
| --- | --- | --- | --- |
| [`app_settings`](https://pub.dev/packages/app_settings) | 9.0.1 | MIT | Runtime |
| [`archive`](https://pub.dev/packages/archive) | 4.5.2 | MIT | Runtime |
| [`fast_gbk`](https://pub.dev/packages/fast_gbk) | 1.0.0 | BSD-3-Clause | Runtime |
| [`file_selector`](https://pub.dev/packages/file_selector) | 1.1.0 | BSD-3-Clause | Runtime |
| [`flutter_highlight`](https://pub.dev/packages/flutter_highlight) | 0.7.0 | MIT | Runtime |
| [`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage) | 11.2.0 | BSD-3-Clause | Runtime |
| [`flutter_secure_storage_darwin`](https://pub.dev/packages/flutter_secure_storage_darwin) | 0.4.3 | BSD-3-Clause | Transitive |
| [`flutter_secure_storage_linux`](https://pub.dev/packages/flutter_secure_storage_linux) | 3.0.3 | BSD-3-Clause | Transitive |
| [`flutter_secure_storage_platform_interface`](https://pub.dev/packages/flutter_secure_storage_platform_interface) | 2.1.1 | BSD-3-Clause | Transitive |
| [`flutter_secure_storage_web`](https://pub.dev/packages/flutter_secure_storage_web) | 2.1.1 | BSD-3-Clause | Transitive |
| [`flutter_secure_storage_windows`](https://pub.dev/packages/flutter_secure_storage_windows) | 4.2.2 | BSD-3-Clause | Transitive |
| [`flutter_svg`](https://pub.dev/packages/flutter_svg) | 2.3.2 | MIT | Runtime |
| [`gal`](https://pub.dev/packages/gal) | 2.3.3 | BSD-3-Clause | Runtime |
| [`git2dart`](https://pub.dev/packages/git2dart) | 0.5.6 | MIT | Runtime |
| [`git2dart_binaries`](https://pub.dev/packages/git2dart_binaries) | 1.14.0 | MIT | Runtime |
| [`http`](https://pub.dev/packages/http) | 1.6.0 | BSD-3-Clause | Runtime |
| [`local_folder_mirror`](https://pub.dev/packages/local_folder_mirror) | 1.0.0 | MIT | Runtime |
| [`markdown`](https://pub.dev/packages/markdown) | 7.3.1 | BSD-3-Clause | Runtime |
| [`path_provider`](https://pub.dev/packages/path_provider) | 2.1.6 | BSD-3-Clause | Runtime |
| [`saf`](https://pub.dev/packages/saf) | 2.1.2 | MIT | Runtime |
| [`share_plus`](https://pub.dev/packages/share_plus) | 13.3.1 | BSD-3-Clause | Runtime |
| [`shared_preferences`](https://pub.dev/packages/shared_preferences) | 2.3.2 | BSD-3-Clause | Runtime |
| [`shared_preferences_android`](https://pub.dev/packages/shared_preferences_android) | 2.3.2 | BSD-3-Clause | Runtime |
| [`url_launcher`](https://pub.dev/packages/url_launcher) | 6.3.3 | BSD-3-Clause | Runtime |
| [`wakelock_plus`](https://pub.dev/packages/wakelock_plus) | 1.8.2 | BSD-3-Clause | Runtime |
| [`flutter_launcher_icons`](https://pub.dev/packages/flutter_launcher_icons) | 0.14.4 | MIT | Development |
| [`flutter_lints`](https://pub.dev/packages/flutter_lints) | 6.0.0 | BSD-3-Clause | Development |
| [`path_provider_platform_interface`](https://pub.dev/packages/path_provider_platform_interface) | 2.1.3 | BSD-3-Clause | Development |
| [`plugin_platform_interface`](https://pub.dev/packages/plugin_platform_interface) | 2.1.8 | BSD-3-Clause | Development |
| [`args`](https://pub.dev/packages/args) | 2.7.0 | BSD-3-Clause | Transitive |
| [`async`](https://pub.dev/packages/async) | 2.13.1 | BSD-3-Clause | Transitive |
| [`boolean_selector`](https://pub.dev/packages/boolean_selector) | 2.1.2 | BSD-3-Clause | Transitive |
| [`characters`](https://pub.dev/packages/characters) | 1.4.1 | BSD-3-Clause | Transitive |
| [`checked_yaml`](https://pub.dev/packages/checked_yaml) | 2.0.4 | BSD-3-Clause | Transitive |
| [`cli_util`](https://pub.dev/packages/cli_util) | 0.4.2 | BSD-3-Clause | Transitive |
| [`clock`](https://pub.dev/packages/clock) | 1.1.3 | Apache-2.0 | Transitive |
| [`code_assets`](https://pub.dev/packages/code_assets) | 2.1.0 | BSD-3-Clause | Transitive |
| [`collection`](https://pub.dev/packages/collection) | 1.19.1 | BSD-3-Clause | Transitive |
| [`cross_file`](https://pub.dev/packages/cross_file) | 0.3.5+5 | BSD-3-Clause | Transitive |
| [`crypto`](https://pub.dev/packages/crypto) | 3.0.8 | BSD-3-Clause | Runtime |
| [`cryptography`](https://pub.dev/packages/cryptography) | 2.9.0 | Apache-2.0 | Runtime |
| [`cupertino_ui`](https://pub.dev/packages/cupertino_ui) | 1.1.8 | BSD-3-Clause | Runtime |
| [`dbus`](https://pub.dev/packages/dbus) | 0.8.0 | MPL-2.0 | Transitive |
| [`equatable`](https://pub.dev/packages/equatable) | 2.1.0 | MIT | Transitive |
| [`fake_async`](https://pub.dev/packages/fake_async) | 1.3.3 | Apache-2.0 | Transitive |
| [`ffi`](https://pub.dev/packages/ffi) | 2.2.0 | BSD-3-Clause | Transitive |
| [`ffi_leak_tracker`](https://pub.dev/packages/ffi_leak_tracker) | 0.1.2 | BSD-3-Clause | Transitive |
| [`file`](https://pub.dev/packages/file) | 7.0.1 | BSD-3-Clause | Transitive |
| [`file_selector_android`](https://pub.dev/packages/file_selector_android) | 0.5.2+11 | BSD-3-Clause | Transitive |
| [`file_selector_ios`](https://pub.dev/packages/file_selector_ios) | 0.5.3+7 | BSD-3-Clause | Transitive |
| [`file_selector_linux`](https://pub.dev/packages/file_selector_linux) | 0.9.4+1 | BSD-3-Clause | Transitive |
| [`file_selector_macos`](https://pub.dev/packages/file_selector_macos) | 0.9.5+2 | BSD-3-Clause | Transitive |
| [`file_selector_platform_interface`](https://pub.dev/packages/file_selector_platform_interface) | 2.7.0 | BSD-3-Clause | Transitive |
| [`file_selector_web`](https://pub.dev/packages/file_selector_web) | 0.9.5 | BSD-3-Clause | Transitive |
| [`file_selector_windows`](https://pub.dev/packages/file_selector_windows) | 0.9.3+6 | BSD-3-Clause | Transitive |
| [`fixnum`](https://pub.dev/packages/fixnum) | 1.1.1 | BSD-3-Clause | Transitive |
| [`highlight`](https://pub.dev/packages/highlight) | 0.7.0 | MIT | Runtime |
| [`hooks`](https://pub.dev/packages/hooks) | 2.2.0 | BSD-3-Clause | Transitive |
| [`http_parser`](https://pub.dev/packages/http_parser) | 4.1.2 | BSD-3-Clause | Transitive |
| [`image`](https://pub.dev/packages/image) | 4.12.0 | MIT | Transitive |
| [`intl`](https://pub.dev/packages/intl) | 0.20.3 | BSD-3-Clause | Transitive |
| [`jni`](https://pub.dev/packages/jni) | 1.1.1 | BSD-3-Clause | Transitive |
| [`jni_flutter`](https://pub.dev/packages/jni_flutter) | 1.0.4+1 | BSD-3-Clause | Transitive |
| [`jni_util`](https://pub.dev/packages/jni_util) | 1.0.0 | BSD-3-Clause | Transitive |
| [`json_annotation`](https://pub.dev/packages/json_annotation) | 4.12.0 | BSD-3-Clause | Transitive |
| [`leak_tracker`](https://pub.dev/packages/leak_tracker) | 11.0.2 | BSD-3-Clause | Transitive |
| [`leak_tracker_flutter_testing`](https://pub.dev/packages/leak_tracker_flutter_testing) | 3.0.10 | BSD-3-Clause | Transitive |
| [`leak_tracker_testing`](https://pub.dev/packages/leak_tracker_testing) | 3.0.2 | BSD-3-Clause | Transitive |
| [`lints`](https://pub.dev/packages/lints) | 6.1.0 | BSD-3-Clause | Transitive |
| [`listen`](https://pub.dev/packages/listen) | 1.0.1 | BSD-3-Clause | Transitive |
| [`logging`](https://pub.dev/packages/logging) | 1.3.0 | BSD-3-Clause | Transitive |
| [`lottie`](https://pub.dev/packages/lottie) | 3.8.2 | MIT | Runtime |
| [`matcher`](https://pub.dev/packages/matcher) | 0.12.20 | BSD-3-Clause | Transitive |
| [`material_color_utilities`](https://pub.dev/packages/material_color_utilities) | 0.13.0 | Apache-2.0 | Transitive |
| [`material_ui`](https://pub.dev/packages/material_ui) | 1.14.0 | BSD-3-Clause | Runtime |
| [`meta`](https://pub.dev/packages/meta) | 1.19.0 | BSD-3-Clause | Transitive |
| [`mime`](https://pub.dev/packages/mime) | 2.1.0 | BSD-3-Clause | Transitive |
| [`objective_c`](https://pub.dev/packages/objective_c) | 9.6.2 | BSD-3-Clause | Transitive |
| [`package_config`](https://pub.dev/packages/package_config) | 3.0.0 | BSD-3-Clause | Transitive |
| [`package_info_plus`](https://pub.dev/packages/package_info_plus) | 10.2.2 | BSD-3-Clause | Transitive |
| [`package_info_plus_platform_interface`](https://pub.dev/packages/package_info_plus_platform_interface) | 4.1.0 | BSD-3-Clause | Transitive |
| [`path`](https://pub.dev/packages/path) | 1.9.1 | BSD-3-Clause | Runtime |
| [`path_parsing`](https://pub.dev/packages/path_parsing) | 1.1.0 | MIT | Transitive |
| [`path_provider_android`](https://pub.dev/packages/path_provider_android) | 2.3.1 | BSD-3-Clause | Transitive |
| [`path_provider_foundation`](https://pub.dev/packages/path_provider_foundation) | 2.6.0 | BSD-3-Clause | Transitive |
| [`path_provider_linux`](https://pub.dev/packages/path_provider_linux) | 2.2.2 | BSD-3-Clause | Transitive |
| [`path_provider_windows`](https://pub.dev/packages/path_provider_windows) | 2.3.0 | BSD-3-Clause | Transitive |
| [`petitparser`](https://pub.dev/packages/petitparser) | 7.1.0 | MIT | Transitive |
| [`platform`](https://pub.dev/packages/platform) | 3.2.0 | BSD-3-Clause | Transitive |
| [`posix`](https://pub.dev/packages/posix) | 6.5.4 | MIT | Transitive |
| [`process`](https://pub.dev/packages/process) | 5.0.6 | BSD-3-Clause | Transitive |
| [`pub_semver`](https://pub.dev/packages/pub_semver) | 2.2.1 | BSD-3-Clause | Transitive |
| [`record_use`](https://pub.dev/packages/record_use) | 1.1.1 | BSD-3-Clause | Transitive |
| [`share_plus_platform_interface`](https://pub.dev/packages/share_plus_platform_interface) | 7.2.0 | BSD-3-Clause | Transitive |
| [`shared_preferences_foundation`](https://pub.dev/packages/shared_preferences_foundation) | 2.6.1 | BSD-3-Clause | Transitive |
| [`shared_preferences_linux`](https://pub.dev/packages/shared_preferences_linux) | 2.4.1 | BSD-3-Clause | Transitive |
| [`shared_preferences_platform_interface`](https://pub.dev/packages/shared_preferences_platform_interface) | 2.4.2 | BSD-3-Clause | Transitive |
| [`shared_preferences_web`](https://pub.dev/packages/shared_preferences_web) | 2.4.3 | BSD-3-Clause | Transitive |
| [`shared_preferences_windows`](https://pub.dev/packages/shared_preferences_windows) | 2.4.1 | BSD-3-Clause | Transitive |
| [`source_span`](https://pub.dev/packages/source_span) | 1.10.2 | BSD-3-Clause | Transitive |
| [`stack_trace`](https://pub.dev/packages/stack_trace) | 1.12.2 | BSD-3-Clause | Transitive |
| [`stream_channel`](https://pub.dev/packages/stream_channel) | 2.1.4 | BSD-3-Clause | Transitive |
| [`string_scanner`](https://pub.dev/packages/string_scanner) | 1.4.1 | BSD-3-Clause | Transitive |
| [`sync_http`](https://pub.dev/packages/sync_http) | 0.3.1 | BSD-3-Clause | Transitive |
| [`term_glyph`](https://pub.dev/packages/term_glyph) | 1.2.2 | BSD-3-Clause | Transitive |
| [`test_api`](https://pub.dev/packages/test_api) | 0.7.14 | BSD-3-Clause | Transitive |
| [`typed_data`](https://pub.dev/packages/typed_data) | 1.4.0 | BSD-3-Clause | Transitive |
| [`url_launcher_android`](https://pub.dev/packages/url_launcher_android) | 6.3.33 | BSD-3-Clause | Transitive |
| [`url_launcher_ios`](https://pub.dev/packages/url_launcher_ios) | 6.4.2 | BSD-3-Clause | Transitive |
| [`url_launcher_linux`](https://pub.dev/packages/url_launcher_linux) | 3.2.3 | BSD-3-Clause | Transitive |
| [`url_launcher_macos`](https://pub.dev/packages/url_launcher_macos) | 3.2.6 | BSD-3-Clause | Transitive |
| [`url_launcher_platform_interface`](https://pub.dev/packages/url_launcher_platform_interface) | 2.3.2 | BSD-3-Clause | Transitive |
| [`url_launcher_web`](https://pub.dev/packages/url_launcher_web) | 2.4.3 | BSD-3-Clause | Transitive |
| [`url_launcher_windows`](https://pub.dev/packages/url_launcher_windows) | 3.1.6 | BSD-3-Clause | Transitive |
| [`uuid`](https://pub.dev/packages/uuid) | 4.6.0 | MIT | Transitive |
| [`vector_graphics`](https://pub.dev/packages/vector_graphics) | 1.2.4 | BSD-3-Clause | Transitive |
| [`vector_graphics_codec`](https://pub.dev/packages/vector_graphics_codec) | 1.1.13 | BSD-3-Clause | Transitive |
| [`vector_graphics_compiler`](https://pub.dev/packages/vector_graphics_compiler) | 1.3.3 | BSD-3-Clause | Transitive |
| [`vector_math`](https://pub.dev/packages/vector_math) | 2.4.4 | BSD-3-Clause | Transitive |
| [`vm_service`](https://pub.dev/packages/vm_service) | 15.4.0 | BSD-3-Clause | Transitive |
| [`wakelock_plus_platform_interface`](https://pub.dev/packages/wakelock_plus_platform_interface) | 1.7.0 | BSD-3-Clause | Transitive |
| [`web`](https://pub.dev/packages/web) | 1.1.2 | BSD-3-Clause | Transitive |
| [`webdriver`](https://pub.dev/packages/webdriver) | 3.2.0 | Apache-2.0 | Transitive |
| [`webview_content_kit`](https://pub.dev/packages/webview_content_kit) | 1.0.0 | MIT | Runtime |
| [`webview_flutter`](https://pub.dev/packages/webview_flutter) | 4.14.1 | BSD-3-Clause | Runtime |
| [`webview_flutter_android`](https://pub.dev/packages/webview_flutter_android) | 4.14.1 | BSD-3-Clause | Transitive |
| [`webview_flutter_platform_interface`](https://pub.dev/packages/webview_flutter_platform_interface) | 2.15.1 | BSD-3-Clause | Transitive |
| [`webview_flutter_wkwebview`](https://pub.dev/packages/webview_flutter_wkwebview) | 3.27.2 | BSD-3-Clause | Transitive |
| [`win32`](https://pub.dev/packages/win32) | 6.4.0 | BSD-3-Clause | Transitive |
| [`xdg_directories`](https://pub.dev/packages/xdg_directories) | 1.1.0 | BSD-3-Clause | Transitive |
| [`xml`](https://pub.dev/packages/xml) | 7.0.1 | MIT | Transitive |
| [`yaml`](https://pub.dev/packages/yaml) | 3.1.4 | MIT | Transitive |

### License distribution

- BSD-3-Clause: 106 (mostly official Flutter plugins and the `package:test` ecosystem)
- MIT: 20
- Apache-2.0: 5 (including `clock`, `fake_async`, `material_color_utilities`, `cryptography`)
- MPL-2.0: 1 (`dbus`, a desktop plugin dependency)

All of these licenses allow commercial use, modification and redistribution.
MIT / BSD / Apache-2.0 require retaining the copyright notice and license text,
while MPL-2.0 requires modified MPL files to stay under MPL (this project does
not modify them).

## 4. Viewing full licenses in the app

"Settings → About PullRead → Open-source licenses" uses Flutter's
`LicenseRegistry`:

- During a Flutter build, each pub package's `LICENSE` is collected into the
  `NOTICES` asset automatically;
- `lib/main.dart` additionally registers libgit2, libssh2, JetBrains Mono and
  the licenses of the frontend runtime bundled offline under `assets/reader/`
  (`markdown-reader-kit` and its bundled markdown-it / DOMPurify / KaTeX /
  highlight.js / Mermaid and transitive dependencies) and the document viewer
  runtime (pdf.js, JSZip, docx-preview, SheetJS xlsx and their fonts/CMaps), so
  full texts for native components, fonts and web-reader dependencies are
  available in the app.
  `webview_content_kit` is a hosted pub dependency, so Flutter collects its MIT
  license into `NOTICES` automatically.

## 5. Maintenance

```bash
flutter pub get
flutter pub deps --style=compact   # inspect the dependency tree
```

After upgrading dependencies:

1. Regenerate the table in section 3 (versions and licenses may change).
2. If native binaries, fonts or static assets are added, extend section 2 and the
   in-app registration; when upgrading frontend libraries under `assets/reader/`,
   update the version numbers, LICENSES texts and `main.dart` registrations.
3. If a copyleft dependency (GPL/LGPL/MPL) is introduced, evaluate the
   distribution approach before merging.
