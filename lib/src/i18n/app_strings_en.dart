part of 'app_strings.dart';

const _enValues = <String, String>{
  'app.title': 'PullRead',
  'startup.failed': 'Startup failed',
  'startup.retry': 'Retry',
  'common.cancel': 'Cancel',
  'common.delete': 'Delete',
  'common.save': 'Save',
  'common.clear': 'Clear',
  'common.close': 'Close',
  'common.add': 'Add',
  'common.copy': 'Copy',
  'common.continue': 'Continue',
  'common.remove': 'Remove',
  'common.more': 'More',
  'common.moreActions': 'More actions',
  'common.connecting': 'Connecting…',

  'time.justNow': 'Just now',
  'time.minutesAgo': '{count} min ago',
  'time.hoursAgo': '{count} h ago',
  'time.daysAgo': '{count} d ago',

  'home.seeAll': 'All ›',
  'home.continueReadingRepo': 'Continue reading · {repo}',
  'home.continueReadingProgress': 'Continue reading · {repo} · {percent}% read',
  'home.readPercent': '{percent}% read',
  'home.lastAtSection': 'Last read: section {section} · {percent}% read',
  'home.remainingApprox': 'About',
  'home.minuteUnit': 'min',
  'home.syncedAt': 'Synced {time}',
  'home.synced': 'Synced · {time}',
  'home.recentFile': 'Recent: {file}',
  'home.lastReadFile': 'Last read: {file}',
  'home.fileCount': '{count} files',
  'home.pinRepo': 'Pin repository',
  'home.unpinRepo': 'Unpin',
  'home.deleteRepo': 'Delete repository',
  'home.deleteRepoBody':
      'Delete {name} and all its local content? The remote repository is not '
      'affected.',
  'home.localFolder': 'Local folder',
  'home.localFolderCount': 'Local folder · {count} notes',
  'home.addLocalFolder': 'Add local folder',
  'home.refreshMirror': 'Refresh mirror',
  'home.removeFolder': 'Remove folder',
  'home.reposTab': 'Repositories',
  'home.reposTabCount': 'Repositories · {count}',
  'home.localsTab': 'Local folders',
  'home.localsTabCount': 'Local folders · {count}',
  'home.localSource': 'Local · {name}',
  'home.localAdded': 'Added “{name}”',
  'home.addFailure': 'Could not add: {error}',
  'home.refreshFailure': 'Refresh failed: {error}',
  'home.pendingWritesHint':
      '{count} changes have not been written back to the source folder '
      '(Settings → Storage & Data → Pending writes)',
  'home.refreshed': 'Refreshed',
  'home.refreshedPending':
      'Refreshed; {count} changes have not been written back',
  'home.removeLocalFolderTitle': 'Remove local folder',
  'home.removeLocalFolderBody':
      'Remove access and the mirror for “{name}”? The original folder is not '
      'affected.',
  'home.starredTitle': 'Favorites',
  'home.starredEmpty': 'No favorites yet',
  'home.deleteFailure': 'Delete failed: {error}',
  'home.updatingAllTitle': 'Updating all repositories',
  'home.pullingRepo': '{label} · Pulling (cannot be cancelled)',
  'home.failureDetail': ' ({failure})',
  'home.updateSummaryMixed':
      'Update complete: {updated} updated, {failed} failed{detail}',
  'home.updateSummaryUpdated': 'Updated {count} repositories',
  'home.updateSummaryUpToDate': 'All repositories are up to date',
  'home.emptyReposTitle': 'No repositories yet',
  'home.emptyReposBodyLandscape':
      'Tap + at the top right to add a repository and start reading offline.',
  'home.emptyReposBodyPortrait':
      'Tap + at the bottom right to add a repository and start reading '
      'offline.',
  'home.addRepo': 'Add repository',
  'home.hotDirectories': 'Popular directories',
  'home.hotDirSubtitle': '{count} notes · latest {file}',
  'home.moreToReadTitle': 'Looking for something new?',
  'home.moreToReadBody':
      'Tap + at the top right to add a repository, or switch to Local folders '
      'to open local notes.',
  'home.emptyLocalsTitle': 'No local folders yet',
  'home.emptyLocalsBody':
      'Choose a Markdown folder on your phone or computer; once authorized '
      'it is available offline.',
  'home.searchAllTooltip': 'Search all repositories and local folders',
  'home.updatesInboxTooltip': 'Update inbox',
  'home.menuTags': 'Tags',
  'home.menuStarred': 'Favorites',
  'home.menuBookmarks': 'Bookmarks',
  'home.menuAnnotations': 'Annotations',
  'home.menuUpdatingAll': 'Updating…',
  'home.menuUpdateAll': 'Update all',
  'home.menuTheme': 'Theme',

  'repo.brokenLinksNone': 'No broken links found',
  'repo.brokenLinksCount': '{count} broken links',
  'repo.brokenLinksCopied': 'Broken link list copied',
  'repo.copyList': 'Copy list',
  'repo.brokenLinksEmptyHint':
      'All relative links, images and in-page anchors resolve inside this '
      'repository',
  'repo.invalidFileName':
      'Enter a valid file name (cannot contain / \\ : * ? " < > |)',
  'repo.fileName': 'File name',
  'repo.fileNameHint': 'e.g. Reading notes',
  'repo.branchLoadFailed': 'Could not load branches: {error}',
  'repo.noBranches': 'This repository has no branches to switch to',
  'repo.switchBranch': 'Switch branch',
  'repo.currentBranch': 'Current branch',
  'repo.switchingBranch': 'Switching branch',
  'repo.branchSwitchFailed': 'Could not switch branch: {error}',
  'repo.branchSwitched': 'Switched to {branch}',
  'repo.localFolderRemoved': 'Local folder authorization removed',
  'repo.pullingTitle': 'Pulling',
  'repo.pullingDetail': 'Pulling {name} (cannot be cancelled)',
  'repo.upToDate': 'Already up to date',
  'repo.updatedFiles': 'Updated ({count} files)',
  'repo.syncFailed': 'Sync failed: {error}',
  'repo.cloneBusy':
      'Another repository is already cloning; wait for it to finish or cancel '
      'it before trying again',
  'repo.recloneTitle': 'Remote commit history was rewritten',
  'repo.recloneBody':
      'The remote rewrote its commit history, so local updates cannot be '
      'applied directly. Re-cloning deletes the local repository and downloads '
      'everything again; reading progress and favorites are kept.',
  'repo.recloneBodyBehind':
      'The remote rewrote its commit history, so local updates cannot be '
      'applied directly ({behind} new commits behind). Re-cloning deletes the '
      'local repository and downloads everything again; reading progress and '
      'favorites are kept.',
  'repo.later': 'Later',
  'repo.reclone': 'Re-clone',
  'repo.missingOrigin':
      'Repository origin is missing; delete this repository and add it again',
  'repo.preparingReclone': 'Preparing to re-clone…',
  'repo.recloneStarted':
      'Background re-clone started; progress is shown in notifications',
  'repo.deletingLocal': 'Deleting local repository…',
  'repo.connectingRemote': 'Connecting to remote…',
  'repo.checkingOut': 'Checking out files…',
  'repo.recloned': 'Re-cloned “{name}”',
  'repo.recloneCancelled':
      'Re-clone cancelled; the local repository was deleted. You can add it '
      'again from Home (reading progress and favorites are kept)',
  'repo.recloneFailed': 'Re-clone failed: {error}',
  'repo.recloneFailedShort': 'Re-cloning failed',
  'repo.recentChangeAdded': 'New',
  'repo.recentChangeUpdated': 'Updated',
  'repo.readFinished': 'Finished',
  'repo.readProgress': '{percent}% read',
  'repo.submoduleMore': ' and {count} more',
  'repo.listSeparator': ', ',
  'repo.capabilitySubmoduleHint':
      'Contains {count} uninitialized submodules ({shown}{more}): submodule '
      'content is not downloaded, so offline mode shows only the main '
      'repository files (tap for details)',
  'repo.capabilityLfsHint':
      'This repository uses Git LFS: large files may contain only pointers, so '
      'the actual content is not available offline (tap for details)',
  'repo.ebookModeTooltip': 'Ebook mode',
  'repo.syncTooltip': 'Sync',
  'repo.sortByName': 'Sort by name',
  'repo.sortByModified': 'Sort by modified time',
  'repo.menuNewNote': 'New note',
  'repo.menuCreateBook': 'Create ebook',
  'repo.menuPrecacheImages': 'Pre-cache network images',
  'repo.showAllFiles': 'Show all files',
  'repo.unreadOnly': 'Unread only',
  'repo.backToRoot': 'Back to root',
  'repo.menuCheckUpdates': 'Check for remote updates',
  'repo.menuCheckLinks': 'Check broken links',
  'repo.searchContentActive': 'Search content…',
  'repo.searchContent': 'Search content',
  'repo.searching': 'Searching…',
  'repo.searchFiles': 'Search files',
  'repo.searchFilesTooltip': 'Search file names',
  'repo.emptyFolder': 'No files here',
  'repo.emptyDir': 'Empty folder',
  'repo.contentSearchMinChars': 'Enter at least 2 characters to search content',
  'repo.contentNoMatches': 'No content matches',
  'repo.contentHitFiles': '{total} files matched',
  'repo.contentHitFilesShown': '{total} files matched, showing {shown}',
  'repo.loadMore': 'Load more ({shown} / {total})',
  'repo.matchCount': '{count} matches',
  'repo.newNote': 'New note',
  'repo.create': 'Create',
  'repo.newNoteFailed': 'Could not create note',
  'repo.renameNote': 'Rename note',
  'repo.rename': 'Rename',
  'repo.renameFailed': 'Rename failed',
  'repo.renamed': 'Renamed to {name}',
  'repo.checkFailed': 'Check failed: {error}',
  'repo.checkingRemoteTitle': 'Checking for remote updates',
  'repo.connectingRemoteRefs': 'Connecting to remote and fetching refs…',
  'repo.updateAvailableTitle': 'Updates available',
  'repo.updateAvailableMany': 'The remote has 100+ new commits. Update now?',
  'repo.updateAvailableCount':
      'The remote has {count} new commits. Update now?',
  'repo.updateNow': 'Update now',
  'repo.submoduleDialogTitle': 'Submodules not initialized',
  'repo.submoduleDialogBody':
      'This repository declares {count} submodules that were not downloaded. '
      'PullRead’s read-only clone does not initialize submodules or fetch them '
      'over the network, so offline reading only shows files from the main '
      'repository.',
  'repo.submoduleListLabel': 'Uninitialized submodules:',
  'repo.submoduleRemotesLabel': 'Declared remotes:',
  'repo.submoduleHowTo':
      'How to handle this:\n'
      '1. If a submodule is an independent public repository, add it separately '
      'from the PullRead Home page to read it.\n'
      '2. If you need the full directory structure, initialize submodules on a '
      'computer and push the repository again:',
  'repo.submoduleCloneCommand':
      'git clone --recurse-submodules <repository-url>',
  'repo.clipboardSubmoduleCopied': 'Initialization command copied',
  'repo.copyCommand': 'Copy command',
  'repo.gotIt': 'Got it',
  'repo.lfsDialogTitle': 'Git LFS content not downloaded',
  'repo.lfsDialogBody':
      'This repository uses Git LFS (filter=lfs). PullRead’s offline clone only '
      'receives pointer files of roughly 130 bytes and does not download the '
      'real content of large files.',
  'repo.lfsDialogNote':
      'The reader and code viewer mark LFS pointer files explicitly, so '
      'pointers are not mistaken for the document text.',
  'repo.lfsDialogRun': 'To view the real files, run this on a computer:',
  'repo.lfsDialogOffline':
      'For offline reading on the phone, replace the large files with ordinary '
      'Git files or use regular links/images.',
  'repo.clipboardLfsCopied': 'LFS command copied',

  'imagePrefetch.title': 'Offline image pre-cache',
  'imagePrefetch.scanning': 'Scanning notes for network images…',
  'imagePrefetch.scanFailed': 'Scan failed: {error}',
  'imagePrefetch.rescan': 'Scan again',
  'imagePrefetch.noContent': 'Nothing to show',
  'imagePrefetch.none':
      'No network images need caching in this repository’s notes.',
  'imagePrefetch.scannedFiles':
      'Scanned {count} files; local images are available offline with the '
      'repository and do not need pre-caching.',
  'imagePrefetch.resultCancelled': 'Cancelled: processed {completed} / {total}',
  'imagePrefetch.resultFailed': 'Done: {ok} succeeded, {failed} failed',
  'imagePrefetch.resultAll':
      'All {total} network images are cached and available offline',
  'imagePrefetch.stats': 'Newly cached {downloaded} · reused {reused}',
  'imagePrefetch.statsFailed': ' · failed {failed}',
  'imagePrefetch.cancellingWait':
      'Cancelling; waiting for the current image to finish…',
  'imagePrefetch.progress': 'Processed {completed} / {total}',
  'imagePrefetch.progressStats': 'Newly cached {downloaded} · reused {reused}',
  'imagePrefetch.cancelCache': 'Cancel caching',
  'imagePrefetch.cancelling': 'Cancelling…',
  'imagePrefetch.pleaseWait': 'Please wait',
  'imagePrefetch.continueCache': 'Continue caching',
  'imagePrefetch.retryFailed': 'Retry failed',

  'clone.bannerTitle': 'Cloning {name}',
  'clone.cancelling': 'Cancelling…',
  'clone.stageCheckingOut': 'Checking out files…',
  'clone.objects': '{objects} objects · {bytes}',
  'clone.transfer': '{received} / {total} objects · {bytes}',

  'nav.repos': 'Repositories',
  'nav.books': 'Bookshelf',
  'nav.tabs': 'Tabs',
  'nav.settings': 'Settings',

  'books.title': 'Bookshelf',
  'books.createTooltip': 'Create ebook',
  'books.noSources': 'No repositories or local folders available yet',
  'books.emptyTitle': 'No ebooks yet',
  'books.emptyHint':
      'Tap + to create a book from a repository tree, or add a detected book '
      'below.',
  'books.shelfSearchHint': 'Search bookshelf',
  'books.clearSearch': 'Clear search',
  'books.filterAll': 'All',
  'books.filterRepo': 'Repository',
  'books.filterFormat': 'Format',
  'books.filterStatus': 'Status',
  'books.filterValue': '{label}: {value}',
  'books.sort': 'Sort',
  'books.sortRecent': 'Recently read',
  'books.sortTitle': 'Title',
  'books.sortAdded': 'Date added',
  'books.statusReading': 'Reading',
  'books.statusUnread': 'Unread',
  'books.statusFinished': 'Finished',
  'books.continueHeroTitle': 'Continue reading',
  'books.progressPercent': '{percent}% read',
  'books.recentSection': 'Recently read',
  'books.shelfSection': 'On shelf ({count})',
  'books.filterNoMatchTitle': 'No books match your filters',
  'books.filterNoMatchHint': 'Try clearing the search or filters.',
  'books.clearFilters': 'Clear filters',
  'books.pinTooltip': 'Pin to top',
  'books.unpinTooltip': 'Unpin',
  'books.pinnedBadge': 'Pinned',
  'books.detailTitle': 'Book details',
  'books.markFinished': 'Mark as finished',
  'books.markReading': 'Mark as reading',
  'books.markUnread': 'Mark as unread',
  'books.openContents': 'Open contents',
  'books.removeFromShelf': 'Remove from shelf',
  'books.removeFromShelfTitle': 'Remove from bookshelf',
  'books.removeFromShelfBody':
      'Remove “{title}” from the bookshelf?\n'
      'Repository files are not deleted.',
  'books.removedFromShelf': 'Removed “{title}” from the bookshelf',
  'books.sourceRepo': 'Source repository',
  'books.openRepository': 'Open repository',
  'books.detailChapters': 'Chapters',
  'books.noChapters': 'No chapters',
  'books.formatBook': 'Book',
  'books.bookDetailsTooltip': 'Book details',
  'books.loadFailed': 'Could not load the bookshelf',
  'books.openBookFailed': 'Could not open this book',
  'books.chapterCountOne': '1 chapter',
  'books.chapterCount': '{count} chapters',
  'books.editTooltip': 'Edit',
  'books.selectRepo': 'Choose repository',
  'books.addToShelf': 'Add to shelf',
  'books.onShelf': 'On shelf',
  'books.startReading': 'Start reading',
  'books.openBook': 'Open',
  'books.inRepoSection': 'Books in this repository',
  'repo.missingCredential':
      'The saved credential for this private repository is missing. Add the '
      'token again in Settings, or remove and re-add the repository.',
  'books.detectedSection': 'Detected in repositories',
  'books.detectedHint':
      'Book-like repositories and docs sites found automatically.',
  'books.fromRepo': 'From {name}',
  'books.addedToShelf': 'Added “{title}” to the bookshelf',
  'books.addFailed': 'Could not save the book list',
  'books.source.user': 'User list',
  'books.source.manifest': 'Manifest',
  'books.source.summary': 'SUMMARY.md',
  'books.source.sidebar': '_sidebar.md',
  'books.source.inferred': 'Inferred',
  'books.source.config': 'Site config',
  'books.missingBannerOne': '1 chapter file is missing',
  'books.missingBanner': '{count} chapter files are missing',
  'books.refresh': 'Refresh',
  'books.removeMissing': 'Remove missing',
  'books.missingRemoved': 'Removed missing chapters from the book list',
  'books.readerTitle': 'Ebook',
  'books.saveFailed': 'Could not save the book list',
  'books.deleteChapterTitle': 'Remove chapter',
  'books.deleteChapterBody':
      'Remove “{title}” from this book list?\n'
      'Files in the repository are not deleted.',
  'books.chapterNotFound': 'Chapter file not found: {path}',
  'books.enableNumbering': 'Show chapter numbers',
  'books.disableNumbering': 'Hide chapter numbers',
  'books.switchRoot': 'Switch book',
  'books.resumeAfterMissing': 'Last chapter is missing, continue with {title}',
  'books.lastRead': 'Last read: {title}',
  'books.startFromBeginning': 'Start from the first chapter',
  'books.continueReading': 'Continue reading',
  'books.fromFirstChapter': 'First chapter',
  'books.toc': 'Contents',
  'books.editToc': 'Edit contents',
  'books.home': 'Home',
  'books.demote': 'Demote',
  'books.promote': 'Promote',
  'books.fileMissing': 'Missing file',
  'books.editChapter': 'Edit chapter',
  'books.moveUp': 'Move up',
  'books.moveDown': 'Move down',
  'books.promoteIndent': 'Promote (less indent)',
  'books.demoteIndent': 'Demote (more indent)',
  'books.emptyReaderTitle': 'No readable chapters in this directory',
  'books.emptyReaderHint':
      'Add Markdown files, or add .pullread-book.json, SUMMARY.md or '
      '_sidebar.md as a book list.',

  'clone.title': 'Add repository',
  'clone.urlLabel': 'Repository URL',
  'clone.urlHelper':
      'Short names expand with {platform} / {owner}; change this in Settings.',
  'clone.defaultOwnerPlaceholder': '<default username>',
  'clone.branchLabel': 'Branch (optional)',
  'clone.branchHint': 'Leave empty for the remote default branch',
  'clone.chooseBranchTooltip': 'Choose remote branch',
  'clone.privateToggle': 'Private repository',
  'clone.privateHint': 'Use a personal access token with read-only repo access',
  'clone.username': 'Username (optional)',
  'clone.usernameHint':
      'Leave blank for GitHub (x-access-token) or GitLab (oauth2); self-hosted '
      'servers usually need your username.',
  'clone.token': 'Token / password',
  'clone.tokenHelp':
      'Only read access is needed. The token is kept in system secure storage '
      'when “Remember credential” is on, never in the repository or backups.',
  'clone.remember': 'Remember credential',
  'clone.rememberHelp':
      'Stored in secure storage for future pull and sync; uncheck to keep it '
      'only for this session.',
  'clone.button': 'Clone',
  'clone.invalidUrl': 'Please enter a valid repository URL first',
  'clone.branchPickerTitle': 'Choose branch',
  'clone.noRemoteBranches': 'The remote has no branches',
  'clone.useDefaultBranch': 'Use default branch',
  'clone.unresolvedUrl':
      'Could not resolve the address: enter a full URL or owner/repo, or set '
      'a default username in Settings',
  'clone.urlCredentialsForbidden':
      'Do not put usernames or tokens in the repository URL; use the private '
      'repository credential fields instead',
  'clone.invalidRepoUrl':
      'Could not recognise the repository URL: the repository name must be '
      'non-empty, not start with a dot, and contain no path separators or '
      'invalid characters',
  'clone.invalidBranch':
      'Invalid branch name: it cannot contain spaces, .. or path-special '
      'characters',
  'clone.usernameRequired':
      'Enter a username for this private repository (GitHub and GitLab can use '
      'the default)',
  'clone.tokenRequired':
      'Enter a token or password for the private repository, or save one in '
      'Settings first',
  'clone.busy':
      'Another repository is already cloning; wait for it to finish or cancel '
      'it first',
  'clone.started': 'Background clone started for “{name}”; progress is shown in notifications',
  'clone.branchSwitchFailed':
      'Cloned, but switching to branch “{branch}” failed: {error} (currently '
      'on {current})',
  'clone.success': 'Cloned “{name}”',
  'clone.timeout': 'Clone timed out; check your network and try again',
  'clone.cancelled': 'Clone cancelled',
  'clone.failed': 'Clone failed: {message}',

  'tabs.new': 'New tab',
  'tabs.exit': 'Exit tabs',
  'tabs.allTooltip': 'All tabs',
  'tabs.title': 'Tabs',
  'tabs.readerTitle': 'Tab reading',
  'tabs.allTitle': 'All tabs ({count})',
  'tabs.closeTooltip': 'Close this tab',
  'tabs.noSources': 'No repositories or local folders available yet',

  'settings.title': 'Settings',
  'settings.searchTooltip': 'Search settings',
  'settings.tagline': 'PullRead · Clone once. Read, pull, repeat.',
  'settings.backTooltip': 'Back',
  'settings.readingDisplay.title': 'Reading & Display',
  'settings.readingDisplay.subtitle': 'Line height, margins & code blocks',
  'settings.recent.title': 'Recent Reading',
  'settings.recent.subtitle': 'Recently opened articles',
  'settings.appearance.title': 'Appearance & Icons',
  'settings.appearance.subtitleAndroid': 'Theme, icons & interaction',
  'settings.appearance.subtitleIos': 'Theme & interaction',
  'settings.repo.title': 'Repositories & Sync',
  'settings.repo.subtitle': 'Platform, username & sync',
  'settings.repo.credentials.title': 'Saved private repository credentials',
  'settings.repo.credentials.help':
      'Used for private repository clone, pull and update checks. Secrets are '
      'stored in the system secure storage and are never shown again.',
  'settings.repo.credentials.empty': 'No saved credentials',
  'settings.repo.credentials.add': 'Add credential',
  'settings.repo.credentials.addTitle': 'Add or update credential',
  'settings.repo.credentials.host': 'Host',
  'settings.repo.credentials.hostHint': 'github.com · git.example.com',
  'settings.repo.credentials.port': 'Port (optional)',
  'settings.repo.credentials.portInvalid': 'Port must be between 1 and 65535',
  'settings.repo.credentials.username': 'Username',
  'settings.repo.credentials.usernameHint':
      'x-access-token for GitHub, oauth2 for GitLab, or your self-hosted '
      'username',
  'settings.repo.credentials.token': 'Token / password',
  'settings.repo.credentials.required':
      'Host, username and token / password are required',
  'settings.repo.credentials.saved': 'Saved credential for {user} on {host}',
  'settings.repo.credentials.deleteTooltip': 'Delete credential',
  'settings.repo.credentials.deleteTitle': 'Delete credential',
  'settings.repo.credentials.deleteBody':
      'Delete the saved token for {user} on {host}? Existing private '
      'repositories will need a new token for future sync.',
  'settings.repo.credentials.deleted': 'Deleted saved credential for {user}',
  'settings.repo.syncSection': 'Sync & browsing',
  'settings.repo.showBooks.title': 'Books in repositories',
  'settings.repo.showBooks.subtitle': 'Show detected books on repository pages',
  'settings.repo.showBooks.help':
      'Off by default. Shows the “Books in this repository” section on '
      'repository roots. Detected books and docs sites still appear on the '
      'Bookshelf tab; changes take effect immediately.',
  'settings.reading.renderingSection': 'Rendering',
  'settings.reading.renderingHelp':
      'Web rendering uses the built-in markdown-it + KaTeX frontend for '
      'browser-accurate HTML, tables and formulas. The legacy native renderer '
      'is only kept for split view and .ipynb while those cases move to the '
      'WebView frontend; it is planned for removal before 3.0.',
  'settings.reading.renderingTitle': 'Body rendering',
  'settings.reading.renderingDetail':
      'Web rendering: offline WebView frontend for arbitrary HTML, KaTeX '
      'math, Mermaid diagrams and GitHub alerts; ebooks open as multi-page '
      'Pages sites in WebView.\n'
      'Legacy native renderer: older Flutter-widget renderer kept only for '
      'split view, .ipynb and remaining migration paths; planned for removal '
      'before 3.0 and receives no new features.',
  'settings.language.title': 'Language',
  'settings.language.subtitle': 'Interface language',
  'settings.fileDisplay.title': 'File Display',
  'settings.fileDisplay.subtitle': 'Hidden defaults & custom rules',
  'settings.fileDisplay.value': '{count} rules',
  'settings.data.title': 'Storage & Data',
  'settings.data.subtitle': 'Usage, pending writes, history & favourites',
  'settings.about.title': 'About PullRead',
  'settings.about.subtitle': 'Version, licenses & project home',

  'theme.title': 'Theme',
  'theme.system': 'Follow system',
  'theme.light': 'Light',
  'theme.dark': 'Dark',

  'language.title': 'Language',
  'language.system': 'Follow system',
  'language.english': 'English',
  'language.simplifiedChinese': '简体中文',
  'language.note':
      'Follows the system language by default. Changes apply immediately.',
  'reader.tocTooltip': 'Contents',
  'reader.bookToc': 'Book contents',
  'reader.bookSearch': 'Search book',
  'reader.pageToc': 'Page contents',
  'reader.find': 'Find',
  'reader.star': 'Add to favorites',
  'reader.unstar': 'Remove from favorites',
  'reader.rawSource': 'Raw source',
  'reader.fontSize': 'Font size',
  'reader.typography': 'Typography',
  'reader.sectionReading': 'Reading',
  'reader.sectionNavigation': 'Navigation',
  'reader.sectionBookmarks': 'Bookmarks',
  'reader.sectionAnnotations': 'Annotations',
  'reader.sectionExport': 'Export & share',
  'reader.sectionRendering': 'Rendering',
  'reader.top': 'Start of document',
  'reader.openFolder': 'Containing folder',
  'reader.addBookmark': 'Bookmark this position',
  'reader.bookmarkList': 'Bookmark list',
  'reader.noteAnnotations': 'Annotations in chapter',
  'reader.annotations': 'Annotations',
  'reader.copyFull': 'Copy full text',
  'reader.edit': 'Edit',
  'reader.nativeRender': 'Native renderer',
  'reader.reload': 'Reload',
  'reader.back': 'Back',
  'reader.more': 'More',
  'reader.pageLoadFailed': 'Page failed to load: {message}',
  'reader.pageLoadTimeout': 'Page load timed out. Please retry.',
  'reader.pagesOpenFailed': 'Could not open Pages reader: {message}',
  'reader.retry': 'Retry',
  'reader.webRender': 'Web render',
  'reader.tocTitle': 'Contents · {count}',
  'reader.untitledHeading': 'Untitled heading',
  'reader.noHeadings': 'This document has no headings',
  'reader.findHint': 'Find in document',
  'reader.findMatchLabel': 'Match {index} of {total}',
  'reader.previousMatch': 'Previous match',
  'reader.nextMatch': 'Next match',
  'reader.closeFind': 'Close find',
  'reader.appearance': 'Reading appearance',
  'reader.appearanceTheme': 'Theme',
  'reader.appearanceFontSize': 'Font size',
  'reader.appearanceLineHeight': 'Line height',
  'reader.appearanceMargin': 'Page margin',
  'reader.appearanceMore': 'Typography & layout',
  'reader.done': 'Done',
  'reader.starred': 'Added to favorites',
  'reader.unstarred': 'Removed from favorites',
  'reader.bookmarkAdded': 'Bookmark added: {title}',
  'reader.view': 'View',
  'reader.noBookmarks': 'No bookmarks here yet',
  'reader.noBookBookmarks': 'No bookmarks in this book yet',
  'reader.fileMissing': 'File not found: {path}',
  'reader.restoredHint': 'Resumed at about {percent}%',
  'reader.readFromTop': 'Start from top',
  'reader.chapterMissing': 'Chapter file missing',
  'reader.preCacheImages': 'Pre-cache book images',
  'reader.chapterUnavailable': 'Chapter not found: {path}',
  'reader.bookHeaderSemantics':
      '{book}, {chapter}, chapter {current} of {total}, {percent}% read',
  'reader.bookPages': '{count} pages',
  'reader.searchPlaceholder': 'Search book',
  'reader.searchResultsLabel': 'Search results',
  'reader.searching': 'Searching…',
  'reader.searchFound': '{count} pages found',
  'reader.searchNoResults': 'No matching chapters',
  'reader.searchFailed': 'Search failed',
  'reader.searchHits': '{count} hits',
  'reader.searchTitleMatch': 'Title match',
  'reader.closeContents': 'Close contents',
  'reader.loading': 'Rendering…',
  'reader.loadingChapter': 'Loading chapter…',
  'reader.loadChapterFailed': 'Could not load chapter (HTTP {status})',
  'reader.loadBookFailed': 'Could not load book contents (HTTP {status})',
  'reader.noChapters': 'No readable chapters in this book',
  'reader.renderFailed': 'Render failed',
  'reader.missingChapterTitle': 'Chapter file missing',
  'reader.missingChapterBody':
      'This chapter file is missing or was moved. Refresh the book list or '
      'choose another chapter.',
  'reader.missingRouteTitle': 'Chapter not found',
  'reader.missingRouteBody':
      'This route does not match any chapter in the book.',
  'reader.missingPathLabel': 'Missing file: {path}',
  'reader.openContents': 'Open contents',
  'reader.previousChapter': 'Previous chapter',
  'reader.nextChapter': 'Next chapter',
  'reader.bookBookmarks': 'Bookmarks · {count}',
  'reader.bookAnnotationsTitle': 'Annotations · {count}',
  'reader.deleteBookmark': 'Delete bookmark',
  'reader.deleteAnnotation': 'Delete annotation',
  'reader.editAnnotation': 'Edit annotation',
  'reader.exportAnnotations': 'Export annotations',
  'reader.annotationEmptyHint':
      'Long-press text and use the selection toolbar to add highlights or '
      'notes.',
  'reader.deleteAnnotationTitle': 'Delete annotation',
  'reader.deleteAnnotationBody':
      'This cannot be undone. Delete this annotation?',
  'reader.delete': 'Delete',
  'reader.cancel': 'Cancel',
  'reader.fontSystem': 'System default',
  'reader.fontSerif': 'Serif',
  'reader.fontSans': 'Sans-serif',
  'reader.alignLeft': 'Left',
  'reader.alignJustify': 'Justify',
  'reader.typography.scopeGlobal': 'Global',
  'reader.typography.scopeRepo': 'This repository',
  'reader.typography.scopeBook': 'This book',
  'reader.typography.scopeGlobalHelp':
      'Global defaults apply to all articles; override them per repository or '
      'book.',
  'reader.typography.scopeOverrideHelp':
      'Only fields changed here are saved; the rest follow global defaults.',
  'reader.typography.previewText':
      'This is a sample paragraph to preview body font, alignment, paragraph '
      'spacing and first-line indent.',

  'settings.common.reset': 'Reset',
  'settings.common.resetDone': 'Restored this page’s defaults',
  'settings.common.helpTooltip': 'About this setting',

  'settings.search.hint': 'Search settings, e.g. line height, cache, ignore',
  'settings.search.clear': 'Clear',
  'settings.search.empty': 'No matching settings',
  'settings.search.hintIntro': 'Search setting names or aliases, for example:',
  'settings.search.example.lineHeight': 'line height',
  'settings.search.example.margin': 'margin',
  'settings.search.example.dark': 'dark',
  'settings.search.example.cache': 'cache',
  'settings.search.example.ignore': 'ignore',
  'settings.search.example.history': 'history',

  'settings.search.entry.readingFontSize': 'Reading font size',
  'settings.search.entry.lineHeight': 'Body line height',
  'settings.search.entry.pageMargin': 'Page margin',
  'settings.search.entry.bodyFont': 'Body font',
  'settings.search.entry.readerTextAlign': 'Body alignment',
  'settings.search.entry.paragraphSpacing': 'Paragraph spacing',
  'settings.search.entry.paragraphIndent': 'First-line indent',
  'settings.search.entry.textScaleMultiplier': 'Extra text scaling',
  'settings.search.entry.readerEngine': 'Rendering engine',
  'settings.search.entry.keepScreenOn': 'Keep screen on',
  'settings.search.entry.swipePaging': 'Swipe paging',
  'settings.search.entry.wideTable': 'Wide tables scroll',
  'settings.search.entry.detailsExpanded': 'Expand details by default',
  'settings.search.entry.obsidianCompat': 'Obsidian compatibility',
  'settings.search.entry.codeFont': 'Code font',
  'settings.search.entry.codeLineNumbers': 'Code line numbers',
  'settings.search.entry.codeFold': 'Fold long code blocks',
  'settings.search.entry.codeFoldThreshold': 'Code fold threshold',
  'settings.search.entry.recentsList': 'Recent reading',
  'settings.search.entry.theme': 'Theme',
  'settings.search.entry.appIcon': 'App icon',
  'settings.search.entry.tapFeedback': 'Tap feedback',
  'settings.search.entry.platform': 'Default platform',
  'settings.search.entry.owner': 'Default username',
  'settings.search.entry.silentPull': 'Background sync',
  'settings.search.entry.treeMode': 'Tree mode',
  'settings.search.entry.ignoreDefaults': 'Hide default ignored items',
  'settings.search.entry.ignoreRules': 'Custom ignore rules',
  'settings.search.entry.storage': 'Storage usage',
  'settings.search.entry.pending': 'Pending write-backs',
  'settings.search.entry.diagnostics': 'Diagnostics log',
  'settings.search.entry.exportBackup': 'Export backup',
  'settings.search.entry.importBackup': 'Import backup',
  'settings.search.entry.autoBackup': 'Weekly auto backup',
  'settings.search.entry.clearSearchHistory': 'Clear search history',
  'settings.search.entry.clearRecents': 'Clear reading history',
  'settings.search.entry.clearStars': 'Clear favorites',

  'settings.search.section.typography': 'Typography',
  'settings.search.section.rendering': 'Rendering',
  'settings.search.section.readingBehavior': 'Reading behavior',
  'settings.search.section.codeBlocks': 'Code blocks',
  'settings.search.section.recents': 'Recently opened',
  'settings.search.section.theme': 'Theme',
  'settings.search.section.appIcon': 'App icon',
  'settings.search.section.interaction': 'Interaction',
  'settings.search.section.platform': 'Default platform',
  'settings.search.section.owner': 'Default username',
  'settings.search.section.hiddenItems': 'Hidden items',
  'settings.search.section.storage': 'Storage',
  'settings.search.section.backup': 'Backup & restore',
  'settings.search.section.danger': 'Danger zone',

  'settings.reading.typographySection': 'Typography',
  'settings.reading.typographyHelp':
      'Line height controls the spacing between lines; page margin controls '
      'the padding on both sides of the text.',
  'settings.reading.fontSize.title': 'Reading font size',
  'settings.reading.fontSize.subtitle': 'Body text size',
  'settings.reading.fontSize.help':
      '{count} steps, matching the “Font size” menu in the reader; default '
      '16 dp.',
  'settings.reading.lineHeight.title': 'Body line height',
  'settings.reading.lineHeight.subtitle': 'Line height multiplier',
  'settings.reading.lineHeight.help':
      'Default 1.75. Larger values add more space between lines.',
  'settings.reading.pageMargin.title': 'Page margin',
  'settings.reading.pageMargin.subtitle': 'Padding on both sides',
  'settings.reading.pageMargin.help':
      'Default 16 dp. Reduce it on small screens, increase it on wide screens.',
  'settings.reading.bodyFont.title': 'Body font',
  'settings.reading.bodyFont.help':
      'System follows the platform sans-serif font; serif suits long-form '
      'reading, sans-serif is closer to web text. The Typography sheet in the '
      'reader can override it per repository or book.',
  'settings.reading.align.title': 'Body alignment',
  'settings.reading.align.help':
      'Left alignment keeps natural spacing; justify aligns both edges, which '
      'suits long plain-text passages.',
  'settings.reading.paragraphSpacing.title': 'Paragraph spacing',
  'settings.reading.paragraphSpacing.subtitle': 'Space between paragraphs',
  'settings.reading.paragraphSpacing.help':
      'Default 0.90 em. Larger values separate paragraphs more.',
  'settings.reading.paragraphIndent.title': 'First-line indent',
  'settings.reading.paragraphIndent.subtitle':
      'Indent for the first line of each paragraph',
  'settings.reading.paragraphIndent.help':
      'Default 0 em (no indent); 2 em is common for Chinese typesetting. Lists, '
      'quotes and footnotes are not indented.',
  'settings.reading.textScale.title': 'Extra text scaling',
  'settings.reading.textScale.subtitle':
      'Scale body text on top of system text scaling',
  'settings.reading.textScale.help':
      'System text scaling always applies and this multiplies it by 0.8–1.6; '
      'the final font size is clamped to 12–48 px to avoid extremes.',
  'settings.reading.engineWeb': 'Web',
  'settings.reading.engineNative': 'Native',
  'settings.reading.behaviorSection': 'Reading behavior',
  'settings.reading.keepScreenOn.title': 'Keep screen on',
  'settings.reading.keepScreenOn.subtitle':
      'Prevent the screen from sleeping while reading',
  'settings.reading.tocNumbering.title': 'TOC chapter numbering',
  'settings.reading.tocNumbering.subtitle':
      'Show hierarchical numbers like 2.1.3 before headings',
  'settings.reading.swipePaging.title': 'Swipe paging',
  'settings.reading.swipePaging.subtitle':
      'Quick horizontal swipe switches to the previous/next article',
  'settings.reading.swipePaging.help':
      'Swipe left or right in the body to move to the previous/next article; '
      'may conflict with horizontal scrolling in tables or code blocks.',
  'settings.reading.wideTable.title': 'Wide tables scroll',
  'settings.reading.wideTable.subtitle': 'Scroll wide tables horizontally',
  'settings.reading.wideTable.help':
      'When on, tables keep their natural width and scroll horizontally past '
      'the screen edge; when off, wide tables wrap automatically.',
  'settings.reading.detailsExpanded.title': 'Expand details by default',
  'settings.reading.detailsExpanded.subtitle':
      'Expand Markdown details blocks unless specified',
  'settings.reading.obsidian.title': 'Obsidian compatibility',
  'settings.reading.obsidian.subtitle':
      'Support [[note]] links, ![[image]] embeds and inline #tags',
  'settings.reading.obsidian.help':
      'When on, renders [[note]] / [[note|alias]] / [[note#heading]] as in-app '
      'links, ![[image.png]] as image embeds, and inline #tags as tappable '
      'tags; the tag page also collects inline #tags. Code blocks, inline code '
      'and raw source are unaffected.',
  'settings.reading.codeSection': 'Code blocks',
  'settings.reading.codeFont.title': 'Code font',
  'settings.reading.codeFont.help':
      'Consolas is the Windows (VS Code) system font; mobile falls back to the '
      'bundled JetBrains Mono when unavailable.',
  'settings.reading.codeLineNumbers.title': 'Code line numbers',
  'settings.reading.codeLineNumbers.subtitle':
      'Show line numbers on the left of code blocks',
  'settings.reading.codeFold.title': 'Fold long code blocks',
  'settings.reading.codeFold.subtitle':
      'Collapse code blocks longer than the threshold by default',
  'settings.reading.codeFoldThreshold.title': 'Code fold threshold',
  'settings.reading.codeFoldThreshold.subtitleOn':
      'Collapse blocks longer than this many lines',
  'settings.reading.codeFoldThreshold.subtitleOff':
      'Turn on long code block folding first',
  'settings.reading.codeFoldThreshold.value': '{count} lines',
  'settings.reading.preview': 'Preview',
  'settings.reading.previewText1':
      'This is a sample paragraph. Font size, line height, margin, font and '
      'alignment update here live, matching the actual reading view.',
  'settings.reading.previewText2':
      'This second paragraph previews paragraph spacing and first-line indent. '
      'Drag the sliders above to see the changes.',

  'settings.appearance.paperSection': 'Reading paper',
  'settings.appearance.paperHelp':
      'Only applies to the reader, code pages and editor; Home and Settings '
      'keep their current look.',
  'settings.appearance.paperLightItem': 'Light · {name}',
  'settings.appearance.paperDarkItem': 'Dark · {name}',
  'settings.appearance.paper.white': 'White paper',
  'settings.appearance.paper.sepia': 'Warm (sepia)',
  'settings.appearance.paper.soft': 'Soft dark',
  'settings.appearance.paper.black': 'Pure black (OLED)',
  'settings.appearance.icon.book': 'Open book',
  'settings.appearance.icon.page': 'Page arrow',
  'settings.appearance.icon.arrow': 'Pulled arrow',
  'settings.appearance.icon.converge': 'Converging arrow',
  'settings.appearance.icon.tray': 'Tray arrow',
  'settings.appearance.iconSection': 'App icon',
  'settings.appearance.iconHelp':
      'The new icon takes effect after the launcher refreshes; some devices '
      'need a launcher restart.',
  'settings.appearance.interactionSection': 'Interaction',
  'settings.appearance.interactionHelp':
      'When on, tapping buttons and list items triggers a clear vibration and '
      'plays a short sound; it is independent of the system haptics / tap '
      'sound switches, and sound may be unavailable in silent mode or at '
      'zero volume.',
  'settings.appearance.tapFeedback.title': 'Tap feedback',
  'settings.appearance.tapFeedback.subtitle':
      'Vibrate and play a sound when tapping buttons',

  'settings.repo.platformSection': 'Default platform',
  'settings.repo.platformHelp':
      'Only affects how short input expands into a full URL; it never limits '
      'pasting any repository URL.',
  'settings.repo.ownerSection': 'Default username',
  'settings.repo.ownerLabel': 'Username',
  'settings.repo.ownerHelp':
      'When empty, only full repository URLs can be pasted; short input '
      '(owner/repo) uses the username to build the URL.',
  'settings.repo.ownerHint': 'e.g. interset-wq',
  'settings.repo.ownerHelper':
      'Tap “Save” or press Enter to apply; the button is disabled when '
      'unchanged.',
  'settings.repo.ownerSaved': 'Saved',
  'settings.repo.silentPull.title': 'Background sync',
  'settings.repo.silentPull.subtitle':
      'Update all repositories in the background at startup',
  'settings.repo.silentPull.help':
      'When on, silently pulls every repository in the background at startup; '
      'off by default. Pull to refresh or use the repository page refresh '
      'button to sync manually at any time.',
  'settings.repo.treeMode.title': 'Tree mode',
  'settings.repo.treeMode.subtitle':
      'Expand folders inline without drilling in',
  'settings.repo.treeMode.help':
      'When on, folders expand and collapse inline on the repository page so '
      'the whole repository fits on one page; when off, folders open level by '
      'level like a file manager.',

  'settings.fileDisplay.hiddenSection': 'Hidden items',
  'settings.fileDisplay.ignoreDefaults.title': 'Hide default ignored items',
  'settings.fileDisplay.ignoreDefaults.subtitle':
      'Dot-prefixed files and folders',
  'settings.fileDisplay.ignoreDefaults.help':
      '.git is always ignored; when on, other dot-prefixed files and folders '
      'are also hidden from repository listings.',
  'settings.fileDisplay.ignoreRules.title': 'Custom ignore rules',
  'settings.fileDisplay.ignoreRules.empty': 'None added',
  'settings.fileDisplay.ignoreRules.countOne': '1 rule',
  'settings.fileDisplay.ignoreRules.count': '{count} rules',
  'settings.fileDisplay.ignoreRules.hint': 'File or folder name, e.g. dist',
  'settings.fileDisplay.ignoreRules.help':
      'Each rule matches exactly one file or folder name; press Enter to add, '
      'tap × on a chip to remove, duplicates are skipped.',

  'settings.data.storageSection': 'Storage',
  'settings.data.pendingReadFailed': 'Could not read pending write-backs',
  'settings.data.noPending': 'No pending write-backs',
  'settings.data.storageTile.title': 'Storage usage',
  'settings.data.storageTile.subtitle':
      'Repositories, mirrors, image cache and metadata',
  'settings.data.pendingTile.title': 'Pending write-backs',
  'settings.data.pendingTile.checking': 'Checking…',
  'settings.data.pendingTile.none': 'No pending write-backs',
  'settings.data.pendingTile.conflicts':
      '{conflicts} conflicts, {count} files pending write-back',
  'settings.data.pendingTile.files': '{count} files pending write-back',
  'settings.data.pendingTile.value': '{count}',
  'settings.data.diagnosticsTile.title': 'Diagnostics log',
  'settings.data.diagnosticsTile.subtitle':
      'View, copy or share recent runtime and error logs',
  'settings.data.diagnosticsTile.value': '{count}',
  'settings.data.clearSearchTile.title': 'Clear search history',
  'settings.data.clearSearchTile.empty': 'No search history',
  'settings.data.clearSearchTile.historyCount':
      '{count} search history entries',
  'settings.data.clearSearchTile.value': '{count}',
  'settings.data.backupSection': 'Backup & restore',
  'settings.data.backupHelp':
      'Backups contain only .meta (reading progress, bookmarks, annotations, '
      'favorites, indexes, book lists) and allowlisted settings; repository '
      'content and local folder authorizations are never included.',
  'settings.data.exportTitle': 'Export backup',
  'settings.data.exportSubtitle':
      'Package metadata and settings as a .zip and share it',
  'settings.data.importTitle': 'Import backup',
  'settings.data.importSubtitle':
      'Merge from a .zip; a snapshot is created automatically before importing',
  'settings.data.autoBackupTitle': 'Weekly auto backup',
  'settings.data.autoBackupOn':
      'On; the first backup will be created at next startup',
  'settings.data.autoBackupLast': 'Last {time} · keeps 5 local copies',
  'settings.data.autoBackupOff':
      'Off (turn on to back up weekly to this device)',
  'settings.data.dangerSection': 'Danger zone',
  'settings.data.clearRecentsTitle': 'Clear reading history',
  'settings.data.clearRecentsChecking': 'Checking…',
  'settings.data.clearRecentsEmpty': 'No records',
  'settings.data.clearRecentsCount': 'Recent reading: {count}',
  'settings.data.clearStarsTitle': 'Clear favorites',
  'settings.data.clearStarsEmpty': 'No favorites',
  'settings.data.clearStarsCount': 'Favorites: {count}',
  'settings.data.autoBackupDone':
      'Created local automatic backup ({count} metadata files)',
  'settings.data.docsDirMissing': 'Could not locate the app data folder',
  'settings.data.exported':
      'Backup exported: {fileName} ({count} metadata files, {size})',
  'settings.data.shareSubject': 'PullRead backup {fileName}',
  'settings.data.shareText': 'PullRead backup: {count} metadata files',
  'settings.data.shareFailed': 'Backup saved, but sharing failed: {error}',
  'settings.data.exportFailed': 'Backup export failed: {error}',
  'settings.data.importFileType': 'PullRead backup (*.zip)',
  'settings.data.pickBackup': 'Choose backup',
  'settings.data.pickerFailed': 'Could not open the file picker: {error}',
  'settings.data.tooLarge':
      'Backup file is too large (over 64 MB); import cancelled',
  'settings.data.readFailed': 'Could not read the backup file: {error}',
  'settings.data.importBody':
      'Reading progress, bookmarks, annotations, favorites and settings from '
      'the backup will be merged: records with the same name are overwritten, '
      'other local records are kept. A local safety snapshot of current '
      'metadata is created before importing. Continue?',
  'settings.data.importContinue': 'Import',
  'settings.data.imported':
      'Imported {metaCount} metadata files and applied {settingsCount} '
      'settings; a pre-import snapshot was saved',
  'settings.data.importFailed': 'Backup import failed: {message}',
  'settings.data.importError': 'Backup import error: {error}',
  'settings.data.clearRecentsBody':
      'Delete all {count} recent reading entries? This cannot be undone.',
  'settings.data.clearRecentsDone': 'Reading history cleared',
  'settings.data.clearStarsBody':
      'Delete all {count} favorite articles from every source? This cannot be '
      'undone.',
  'settings.data.clearStarsDone': 'Favorites cleared',
  'settings.data.clearSearchTitle': 'Clear search history',
  'settings.data.clearSearchBody':
      'Delete all {count} search history entries? This cannot be undone.',
  'settings.data.clearSearchDone': 'Search history cleared',
  'settings.data.pendingDialog.title': 'Pending write-backs',
  'settings.data.pendingDialog.allDone': 'Everything has been written back',
  'settings.data.pendingDialog.conflict':
      '{folder} · source file changed; writing back would overwrite it',
  'settings.data.pendingDialog.retry': 'Retry write-back',
  'settings.data.pendingDialog.overwrite': 'Overwrite with mirror',
  'settings.data.pendingDialog.resultNone': 'No files to write back',
  'settings.data.pendingDialog.resultDone': 'Wrote back {ok} file(s)',
  'settings.data.pendingDialog.resultFailed': 'Write-back failed ({failed})',
  'settings.data.pendingDialog.resultPartial':
      'Wrote back {ok}, failed {failed}',

  'about.packageName': 'Package name',
  'about.appName': 'PullRead',
  'about.licensesTitle': 'Open-source licenses',
  'about.licensesSubtitle': 'Third-party dependencies, libgit2 and fonts',
  'about.licenseTitle': 'Project license',
  'about.homepageTitle': 'Project homepage',
  'about.latestTitle': 'Get the latest version',
  'about.latestSubtitle': 'Download the latest APK from GitHub Releases',
  'about.tagline': 'Clone once. Read, pull, repeat.',

  'settings.recent.section': 'Recently opened',
  'settings.recent.help':
      'Keeps up to {capacity} entries, merged across Git repositories and '
      'local folders by last-opened time; deleted or renamed files are '
      'ignored automatically.',
  'settings.recent.loading': 'Loading…',
  'settings.recent.empty': 'No reading history yet',
  'settings.recent.localSource': 'Local · {name}',

  'settings.diagnostics.exportFailed': 'Could not generate the log file',
  'settings.diagnostics.shareSubject': 'PullRead diagnostics log',
  'settings.diagnostics.shareText': 'PullRead diagnostics log',
  'settings.diagnostics.shareFailed': 'Sharing failed: {error}',
  'settings.diagnostics.copied': 'Diagnostics log copied',
  'settings.diagnostics.clearTitle': 'Clear diagnostics log',
  'settings.diagnostics.clearBody':
      'Delete all diagnostics logs stored on this device? This cannot be '
      'undone.',
  'settings.diagnostics.cleared': 'Diagnostics log cleared',
  'settings.diagnostics.title': 'Diagnostics log',
  'settings.diagnostics.privacy':
      'Logs stay on this device and only leave it when you choose to share '
      'them; common tokens, passwords and URL credentials are redacted '
      'automatically.',
  'settings.diagnostics.share': 'Share log',
  'settings.diagnostics.clear': 'Clear',
  'settings.diagnostics.count': '{count} / {max}',
  'settings.diagnostics.latestFirst': 'latest first',
  'settings.diagnostics.empty': 'No logs yet',

  'storage.title': 'Storage usage',
  'storage.repos.title': 'Repositories',
  'storage.repos.subtitle':
      'Cloned Git repository content; delete individual repositories from '
      'their cards on Home',
  'storage.local.title': 'Local folder mirrors',
  'storage.local.subtitle':
      'Read-only mirrors of authorized folders; remove the entry on Home to '
      'free space',
  'storage.images.title': 'Image cache',
  'storage.images.subtitle':
      'Offline copies of remote images; they reload when online after '
      'clearing',
  'storage.metadata.title': 'Metadata',
  'storage.metadata.subtitle':
      'Reading progress, favorites, file indexes and update markers; clearing '
      'history frees part of it',
  'storage.clear': 'Clear',
  'storage.clearHistory': 'Clear reading history',
  'storage.total': 'Total {size}',
  'storage.images.clearTitle': 'Clear image cache',
  'storage.images.clearBody':
      'Delete all cached remote images ({size})? They will download again '
      'when viewing articles with images.',
  'storage.cleared': 'Cleared',
  'storage.history.clearBody':
      'Clear all “recent reading” records? This cannot be undone.',

  'reader.bookPagerLabel': 'Chapter navigation',
  'reader.embedContent': 'Embedded content',
  'reader.embedContentPrefix': 'Embedded content: ',
  'reader.mermaidRendering': 'Rendering Mermaid diagram…',
  'reader.mermaidDiagram': 'Mermaid diagram',
  'reader.mermaidRenderFailed':
      'Mermaid diagram failed to render; showing source',
  'reader.mermaidLoadFailed': 'Mermaid diagram failed to load; showing source',
  'reader.mermaidNoRender': 'mermaid.js did not export render',
  'reader.mermaidLoadError': 'Could not load mermaid.js',
  'reader.copySource': 'Copy source',
  'reader.copy': 'Copy',
  'reader.copyMermaidSource': 'Copy Mermaid source',
  'reader.copyCode': 'Copy code',
  'reader.copied': 'Copied',
  'reader.alertNote': 'Note',
  'reader.alertTip': 'Tip',
  'reader.alertImportant': 'Important',
  'reader.alertWarning': 'Warning',
  'reader.alertCaution': 'Caution',
  'reader.selectionActions': 'Selection actions',
  'reader.selectionActionLabel': '{action} selection',
  'reader.highlight': 'Highlight',
  'reader.note': 'Note',
  'reader.translate': 'Translate',
  'reader.returnToReference': '↩ Back to reference',
  'reader.returnToReferenceLabel': 'Return to footnote reference',
  'reader.footnoteLabel': 'Footnotes',
  'reader.chapterNavLabel': '{direction}: {title}',
  'reader.coverAlt': 'Cover',
  'reader.imageLoadFailedTitle':
      'Image failed to load (may be offline or link expired)',
  'reader.imageUnavailable': 'Image unavailable',
  'reader.imageUnavailableNamed': 'Image unavailable: {alt}',
  'reader.imageUnavailableHint': 'Image unavailable (offline or link expired)',
  'reader.retrying': 'Retrying…',
  'reader.reloading': 'Reloading…',
  'reader.imageStillFailed':
      'Still could not load; check your network and retry',
  'reader.markdownParseFailed': 'Markdown parse failed: {message}',
  'reader.noteLoadFailed': 'Could not load note (HTTP {status})',
  'reader.openWebFailed': 'Could not open Web reader: {message}',
  'reader.webRenderFailed': 'Web render failed',
  'reader.highlightAdded': 'Highlight added',
  'reader.annotationAdded': 'Annotation added',
  'reader.excerptCopied': 'Excerpt copied',
  'reader.annotationMissing': 'This annotation no longer exists',
  'reader.annotationCopied': 'Annotation copied',
  'reader.annotationDeleted': 'Annotation deleted',
  'reader.linkOutsideRepo': 'Link target is outside this repository',
  'reader.linkMissing': 'Link target not found: {name}',
  'reader.noAppForLink': 'No app on this device can open this link',
  'reader.openLinkFailed': 'Could not open link',

  'annotations.title': 'Annotations',
  'annotations.titleCount': 'Annotations ({count})',
  'annotations.fileMissing':
      'This file no longer exists; you can delete this annotation.',
  'annotations.exportAll': 'Export all annotations',
  'annotations.allTitle': 'All annotations',
  'annotations.emptyTitle': 'No annotations yet',
  'annotations.emptyHint':
      'Long-press text while reading and add a highlight or note from the '
      'selection toolbar to see it here.',

  'bookmarks.title': 'Bookmarks',
  'bookmarks.titleCount': 'Bookmarks ({count})',
  'bookmarks.fileMissing':
      'This file no longer exists; delete this bookmark from the list.',
  'bookmarks.deleted': 'Bookmark deleted',
  'bookmarks.emptyTitle': 'No bookmarks yet',
  'bookmarks.emptyHint':
      'Use “Bookmark this position” in the reader menu to add one here.',

  'tags.title': 'Tags',
  'tags.dirTagsOn': 'Use folder names as tags: on',
  'tags.dirTagsOff': 'Use folder names as tags: off',
  'tags.clearFilter': 'Clear filter',
  'tags.loadFailed': 'Could not load tags: {error}',
  'tags.empty': 'No tags available',
  'tags.emptyWithoutDir':
      'No tags in notes;\nuse “Use folder names as tags” from the top right.',
  'tags.count': '{count} notes with tags',
  'tags.noMatch': 'No notes contain all selected tags',

  'updates.title': 'Update inbox',
  'updates.markAllRead': 'Mark all read',
  'updates.allRead': 'All marked as read',
  'updates.fileMissing': 'File no longer exists; removed its mark',
  'updates.added': 'New',
  'updates.updated': 'Updated',
  'updates.emptyTitle': 'No unread updates',
  'updates.emptyHint':
      'Notes added or changed after a repository pull will appear here.',

  'search.hintTitleOnly': 'Search file names across all sources',
  'search.hintContent': 'Search content across all sources',
  'search.modeContent': 'Content',
  'search.modeTitleOnly': 'Title only',
  'search.allSources': 'All',
  'search.noSources': 'No repositories or local folders yet',
  'search.sourcesHint': 'Search across {count} sources',
  'search.history': 'Search history',
  'search.historyHint': 'Tap a past search to run it; tap ✕ to remove it',
  'search.noFileMatches': 'No matching file names',
  'search.noContentMatches': 'No matching content',
  'search.loadMore': 'Load more ({shown} / {total} shown)',
  'search.matchCount': '{count} matches',

  'imageActions.saveToGallery': 'Save to gallery',
  'imageActions.share': 'Share image',
  'imageActions.copyLink': 'Copy image link',
  'imageActions.copyPath': 'Copy image path',
  'imageActions.linkCopied': 'Image link copied',
  'imageActions.pathCopied': 'Image path copied',
  'imageActions.loadFailed': 'Could not load the image. Please try again.',
  'imageActions.svgSaveUnsupported':
      'Could not convert the SVG for the gallery; use Share instead',
  'imageActions.formatSaveUnsupported':
      'This image format cannot be saved to the gallery; use Share instead',
  'imageActions.saved': 'Saved to the PullRead album',
  'imageActions.permissionDenied': 'Photo access was denied; save failed',
  'imageActions.unsupported':
      'This image format cannot be saved to the gallery; use Share instead',
  'imageActions.saveFailed': 'Save failed. Please try again.',
  'imageActions.openSettings': 'Open Settings',
  'imageActions.shareFailed': 'Share failed: {error}',
  'imageActions.saveShare': 'Save / Share',
  'image.loadFailedRetry': 'Could not load. Tap to retry',

  'file.previewUnsupported': 'Preview is not supported for {extension} files',

  'annotation.color.yellow': 'Yellow',
  'annotation.color.green': 'Green',
  'annotation.color.blue': 'Blue',
  'annotation.color.pink': 'Pink',
  'annotation.highlightColorLabel': '{color} highlight',
  'annotation.noteLabel': 'Note (optional)',
  'annotation.noteHint': 'Write down your thoughts…',
  'annotation.color': 'Color',
  'annotation.detailTitle': 'Annotation · {color}',
  'annotation.noteSheetTitle': 'Annotations in this note · {count}',

  'annotationExport.empty': 'No annotations to export yet',
  'annotationExport.failed': 'Export failed: {error}',
  'annotationExport.titleCount': 'Export annotations · {count}',
  'annotationExport.copyMarkdown': 'Copy as Markdown',
  'annotationExport.copyMarkdownSubtitle':
      'Quotes and notes, ready to paste into any notes app',
  'annotationExport.markdownCopied': 'Annotation Markdown copied',
  'annotationExport.copyJson': 'Copy as JSON',
  'annotationExport.copyJsonSubtitle':
      'Keeps anchors and colors for backup or migration',
  'annotationExport.jsonCopied': 'Annotation JSON copied',
  'annotationExport.shareMarkdown': 'Share Markdown file',
  'annotationExport.shareJson': 'Share JSON backup',
  'annotationExport.shareMarkdownLabel': 'PullRead annotations',
  'annotationExport.shareJsonLabel': 'PullRead annotations backup',

  'reader.addAnnotation': 'Add annotation',
  'reader.noBookmarksHint':
      'No bookmarks in this note yet: use “Bookmark this position” in the '
      'menu to save your place',
  'reader.readFailedMessage':
      'Could not read file: {message} ({reason})\n{path}',
  'reader.contentNotReady': 'Content is still loading',
  'reader.markdownSource': 'Markdown source',
  'reader.plainText': 'Plain text',
  'reader.copiedPlainText': 'Copied full text (plain text)',
  'reader.copiedMarkdown': 'Copied full text (Markdown)',
  'reader.mermaidExportFailed':
      'Could not export the diagram. Please try again.',
  'reader.mermaidTitle': 'Diagram',
  'reader.mermaidSaveShare': 'Save or share',
  'reader.firstNote': 'Already at the first note',
  'reader.lastNote': 'Already at the last note',

  'translate.title': 'Translate excerpt',
  'translate.copyExcerpt': 'Copy excerpt',
  'translate.openBrowser': 'Translate in browser',

  'code.edit': 'Edit',
  'code.save': 'Save',
  'code.closeFind': 'Close find',
  'code.outline': 'Outline',
  'code.find': 'Find',
  'code.disableWrap': 'Disable line wrap',
  'code.enableWrap': 'Enable line wrap',
  'code.readFailed': 'Could not read file: {error}',
  'code.first5Mb': 'First 5 MB',
  'code.lfsBannerWithSize':
      'This is a Git LFS pointer file: the actual content ({size} bytes) was '
      'not downloaded with the repository and is unavailable offline; the '
      'pointer text is shown below. On a computer, run '
      'git lfs install && git lfs pull to fetch the real file.',
  'code.lfsBanner':
      'This is a Git LFS pointer file: the actual content was not downloaded '
      'with the repository and is unavailable offline; the pointer text is '
      'shown below. On a computer, run git lfs install && git lfs pull to '
      'fetch the real file.',
  'code.truncatedBanner':
      'File too large ({size}); showing only the first 5 MB',
  'code.noSymbols': 'No navigable symbols found',
  'code.copiedLines': 'Copied lines {start}–{end}',
  'code.copySelectedLines': 'Copy selected lines',
  'code.shareSelectedLines': 'Share selected lines',
  'code.cancelSelection': 'Cancel selection',
  'code.noMatches': 'No matches',
  'code.findInCode': 'Find in code',
  'code.previousMatch': 'Previous match',
  'code.nextMatch': 'Next match',
  'code.lineCount': '{count} lines',
  'code.findReplace': 'Find and replace',
  'code.preview': 'Preview',
  'code.caseSensitive': 'Match case',
  'code.replaceHint': 'Replace with',
  'code.replace': 'Replace',
  'code.replaceAll': 'Replace all',
  'code.replacedCount': 'Replaced {count} occurrences',
  'code.saved': 'Saved',
  'code.mirrorSavedSourceFailed':
      'Mirror saved, but writing back to the original folder failed; '
      'recorded and can be retried in Settings',
  'code.writeBackFailed':
      'Failed to write back to the original folder: {error} '
      '(recorded; can be retried in Settings)',
  'code.unsavedTitle': 'Unsaved changes',
  'code.unsavedBody':
      'Your changes have not been saved and will be lost if you leave.',
  'code.keepEditing': 'Keep editing',
  'code.discard': 'Discard',
  'code.saveAndLeave': 'Save and leave',

  'books.createTitle': 'Create ebook',
  'books.createHint':
      'Browse the repository tree and select notes or whole folders '
      '(folders include all supported documents recursively)',
  'books.selectedCount': '{count} chapters selected',
  'books.createButton': 'Create ebook ({selected})',
  'books.selectFirst': 'Select notes or folders first',
  'books.scanning': 'Scanning repository documents…',
  'books.noSupportedDocs': 'No supported documents in this repository',
  'books.docCount': '{count} docs',
  'books.bookTitle': 'Book title',
  'books.create': 'Create',
  'books.createFailed':
      'Could not create: the book list file could not be written',
  'books.renameChapter': 'Rename chapter',
  'books.confirm': 'OK',
  'books.addChapters': 'Add chapters',
  'books.alreadyAdded': 'In book',
  'books.addCount': 'Add {count} chapters',
  'books.deleteEbook': 'Delete ebook',
  'books.deleteEbookBody':
      'Only the book list will be deleted; no files in the repository are '
      'removed. Delete?',
  'books.deleteFailed':
      'Could not delete: the book list file could not be written',
  'books.noChaptersPreview': '(No chapters yet)',
  'books.sidebarCopied': 'Sidebar content copied',
  'books.editEbook': 'Edit ebook',
  'books.viewTocFile': 'View contents file',
  'books.labelSource': 'Source',
  'books.loadingFiles': 'Reading file list…',
  'books.noMarkdownFiles': 'No Markdown files in this source',
  'books.chaptersHint':
      '{count} chapters · tap a title to rename; ⋮ to reorder or change level',
  'books.emptyChaptersHint': 'No chapters yet; tap + to add',
  'books.chapterActions': 'Chapter actions',
  'books.rename': 'Rename',

  'annotationExport.docTitle': 'PullRead annotations',
  'annotationExport.docTitleWith': 'PullRead annotations · {title}',
  'annotationExport.exportedLineOne': '_Exported {when} · 1 annotation_',
  'annotationExport.exportedLine': '_Exported {when} · {count} annotations_',
  'annotationExport.notePrefix': '**Note:** {note}',
  'annotationExport.highlight.yellow': 'Yellow highlight',
  'annotationExport.highlight.green': 'Green highlight',
  'annotationExport.highlight.blue': 'Blue highlight',
  'annotationExport.highlight.pink': 'Pink highlight',

  'lfs.noticeTitle': '**Git LFS pointer file**',
  'lfs.noticeBody':
      'This file only stores a Git LFS pointer; the actual file content was not '
      'cloned with the repository and cannot be read offline. On a computer, run '
      '`git lfs install && git lfs pull` to fetch the real file.',
  'lfs.noticeSize': 'Original file size: {size} bytes',
  'lfs.noticeOid': 'OID: `{oid}`',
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
      'Unsupported repository URL: use an https:// or http:// repository '
      'address; enter a Token for private repositories',
  'sync.error.authWithCredential':
      'Could not access repository: authentication failed or permission '
      'denied. Check that the Token is valid and not expired, or re-enter the '
      'private repository credential',
  'sync.error.auth':
      'Could not access repository: this repository may require sign-in or you '
      'may not have permission. Turn on “Private repository” and enter a Token '
      'when adding the repository, or check that the Token is valid',
  'sync.error.notFoundWithCredential':
      'Remote repository not found or access denied: check the repository URL, '
      'Token permissions and whether the Token’s account can access this '
      'repository',
  'sync.error.notFound':
      'Remote repository not found or is private: check the repository URL; '
      'for private repositories, enter a Token when adding the repository',
  'sync.error.readRefs':
      'Could not read remote references: check the repository URL; private '
      'repositories require a valid Token',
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
};
