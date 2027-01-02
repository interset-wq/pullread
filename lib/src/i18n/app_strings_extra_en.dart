part of 'app_strings.dart';

const _enValuesExtra = <String, String>{
  'settings.search.section.language': 'Interface',
  'sync.error.invalidRepoName':
      'Invalid repository name; clone cancelled (no local files were deleted)',
  'sync.error.cloneInterrupted': 'Clone failed: connection interrupted',
  'sync.error.cloneTimeout':
      'Clone timed out (10 minutes without progress): the network may be slow '
      'or the repository too large; check your connection and try again',
  'sync.error.cloneFailed': 'Clone failed: {error}',
  'sync.error.empty': 'Sync failed: unknown error, please try again',
  'sync.error.repoEmpty':
      'Repository is empty: the remote has no commits yet, so there is '
      'nothing to read',
  'sync.error.noSpace':
      'Not enough device storage to sync; free up space and try again',
  'sync.error.unsupportedUrl':
      'Unsupported repository URL: use https://, http:// or SSH '
      '(git@host:owner/repo.git) repository addresses; save credentials in '
      'Settings for private repositories',
  'sync.error.authWithCredential':
      'Could not access repository: authentication failed or permission '
      'denied. Check that the saved Token is valid and not expired, or update '
      'it in Settings → Repositories & Sync',
  'sync.error.auth':
      'Could not access repository: this repository may require sign-in or you '
      'may not have permission. Save a Token in Settings → Repositories & Sync '
      '→ Add credential, or check that it is valid',
  'sync.error.notFoundWithCredential':
      'Remote repository not found or access denied: check the repository URL, '
      'Token permissions and whether the Token’s account can access this '
      'repository',
  'sync.error.notFound':
      'Remote repository not found or is private: check the repository URL; '
      'for private repositories, save a Token in Settings → Repositories & '
      'Sync → Add credential',
  'sync.error.readRefs':
      'Could not read remote references: check the repository URL; private '
      'repositories require a valid Token saved in Settings',
  'sync.error.network':
      'Network connection failed: check your network, DNS or proxy settings '
      'and try again',
  'sync.error.openLocal':
      'Could not open local repository: the path does not exist or is not a '
      'valid Git repository; add it again',
  'sync.error.emptyUrl': 'Repository URL cannot be empty',
  'sync.error.remoteBranchesTimeout':
      'Timed out reading remote branches; check your network and try again',
  'sync.error.remoteBranchesFailed':
      'Could not read remote branches: {message}',
  'sync.error.localBranchesTimeout':
      'Timed out reading local branches; try again later',
  'sync.error.invalidBranch': 'Invalid branch name',
  'sync.error.switchTimeout': 'Timed out switching branch; try again later',
  'sync.error.switchFailed': 'Could not switch branch: {message}',
  'sync.error.branchNoRemote':
      'No remote reference for branch “{branch}” locally; sync once before '
      'switching',
  'sync.error.refuseClean':
      'Refusing to clean a non-repository directory: {path}',
  'sync.error.localExists': 'Local directory already exists: {path}',
  'sync.error.cleanFailed':
      'Could not clean up the incomplete clone directory: {path}',
  'sync.error.checkTimeout':
      'Timed out checking for remote updates (5 minutes without progress); '
      'check your network and try again',
  'sync.error.pullInterrupted': 'Pull failed: connection interrupted',
  'sync.error.pullTimeout':
      'Pull timed out (10 minutes without progress): the network may be slow '
      'or the repository too large; try again later',
  'sync.error.diverged':
      'Local and remote histories have diverged and cannot fast-forward; '
      'resolve them manually on a computer',
  'sync.error.refuseDelete':
      'Refusing to delete a path outside the repositories root: {path}',
  'sync.error.deleteFailed': 'Delete failed: {error}',

  'localNote.error.filenameInvalid': 'Invalid file name',
  'localNote.error.alreadyExists': 'A note with the same name already exists',
  'localNote.error.sourceAlreadyExists':
      'The original folder already has a note with the same name',
  'localNote.error.createFailed': 'Could not create note: {error}',
  'localNote.error.noFolderSavedToMirror':
      'Local folder authorization not found; saved to the local mirror',
  'localNote.error.writeSourceFailed': 'Could not write to the original folder',
  'localNote.error.renameSameDirOnly':
      'Notes can only be renamed within the same folder',
  'localNote.error.noFolderReadd':
      'Local folder authorization not found; add the folder again',
  'localNote.error.sourceMissing': 'The original note does not exist',
  'localNote.error.mirrorRenameFailed':
      'Could not rename the mirror copy: {error}',
  'localNote.error.sourceRenameFailed':
      'Could not rename the original-folder note (permission denied or target '
      'already exists)',

  'backup.error.empty': 'Backup file is empty',
  'backup.error.tooLarge':
      'Backup file is too large (over 64 MB); import refused',
  'backup.error.exportFailed': 'Could not export backup: {error}',
  'backup.error.importFailed': 'Import failed: {error}',
  'backup.error.unusable': 'Import failed: backup file is unusable',
  'backup.error.applySettingsFailed': 'Could not apply settings: {error}',
  'backup.error.metaTooLarge':
      'Metadata content is too large (over 64 MB); cannot create a backup',
  'backup.error.readMetaFailed': 'Could not read metadata directory: {error}',
  'backup.error.invalidZip': 'Backup is not a valid ZIP file or is corrupted',
  'backup.error.tooManyEntries':
      'Backup contains too many entries; import refused',
  'backup.error.symlinkEntry': 'Backup contains symbolic links; import refused',
  'backup.error.invalidPath': 'Backup contains an invalid path; import refused',
  'backup.error.duplicateEntry':
      'Backup contains duplicate entries; import refused',
  'backup.error.unsupportedType':
      'Backup contains unsupported file types; import refused',
  'backup.error.entryTooLarge':
      'A file inside the backup is too large; import refused',
  'backup.error.unpackedTooLarge':
      'Backup content exceeds 64 MB after extraction; import refused',
  'backup.error.invalidMetaPath':
      'Backup contains an invalid metadata path; import refused',
  'backup.error.extractFailed': 'Could not extract backup; import refused',
  'backup.error.missingManifest':
      'Backup is missing manifest.json or settings.json',
  'backup.error.notBackup': 'Not a PullRead backup file',
  'backup.error.invalidVersion': 'Backup file version is invalid',
  'backup.error.newerVersion':
      'Backup comes from a newer PullRead version; upgrade PullRead first',
  'backup.error.countMismatch':
      'Backup metadata count does not match; the file may be incomplete or '
      'modified',
  'backup.error.invalidSettings': 'Backup settings file format is invalid',
  'backup.error.invalidJson': '{name} is not valid JSON',
  'backup.error.targetConflict': 'Target metadata path conflict: {path}',
  'backup.error.duplicateTarget':
      'Backup contains duplicate target path: {path}',
  'backup.error.targetSymlink':
      'Target metadata path contains a symbolic link; import aborted: {path}',
  'backup.error.targetDirSymlink':
      'Target metadata directory is a symbolic link: {path}',

  'platform.other': 'Other',

  'alerts.note': 'Note',
  'alerts.tip': 'Tip',
  'alerts.important': 'Important',
  'alerts.warning': 'Warning',
  'alerts.caution': 'Caution',

  'books.homeTitle': 'Home',
  'books.untitled': 'Book list',
  'books.noReadablePages': 'Book list has no readable pages',

  'ipynb.parseFailed': 'Could not parse .ipynb JSON: {message}',
  'ipynb.invalidStructure': 'Invalid .ipynb structure: missing cells',
  'ipynb.unsupportedOutputType': '*[Unsupported output type: {type}]*',
  'ipynb.htmlUnsupported': '*[HTML output is not supported yet]*',
  'ipynb.unsupportedOutput': '*[Unsupported output: {types}]*',
  'ipynb.listSeparator': ', ',
  'ipynb.imageAlt': 'notebook output image',

  'share.file': 'Share file',
  'share.missing': 'File no longer exists.',
  'share.failed': 'Could not share file: {error}',
  'loose.unsupported': 'Only Markdown, plain text, Jupyter notebook and HTML files can be opened',
  'loose.tooLarge': 'The file is too large to keep locally (limit {size})',
  'loose.multipleFiles': 'Open one shared file at a time',
  'loose.missing': 'The shared file no longer exists.',
  'loose.readFailed': 'Could not read the shared file: {message}',
  'loose.folderTitle': 'Opened files',
  'loose.folderCount': '{count} saved · tap to view',
  'loose.folderEmpty':
      'No files yet · files opened from other apps are saved here',
  'loose.clearFiles': 'Clear opened files',
  'loose.clearTitle': 'Clear opened files?',
  'loose.clearBody': 'Remove all {count} files saved from other apps? The original files are not affected.',
  'loose.cleared': 'Removed {count} opened files',
  'home.menuCollections': 'Collections',
  'reader.addToCollection': 'Add to collection',
  'collections.title': 'Collections',
  'collections.titleCount': 'Collections ({count})',
  'collections.emptyTitle': 'No collections yet',
  'collections.emptyHint':
      'Add notes to a collection from the reader menu to see them here.',
  'collections.removeItem': 'Remove from collection',
  'collections.removed': 'Removed from collection',
  'collections.fileMissing':
      'File no longer exists; remove it from the collection',
  'collections.pickerTitle': 'Add to collection',
  'collections.pickerHint': 'Tap a collection to add or remove this note.',
  'collections.newHint': 'New collection name',
  'collections.create': 'Create collection',
  'collections.nameRequired': 'Enter a collection name',
  'collections.failed': 'Could not create collection',
  'collections.added': 'Added to “{name}”',
  'collections.removal': 'Removed from “{name}”',

  'updates.searchHint': 'Search changed files',
  'updates.clearSearch': 'Clear search',
  'updates.filterAll': 'All',
  'updates.filterAdded': 'Added',
  'updates.filterUpdated': 'Modified',
  'updates.filterDeleted': 'Deleted',
  'updates.markRead': 'Mark as read',
  'updates.markedRead': 'Marked as read',
  'updates.noMatchesTitle': 'No matching updates',
  'updates.noMatchesHint': 'Try another search or change the filter.',
  'updates.clearFilters': 'Clear filters',

  'home.syncConflictHint': 'Sync paused: remote history diverged',
  'home.syncFailedHint': 'Last sync failed · tap to review',

  'repo.syncConflictTitle': 'Sync paused: histories diverged',
  'repo.syncFailedTitle': 'Last sync failed',
  'repo.syncRetry': 'Retry sync',
  'repo.syncReclone': 'Re-clone repository',
  'repo.syncDismiss': 'Dismiss',

  'settings.repo.syncFrequency.title': 'Sync schedule',
  'settings.repo.syncFrequency.subtitle':
      'When to check for updates again after startup',
  'settings.repo.syncFrequency.help':
      'PullRead syncs once at startup, then repeats on this cadence when you '
      'return to the app after the interval has passed. Failed or diverged '
      'syncs stay visible on the repository card and page.',
  'settings.repo.syncFrequency.launch': 'On launch only',
  'settings.repo.syncFrequency.15m': 'Every 15 minutes',
  'settings.repo.syncFrequency.hourly': 'Hourly',
  'settings.repo.syncFrequency.6h': 'Every 6 hours',
  'settings.repo.syncFrequency.daily': 'Daily',

  'settings.search.entry.backupGuide': 'Move to another device',
  'settings.data.backupGuideTitle': 'Move to another device',
  'settings.data.backupGuideSubtitle':
      'How to export, share and restore reading data on a new phone or tablet',
  'settings.data.backupGuideStep1':
      '1. On the old device, choose Export backup and save or share the .zip '
      'file to cloud storage or Files.',
  'settings.data.backupGuideStep2':
      '2. On the new device, install PullRead and optionally clone or mirror '
      'your repositories with the same folder names.',
  'settings.data.backupGuideStep3':
      '3. Choose Import backup on the new device and pick the .zip file. A '
      'safety snapshot of existing data is created first.',
  'settings.data.backupGuideStep4':
      '4. Records with the same source name are replaced by the backup; other '
      'local records stay. The confirmation lists restored files and settings.',
  'settings.data.backupGuideIncluded':
      'Included: reading progress, read-aloud positions, bookmarks, '
      'annotations, favorites, collections, reading queue, recent and search '
      'history, saved searches, metadata indexes and allowlisted settings.',
  'settings.data.backupGuideExcluded':
      'Not included: repository files, local folder authorization, Git '
      'credentials and the image cache. Clone repositories and re-authorize '
      'local folders separately.',
  'settings.data.exportSubtitleLast': 'Last backup {time} · share a .zip',

  'pdf.exporting': 'Exporting PDF…',
  'pdf.exportingTitle': 'Exporting {title}',
  'pdf.started':
      'Background PDF export started for “{title}”; progress is shown in '
      'notifications',
  'pdf.busy':
      'A PDF export is already running; wait for it to finish or cancel it '
      'first',
  'pdf.empty': 'No readable content to export',
  'pdf.failed': 'Could not export PDF: {error}',
  'pdf.cancelled': 'PDF export cancelled',
  'pdf.cancelling': 'Cancelling…',
  'pdf.preparing': 'Preparing document…',
  'pdf.renderingNote': 'Rendering note…',
  'pdf.preparingChapters': 'Preparing {total} chapters…',
  'pdf.renderingChapters': 'Rendering chapter {done} / {total}',
  'pdf.printing': 'Writing PDF pages…',
  'pdf.notificationChannel': 'PDF export progress',
  'pdf.notificationDoneTitle': 'PDF ready: {title}',
  'pdf.notificationDoneText': 'Tap to open PullRead and share',
  'pdf.notificationFailedTitle': 'PDF export failed: {title}',
  'pdf.notificationFailedText': 'Open PullRead to try again',
  'pdf.shareFailed': 'PDF exported, but the share sheet could not open',
  'pdf.pullreadGeneratedBy': 'Generated with PullRead',
  'pdf.pullreadProject': 'github.com/interset-wq/pullread',
  'pdf.shareSubject': '{title} · PDF',
  'pdf.bookShareText': 'PDF book · {count} chapters',
  'pdf.noteShareText': 'Exported from PullRead',
  'books.exportPdf': 'Export as PDF',
  'books.exportPdfSubtitle':
      'Fixed A4 layout with math, diagrams and code blocks',
  'reader.exportPdf': 'Export as PDF',

  'reader.readAloud': 'Read aloud',
  'reader.readAloudPause': 'Pause reading',
  'reader.readAloudResume': 'Resume reading',
  'reader.readAloudStop': 'Stop reading',
  'reader.readAloudRestart': 'Restart from beginning',
  'reader.readAloudSpeed': 'Reading speed',
  'reader.readAloudSpeedValue': '{rate}×',
  'reader.readAloudProgress': '{index} / {total}',
  'reader.readAloudEmpty': 'No readable text in this document',
  'reader.readAloudFailed': 'Could not start reading aloud',
  'reader.readAloudFinished': 'Finished reading',
  'reader.readAloudPaused': 'Paused',
  'reader.readAloudNotificationTitle': 'Reading aloud · {title}',
  'reader.readAloudChannelName': 'Read aloud',

  'settings.search.entry.autoHideChrome': 'Auto-hide reader header',
  'settings.reading.autoHideChrome.title': 'Auto-hide reader header',
  'settings.reading.autoHideChrome.subtitle':
      'Hide the header and footer while scrolling; off keeps them visible',
  'settings.reading.autoHideChrome.help':
      'Scrolling down hides the header and footer, and scrolling up or tapping '
      'the reading surface restores them. Turn this off to keep the header '
      'always visible.',

  'sync.error.sshHostKeyChanged':
      'SSH host key verification failed for {host}: the server presented a '
      'different key ({fingerprint}). If the server was migrated or its key '
      'rotated, clear trusted SSH host keys in Settings → Repositories & Sync.',
  'sync.error.authWithSshKey':
      'Could not access repository: SSH authentication failed. Check that the '
      'private key is valid, its passphrase is correct, and the matching '
      'public key is added to the Git host with read access.',
  'sync.error.sshAuth':
      'Could not access repository: this SSH repository needs a saved key. '
      'Add an SSH key in Settings → Repositories & Sync → Add SSH key.',
  'sync.error.notFoundWithSshKey':
      'Remote repository not found or access denied: check the repository URL '
      'and whether this SSH key’s account can access the repository',
  'sync.error.notFoundSsh':
      'Remote repository not found or is private: check the repository URL; '
      'for private SSH repositories, add an SSH key in Settings → '
      'Repositories & Sync',
  'sync.error.readRefsSsh':
      'Could not read remote references: check the repository URL; private '
      'SSH repositories require a valid SSH key',

  'clone.urlHint':
      'owner/repo (HTTPS) · https://… · ssh://… · git@host:owner/repo.git',
  'clone.sshKeyRequired':
      'No saved SSH key for this address. Add one in Settings → Repositories & '
      'Sync → Add SSH key.',
  'clone.usingSshKey': 'Using saved SSH key: {user}@{host}',
  'clone.usingToken': 'Using saved credential: {user}@{host}',
  'clone.missingSshKey':
      'No saved SSH key for {host}. Add one in Settings → Repositories & Sync.',
  'clone.openSettings': 'Open settings',

  'settings.repo.credentials.addSsh': 'Add SSH key',
  'settings.repo.credentials.addSshTitle': 'Add or update SSH key',
  'settings.repo.credentials.platform': 'Platform',
  'settings.repo.credentials.sshBuiltIn': 'Will be saved as {user}@{host}',
  'settings.repo.credentials.sshBuiltInHelp':
      'Host, port and username are built in; just add your key.',
  'settings.repo.credentials.sshKey': 'SSH private key',
  'settings.repo.credentials.sshKeyHint':
      'OpenSSH format private key; the public key stays on the Git host',
  'settings.repo.credentials.sshPassphrase': 'Key passphrase (optional)',
  'settings.repo.credentials.importKeyFile': 'Import key file',
  'settings.repo.credentials.usernameHintSsh':
      'Usually git (GitHub, GitLab, Gitee, GitCode, AtomGit)',
  'settings.repo.credentials.sshRequired':
      'Host and SSH private key are required',
  'settings.repo.credentials.deleteBodySsh':
      'Delete the saved SSH key for {user} on {host}? Existing private '
      'repositories will need a new SSH key for future sync.',
  'settings.repo.credentials.sshKeyInvalid':
      'That does not look like a complete SSH private key',
  'settings.repo.credentials.sshKind': 'SSH key',
  'settings.repo.credentials.tokenKind': 'HTTPS token',
  'settings.repo.credentials.usedBy': 'Used by local repos: {repos}',
  'settings.repo.credentials.usedByNone': 'Not used by local repositories',
  'settings.repo.credentials.githubAlias':
      'Also applies to github.com and ssh.github.com:443',
  'settings.repo.credentials.sshHosts.title': 'Trusted SSH host keys',
  'settings.repo.credentials.sshHosts.help':
      'Server host keys are accepted on first connection and pinned. If a '
      'server key changes unexpectedly, sync fails until you delete the pin '
      'here.',
  'settings.repo.credentials.sshHosts.deleteTooltip': 'Forget host key',
  'settings.repo.credentials.sshHosts.deleteTitle': 'Forget SSH host key?',
  'settings.repo.credentials.sshHosts.deleteBody':
      'Forget the pinned key for {host}? The next connection will trust the '
      'server key again.',
  'settings.repo.credentials.sshHosts.deleted':
      'Forgot SSH host key for {host}',

  'ssh.generate': 'Generate key',
  'ssh.publicKey': 'Public key (add it to your Git host)',
  'ssh.copyPublicKey': 'Copy public key',
  'ssh.publicKeyCopied': 'Public key copied to clipboard',
  'ssh.generated': 'New ed25519 key generated',
  'ssh.generateFailed': 'Could not generate SSH key',

  'about.updateTitle': 'Check for updates',
  'about.updateSubtitle': 'Check GitHub Releases for a newer version',
  'about.updateChecking': 'Checking for updates…',
  'update.title': 'Update available',
  'update.versionLine': 'v{version} is available. You are on v{current}.',
  'update.notesTitle': "What's new",
  'update.later': 'Later',
  'update.download': 'Download update',
  'update.downloading': 'Downloading…',
  'update.downloadingPercent': 'Downloading… {percent}%',
  'update.install': 'Install update',
  'update.openSettings': 'Open settings',
  'update.permissionHint':
      'Allow “Install unknown apps” for PullRead in system settings, then '
      'return here to continue.',
  'update.openRelease': 'Open download page',
  'update.releaseHint':
      'The release page opens in your browser to download the latest build.',
  'update.downloadHint':
      'Downloads automatically pick the fastest working channel with fallback '
      'and are verified before installing.',
  'update.retry': 'Try again',
  'update.errorDownload':
      'Could not download the update. Check your connection and try again.',
  'update.errorInstall':
      'Could not open the system installer. Please try again.',
  'update.errorSettings': 'Could not open the system settings page.',
  'update.errorOpen': 'Could not open the release page.',
  'update.errorCheck': 'Could not check for updates. Try again later.',
  'update.errorVersion': 'Could not read the current app version.',
  'update.upToDate': 'PullRead is up to date (v{version}).',
  'native.shortcutSearch': 'Search',
  'native.shortcutUpdates': 'Updates',
  'native.noContinue': 'Nothing in progress yet',
  'native.widgetEmptyTitle': 'Open PullRead',
  'native.widgetEmptySubtitle': 'Pick up where you left off',
  'native.widgetOpen': 'Open app',

  'settings.ai.title': 'AI Assistant',
  'settings.ai.subtitle': 'Opt-in, bring your own key',
  'settings.ai.off': 'Off',
  'settings.ai.on': 'On',
  'settings.ai.enable.title': 'Enable AI assistant',
  'settings.ai.enable.subtitle':
      'Adds Explain to text selection and Summarize to the reader menu',
  'settings.ai.privacy':
      'AI is off by default. When you run an action, only the selected text, '
      'your message or the current note/chapter context is sent directly to the '
      'provider you configure. PullRead does not index repositories or upload '
      'content in the background. Lumi conversations stay on this device in '
      'app-private storage and are excluded from backups, exports and '
      'diagnostics. The API key is stored in the device secure storage.',
  'settings.ai.provider.section': 'Provider',
  'settings.ai.baseUrl.title': 'Base URL',
  'settings.ai.baseUrl.hint': 'https://api.openai.com/v1',
  'settings.ai.baseUrl.help':
      'OpenAI-compatible API base URL, for example OpenAI, DeepSeek, '
      'OpenCode Go or a local server',
  'settings.ai.model.title': 'Model',
  'settings.ai.model.hint': 'gpt-4o-mini',
  'settings.ai.model.load': 'Load models',
  'settings.ai.model.loading': 'Loading models…',
  'settings.ai.model.listLabel': 'Available models',
  'settings.ai.model.listHint': 'Select a model',
  'settings.ai.model.loaded': 'Loaded {count} models.',
  'settings.ai.model.empty':
      'The provider returned no models. Enter a model name manually.',
  'settings.ai.apiKey.title': 'API key',
  'settings.ai.apiKey.hint': 'Enter your API key',
  'settings.ai.apiKey.help':
      'Stored in the device secure storage (Keychain / Keystore).',
  'settings.ai.apiKey.show': 'Show API key',
  'settings.ai.apiKey.hide': 'Hide API key',
  'settings.ai.insecure.title': 'Allow insecure HTTP',
  'settings.ai.insecure.subtitle':
      'Only for localhost or a trusted LAN endpoint; traffic is not encrypted',
  'settings.ai.insecure.warning':
      'This endpoint uses plain HTTP. Your API key and reading content will be '
      'sent unencrypted. Enable this switch only for a trusted local or LAN '
      'provider.',
  'settings.ai.test': 'Test connection',
  'settings.ai.testing': 'Testing…',
  'settings.ai.testSuccess': 'Connection succeeded.',
  'ai.explain': 'Explain',
  'ai.summarize': 'Summarize',
  'ai.result.explainTitle': 'Explanation',
  'ai.result.summarizeTitle': 'Summary',
  'ai.result.thinking': 'Generating…',
  'ai.result.stopped': 'Stopped',
  'ai.result.stop': 'Stop',
  'ai.result.retry': 'Retry',
  'ai.result.copy': 'Copy',
  'ai.result.copied': 'Copied',
  'ai.result.save': 'Save as annotation',
  'ai.result.saved': 'Saved as annotation',
  'ai.result.sentTo': 'Sent to {provider} · {model}',
  'ai.summaryEmpty': 'There is nothing to summarize on this page.',
  'ai.disabled': 'AI assistant is off. Enable it in Settings → AI Assistant.',
  'ai.openSettings': 'Open settings',
  'ai.error.notConfigured': 'AI assistant is not configured.',
  'ai.error.invalidUrl':
      'Enter a valid OpenAI-compatible base URL (https://…).',
  'ai.error.insecureHttp':
      'Plain HTTP is blocked. Use HTTPS or explicitly allow insecure HTTP in '
      'AI settings.',
  'ai.error.missingApiKey': 'Enter an API key in AI settings.',
  'ai.error.invalidApiKey':
      'The API key looks invalid. Paste only the key itself, without quotes, '
      'spaces or a NAME=value prefix.',
  'ai.error.missingModel': 'Enter a model name in AI settings.',
  'ai.error.network':
      'Network request failed. Check your connection and endpoint.',
  'ai.error.timeout': 'The AI request timed out.',
  'ai.error.cancelled': 'Request cancelled.',
  'ai.error.unauthorized': 'Authentication failed. Check your API key.',
  'ai.error.forbidden':
      'Access denied (HTTP {status}). Check that your API key can use this '
      'model and endpoint.',
  'ai.error.rateLimited':
      'The provider is rate limiting requests. Try again shortly.',
  'ai.error.server': 'The provider returned an error (HTTP {status}).',
  'ai.error.badRequest':
      'The request was rejected (HTTP {status}). Check the model and endpoint.',
  'ai.error.invalidResponse': 'The provider returned an unreadable response.',
  'ai.error.empty': 'The provider returned an empty response.',

  'ai.result.generateTitle': 'Generated content',
  'ai.followUpHint': 'Ask a follow-up question',
  'ai.send': 'Send',
  'ai.explainCode': 'Explain this file with AI',
  'ai.explainSelection': 'Explain selected lines with AI',
  'ai.codePreviewFile': '{file} · {count} lines',
  'ai.codePreviewSelection': '{file} · lines {start}–{end}',
  'books.aiGenerated': 'AI-generated',
  'books.aiEbook': 'Build ebook with AI',
  'books.aiBuilderTitle': 'Build an ebook with AI',
  'books.aiBuilderIntro':
      'Describe the ebook you want and optionally pick repository notes as '
      'source material. Generated chapters are saved in .meta and never '
      'change repository files.',
  'books.aiProviderPrivacy':
      'Only your instructions and the selected source notes are sent to your '
      'configured AI provider.',
  'books.aiTitleLabel': 'Book title',
  'books.aiTitleHint': 'A shorter guide to this repository',
  'books.aiTopicLabel': 'Topic and instructions',
  'books.aiTopicHint':
      'For example: a practical onboarding guide for new contributors, with '
      'short chapters and concrete examples.',
  'books.aiSourcesLabel': 'Source notes (optional)',
  'books.aiSourcesTitle': 'Select source notes',
  'books.aiSourcesNone':
      'No notes selected; the ebook will use your topic '
      'only.',
  'books.aiSourcesSelected': '{count} selected',
  'books.aiSourcesChoose': 'Choose notes',
  'books.aiSourcesClear': 'Clear',
  'books.aiSourcesEmpty': 'No Markdown notes found in this repository.',
  'books.aiSourcesLoading': 'Loading notes…',
  'books.aiSourcesSearch': 'Search notes',
  'books.aiSourcesDone': 'Done',
  'books.aiGenerate': 'Generate ebook',
  'books.aiCancel': 'Stop',
  'books.aiPlanning': 'Planning chapters…',
  'books.aiWriting': 'Writing chapter {index} of {total}: {title}',
  'books.aiTitleRequired': 'Enter a book title and a topic first.',
  'books.aiInvalidOutline':
      'The provider did not return a usable chapter plan. Try again.',
  'books.aiGenerateFailed': 'Could not build the ebook. Try again.',
  'books.aiSaved': 'Ebook “{title}” created.',
  'books.aiCancelled': 'Ebook generation stopped.',

  'repo.menuRemoteUrl': 'Remote address',
  'repo.remoteTitle': 'Remote address',
  'repo.remoteLabel': 'Origin URL',
  'repo.remoteHelper':
      'Used for sync and updates. You can replace it with a mirror address.',
  'repo.remoteMissing': 'No origin remote is configured yet.',
  'repo.remoteInvalid': 'Enter a valid http(s) or SSH repository URL.',
  'repo.remoteCopyTooltip': 'Copy remote address',
  'repo.remoteCopied': 'Remote address copied',
  'repo.remoteUpdated': 'Remote address updated',
  'repo.remoteUpdateFailed': 'Could not update remote address: {error}',

  'settings.reading.chapterPaging.title': 'Chapter paging',
  'settings.reading.chapterPaging.subtitle':
      'Footer previous/next moves between “##” headings instead of files',
  'settings.reading.chapterPaging.help':
      'When enabled, the previous/next buttons at the bottom of an article '
      'jump between its “##” sections, so long articles are easier to read. '
      'Articles with fewer than two “##” sections keep file-by-file paging.',
  'reader.chapterPagingMenu': 'Chapter paging for this article',
  'reader.chapterPagingOn': 'On',
  'reader.chapterPagingOff': 'Off',
  'reader.chapterPagingEnabled': 'Chapter paging enabled for this article',
  'reader.chapterPagingDisabled': 'Chapter paging disabled for this article',
  'reader.firstChapter': 'Already at the first chapter',
  'reader.lastChapter': 'Already at the last chapter',

  'settings.appearance.navigationSection': 'Navigation',
  'settings.appearance.showBooksTab.title': 'Bookshelf tab',
  'settings.appearance.showBooksTab.subtitle':
      'Show the Bookshelf tab in the bottom bar',
  'settings.appearance.showBooksTab.help':
      'Turn off to hide the Bookshelf tab from the bottom navigation bar; '
      'existing books and reading progress are kept.',
  'settings.search.section.navigation': 'Navigation',
  'settings.search.entry.showBooksTab': 'Bookshelf tab',

  'history.open': 'Commit history',
  'history.title': 'Commits',
  'history.detachedHead': 'Detached HEAD',
  'history.loadFailed': 'Could not load commit history',
  'history.retry': 'Retry',
  'history.empty': 'No commits yet',
  'history.loadMore': 'Load more',
  'history.merge': 'Merge commit',
  'history.commitTitle': 'Commit details',
  'history.detailLoadFailed': 'Could not load commit details',
  'history.copySha': 'Copy full SHA',
  'history.shaCopied': 'Commit SHA copied',
  'history.noSummary': 'No commit message',
  'history.filesChanged': 'Files changed: {count}',
  'history.filesTruncated': 'Showing {shown} of {total} files',
  'history.noFiles': 'No file changes recorded',
  'history.binaryFile': 'Binary file — diff not shown',
  'history.diffTruncated': 'Diff truncated for preview',
  'history.noDiff': 'No text diff available',
  'history.renamedFrom': 'Renamed from {path}',
  'history.parentCount': '{count} parents',
  'history.statusAdded': 'Added',
  'history.statusModified': 'Modified',
  'history.statusDeleted': 'Deleted',
  'history.statusRenamed': 'Renamed',
  'history.statusCopied': 'Copied',
  'history.statusTypeChanged': 'Type changed',
  'history.statusOther': 'Changed',

  'settings.search.section.ai': 'AI assistant',
  'settings.search.entry.aiEnabled': 'AI assistant',
  'settings.search.entry.aiBaseUrl': 'AI base URL',
  'settings.search.entry.aiModel': 'AI model',
  'settings.search.entry.aiApiKey': 'AI API key',
  'settings.search.entry.aiInsecure': 'Allow insecure HTTP',
  'settings.search.entry.aiTest': 'Test AI connection',
  'settings.search.entry.aiPermMeta': 'Allow metadata writes',
  'settings.search.entry.aiPermLocal': 'Allow local folder writes',
  'settings.search.entry.aiPermDiagnostics': 'Allow diagnostics reading',

  'nav.lumi': 'Lumi',
  'settings.ai.permissions.section': 'Permissions',
  'settings.ai.permissions.help':
      'All permissions are off by default. Enable only the actions you want '
      'Lumi to perform. Lumi never modifies repository files or Git state.',
  'settings.ai.perm.meta.title': 'Write metadata (.meta)',
  'settings.ai.perm.meta.subtitle': 'Save annotations and bookmarks in repository metadata outside the repository',
  'settings.ai.perm.local.title': 'Write local folders',
  'settings.ai.perm.local.subtitle':
      'Create or update Markdown notes in your authorized local folders',
  'settings.ai.perm.diagnostics.title': 'Read diagnostics',
  'settings.ai.perm.diagnostics.subtitle': 'Inspect the redacted app log to troubleshoot issues and draft bug reports',
  'lumi.title': 'Lumi',
  'lumi.newChat': 'New chat',
  'lumi.history': 'History',
  'lumi.settings': 'AI settings',
  'lumi.emptyTitle': 'Ask Lumi',
  'lumi.emptyBody':
      'Ask about PullRead features, settings or troubleshooting. Lumi can also '
      'save metadata or notes and inspect diagnostics when you enable those '
      'permissions in AI settings.',
  'lumi.inputHint': 'Message Lumi',
  'lumi.send': 'Send',
  'lumi.stop': 'Stop',
  'lumi.thinking': 'Lumi is thinking…',
  'lumi.stopped': 'Stopped',
  'lumi.limitReached':
      'Reached the tool step limit. Send another message to continue.',
  'lumi.toolOk': 'Tool: {name}',
  'lumi.toolFailed': 'Tool failed: {name}',
  'lumi.retry': 'Retry',
  'lumi.disabledTitle': 'Lumi is off',
  'lumi.disabledBody': 'Enable the AI assistant in Settings to chat with Lumi.',
  'lumi.configureTitle': 'Connect a provider',
  'lumi.configureBody':
      'Add an API key and model in AI settings before chatting with Lumi.',
  'lumi.openSettings': 'Open AI settings',
  'lumi.historyTitle': 'Conversations',
  'lumi.historyEmpty': 'No conversations yet.',
  'lumi.historyDelete': 'Delete conversation',
  'lumi.deleteTitle': 'Delete conversation?',
  'lumi.deleteBody': 'This removes “{title}” from this device.',
  'lumi.delete': 'Delete',
  'lumi.cancel': 'Cancel',
  'lumi.deleted': 'Conversation deleted',
  'lumi.messages': '{count} messages',
  'lumi.disclaimer': 'Lumi can make mistakes. Check important details.',
};
