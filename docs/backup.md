# Cross-device backup workflow

PullRead keeps reading metadata in each source root's `.meta/` folder. A backup
is a portable `.zip` file containing those records and an allowlist of app
settings, so you can move reading progress and personal data between devices
without a PullRead account or cloud service.

## Move to a new device

1. **Export on the old device.** Open **Settings → Storage & Data → Backup &
   restore → Export backup**. PullRead writes a `pullread-backup-*.zip` file and
   opens the system share sheet so you can save it to cloud storage, Files, or
   send it to another device. The export entry shows the time of the latest
   manual or weekly automatic backup.
2. **Prepare the new device.** Install PullRead and optionally clone or mirror
   your repositories. Use the same repository or local folder names to match
   existing metadata; cloning after importing also works because cloning only
   updates transport fields in the repository's metadata record.
3. **Import on the new device.** Open **Settings → Storage & Data → Backup &
   restore → Import backup**, pick the `.zip`, and confirm. PullRead validates
   the archive, writes a safety snapshot of the new device's current metadata
   to `backups/safety/`, and then merges records.
4. **Check the result.** The confirmation reports how many metadata files and
   settings were restored. Records with the same source name are overwritten by
   the backup; other local records are kept. The imported record's recent
   changes, sync errors, and reading positions become available immediately.

The same steps are available in-app from **Move to another device** in the
backup section.

## What is included

- Reading progress, read-aloud positions, bookmarks, annotations, favorites,
  collections, reading queue, recent-reading history, update markers, and
  review state.
- Search history, saved searches, tag overrides, book metadata and indexes, and
  other `.meta/` files under `repos/.meta/` and `local/.meta/`.
- Allowlisted settings such as theme, typography, language, sync schedule,
  background sync, chapter paging, Bookshelf tab visibility and text
  preferences.

## What is not included

- Repository contents, Git history, or terminal clone configuration.
- Local-folder authorizations and pending write-back queues: re-authorize each
  local folder on the new device.
- Git credentials, tokens, SSH private keys and trusted SSH host key pins (stored in the platform secure store).
- AI assistant configuration, endpoint/model preferences, the AI API key and
  Lumi conversation history (which stays on the original device).
- The remote image cache and local automatic backup history.

## Safety and limits

- Import rejects symlinks, unsafe paths, duplicate entries, oversized archives
  (over 64 MB uncompressed or compressed), and unsupported archive versions.
- Settings are restored only for known allowlisted keys and valid value types;
  unknown or malformed settings are skipped.
- Each import creates up to three rotating `safety-*.zip` snapshots, and manual
  exports keep the latest two in `backups/export/`.
- Weekly local auto-backup keeps the latest five snapshots under
  `backups/local/` on the device where it is enabled; it is a local backup, not
  a cloud sync service.
