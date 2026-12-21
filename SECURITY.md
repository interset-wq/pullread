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

- PullRead has no account system and does not upload repository content.
- Cloned repositories, local mirrors, settings and `.meta/` metadata stay on
  the device; backup archives include `.meta/` and allowlisted settings, not
  repository content or local-folder authorisation.
- Repository content is rendered in an offline WebView and sanitised with
  DOMPurify. Repository files and cached images are served through a loopback
  HTTP server bound to the device with a random access token.
