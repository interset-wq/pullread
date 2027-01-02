# Contributing to PullRead

Thanks for your interest in PullRead! Bug reports, documentation fixes,
translations and code contributions are all welcome.

Please read this guide before opening an issue or pull request. By
participating in this project you agree to follow the
[Code of Conduct](CODE_OF_CONDUCT.md).

## Project scope

PullRead is an offline-first mobile reader for Git note repositories:

- **In scope**: cloning and pulling repositories, Markdown/GFM/raw HTML,
  Jupyter notebooks, source-code viewing, local folder mirrors, full-text
  search, annotations, reading progress, ebook/Pages mode and docsify-style
  book sites.
- **Out of scope**: issue/PR management, multi-factor authentication and
  social/account workflows. PullRead deliberately stays focused on reading
  repository content.

See [`PLAN.md`](PLAN.md) for the active roadmap and
[`AGENTS.md`](AGENTS.md) for the engineering contract. Keep changes aligned
with both.

## Reporting bugs and requesting features

- Search existing issues before opening a new one.
- Use the issue templates and include the app version, platform/device,
  reproduction steps and expected vs. actual behaviour.
- Include logs or a diagnostic export when relevant, but remove repository
  URLs, tokens, personal file paths and other private data first.
- Never report security vulnerabilities in a public issue. Follow
  [`SECURITY.md`](SECURITY.md) instead.

## Development setup

Requirements:

- Flutter 3.47+ with Dart 3 (CI uses Flutter 3.47.4)
- Android SDK / Xcode depending on the platform you build for
- Git

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get
```

### Local checks

Run these before opening a pull request:

```bash
dart format <changed Dart files>       # format only the files you touched
dart run tool/check_file_sizes.dart    # 1500-line limit per Dart source file
flutter analyze --fatal-infos
flutter test
```

Do not run `dart format lib test` or format unrelated files; it creates noisy
diffs.

### Android builds

Build only the target you need, and never build multiple ABIs or a fat APK
locally. For example:

```bash
flutter build apk --release --target-platform android-arm64
```

Never run several Gradle/Flutter builds concurrently — it exhausts memory.
Release CI builds the universal APK sequentially after the arm64-only APK.
The arm64 APK uses the main package `com.intersetwq.pullread`; the universal
APK (`app-universal-release.apk`) uses `com.intersetwq.pullread.universal` via
`PULLREAD_UNIVERSAL_APK=true`. Both assets share the same `versionCode` from
the `pubspec.yaml` build number (do not use `--split-per-abi` for arm64).

## Coding guidelines

- **Commits**: English [Conventional Commits](https://www.conventionalcommits.org/)
  (`feat`, `fix`, `docs`, `chore`, `test`, …), atomic and focused.
- **Documentation**: repository documentation is written in English.
  `README.zh-CN.md` must stay in sync with `README.md`; detailed feature and
  architecture references live in `docs/`. Update the relevant docs in the same
  change when behaviour or setup changes.
- **Interface language**: English is the default locale; Simplified Chinese
  is selectable in Settings. Add every user-facing string to both the English
  and Simplified Chinese tables in `lib/src/i18n/` and access it through
  `AppStrings` / `context.s(...)`. Do not add hardcoded display text. When you
  touch an existing screen, migrate its remaining hardcoded strings rather
  than adding more.
- **Rendering**: the bundled offline WebView frontend in `assets/reader/` is
  the only Markdown renderer. Do not add native Flutter Markdown rendering
  paths or legacy engine preferences.
- **File size**: no Dart source file may exceed 1500 lines. Split files before
  growing past the limit; existing oversized files must shrink when touched.
- **Licenses**: when `pubspec.lock` or `assets/reader/vendor/` changes, update
  [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). Register new bundled
  binaries, fonts or JavaScript in `lib/main.dart`'s `LicenseRegistry`.
  Copyleft additions (GPL/LGPL/MPL) require a distribution review before merge.
- **Temporary files**: keep scratch files in `temp/` (git-ignored), not in the
  repository root or tracked directories.
- **Releases**: maintainers use strict semantic versions with an English
  `CHANGELOG.md` section `## vX.Y.Z (YYYY-MM-DD)`; do not publish prereleases.

## Pull requests

1. Fork the repository and create a topic branch.
2. Keep each pull request focused on one problem. Add or update tests and
   fixtures for behaviour changes.
3. Run the local checks above and describe what you tested in the pull
   request template.
4. Update `CHANGELOG.md` if the change is user-facing and targets an upcoming
   release, and update `README.md` / `README.zh-CN.md` or `PLAN.md` when
   relevant.
5. Link related issues and call out platform-specific behaviour or
   dependencies.

Maintainers may ask for changes before merging. Please be responsive and keep
discussion constructive.

## Licensing of contributions

PullRead is licensed under the [MIT License](LICENSE). By submitting a pull
request or other contribution, you agree that your contribution is provided
under the same license and that you have the right to submit it.
