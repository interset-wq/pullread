# Security Policy

## Supported versions

Security fixes are provided for the latest released version and the `main`
branch. Please upgrade to the newest release before reporting an issue.

## Reporting a vulnerability

**Do not open a public issue for security vulnerabilities.**

Report privately through either channel:

- Preferred: [GitHub private vulnerability reporting](https://github.com/interset-wq/pullread/security/advisories/new)
- Email: **intersetwq@qq.com**

Please include:

- the affected version and platform (Android / iOS / iPadOS),
- a description of the vulnerability and its potential impact,
- steps to reproduce or a proof of concept, and
- any suggested mitigation.

Remove repository URLs, access tokens, personal file paths and other sensitive
data from logs or attachments before sending them.

We aim to acknowledge reports within a few days and will coordinate disclosure
with you. Please give us a reasonable opportunity to investigate and release a
fix before publishing details.

## Scope

This policy covers PullRead's application code, the bundled offline web reader
under `assets/reader/` and the release workflows in this repository.

The following are generally out of scope:

- vulnerabilities in third-party dependencies (report them upstream to the
  relevant project; we will update dependencies when fixes are available),
- content or security issues in repositories that users clone or mirror,
- social engineering or attacks that require physical access to an unlocked
  device.

## Security model notes

- PullRead has no account system and does not upload repository content in the
  background.
- The optional AI reading assistant is disabled by default. It uses the user's
  own OpenAI-compatible endpoint and API key; invoking Explain, Summarize, code
  explanation or Lumi sends only the text needed for that explicit request to
  the configured provider. There is no repository-wide indexing, embeddings or
  cloud sync. Lumi conversation history is stored only on-device in app-private
  storage, bounded in size and excluded from `.meta/`, backups, exports and
  diagnostics. AI tools that write metadata, edit authorized local-folder notes
  or read the redacted diagnostics log are off by default, re-checked before
  each call and never modify repository files or `.git`. The API key lives in
  platform secure storage, AI settings use dedicated preference keys, and both
  are excluded from `.meta/`, backups and diagnostics. HTTPS is required unless
  the user explicitly opts into plain HTTP for a localhost/LAN endpoint.
- Cloned repositories, local mirrors, settings and `.meta/` metadata stay on
  the device; backup archives include `.meta/` and allowlisted settings, not
  repository content, credentials or local-folder authorisation.
- Credentials (HTTPS tokens, SSH private keys/passphrases, trusted host-key
  pins) and AI keys are stored in platform secure storage, kept out of
  repository files, `.meta/`, backups and exported diagnostics, and redacted
  before logging.
- Bundled reader and document-viewer assets load locally with no CDN.
  Repository content is rendered in an offline WebView and sanitised with
  DOMPurify; repository files and cached images are served through a loopback
  HTTP server bound to the device with a random access token. Document previews
  use a tokenised single-file `/doc/` mount with a strict CSP, and standalone
  HTML/SVG previews keep JavaScript disabled until the user explicitly enables
  it for the current file.
