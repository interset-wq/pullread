part of 'home_feed.dart';

// ── 展示组件 ────────────────────────────────────────────────────────────────

/// 小节头：标题 + 右侧「全部 ›」。
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final action = actionLabel ?? context.s('home.seeAll');
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                color: tokens.section,
                letterSpacing: 0.02,
              ),
            ),
          ),
          if (onAction != null)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  action,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.green,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 手机「继续阅读」细分隔线行（无卡片）。
class HomeContinueRow extends StatelessWidget {
  const HomeContinueRow({
    super.key,
    required this.title,
    required this.repo,
    required this.fraction,
    required this.onTap,
  });

  final String title;
  final String repo;
  final double fraction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final strings = context.strings;
    final percent = (fraction * 100).round();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: tokens.heroDivider)),
          ),
          child: Row(
            children: [
              Icon(Icons.play_circle_outline, size: 38, color: tokens.green),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings(
                        'home.continueReadingProgress',
                        args: {'repo': repo, 'percent': percent},
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 0.06,
                        color: tokens.section,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: tokens.title,
                      ),
                    ),
                    const SizedBox(height: 7),
                    _ProgressBar(
                      fraction: fraction,
                      height: 3,
                      track: tokens.heroDivider,
                      fill: tokens.green,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.chevron_right, size: 18, color: tokens.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// 平板「继续阅读」大 hero 卡（少内容态的视觉主体）。
class HomeContinueHero extends StatelessWidget {
  const HomeContinueHero({
    super.key,
    required this.title,
    required this.repo,
    required this.fraction,
    required this.onTap,
    this.headingIndex,
    this.remainingMinutes,
    this.compact = false,
  });

  final String title;
  final String repo;
  final double fraction;
  final VoidCallback onTap;
  final int? headingIndex;
  final int? remainingMinutes;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final strings = context.strings;
    final percent = (fraction * 100).round();
    final position = headingIndex == null
        ? strings('home.readPercent', args: {'percent': percent})
        : strings(
            'home.lastAtSection',
            args: {'section': headingIndex! + 1, 'percent': percent},
          );
    final playSize = compact ? 54.0 : 64.0;
    return Material(
      color: tokens.card,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 20, vertical: 18)
              : const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tokens.border),
          ),
          child: Row(
            children: [
              Container(
                width: playSize,
                height: playSize,
                decoration: BoxDecoration(
                  color: tokens.greenTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: compact ? 28 : 32,
                  color: tokens.green,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings('home.continueReadingRepo', args: {'repo': repo}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 11.5 : 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.06,
                        color: tokens.green,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 17 : 21,
                        fontWeight: FontWeight.w700,
                        color: tokens.title,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _ProgressBar(
                      fraction: fraction,
                      height: 5,
                      track: tokens.heroDivider,
                      fill: tokens.green,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            position,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: tokens.meta),
                          ),
                        ),
                        if (!compact)
                          Text(
                            strings(
                              'home.readPercent',
                              args: {'percent': percent},
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.green,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!compact && remainingMinutes != null) ...[
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        strings('home.remainingApprox'),
                        style: TextStyle(fontSize: 13, color: tokens.section),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '$remainingMinutes',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: tokens.green,
                            ),
                          ),
                          Text(
                            ' ${strings('home.minuteUnit')}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.green,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 手机「最近阅读」细分隔线行。
class HomeRecentRow extends StatelessWidget {
  const HomeRecentRow({
    super.key,
    required this.title,
    required this.repo,
    required this.onTap,
  });

  final String title;
  final String repo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: tokens.divider)),
          ),
          child: Row(
            children: [
              Icon(Icons.schedule, size: 19, color: tokens.section),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: title,
                        style: TextStyle(
                          fontSize: 14.5,
                          color: tokens.secondary,
                        ),
                      ),
                      TextSpan(
                        text: ' · $repo',
                        style: TextStyle(fontSize: 14.5, color: tokens.meta),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 仓库白卡：monogram + 标题（置顶角标）+ 元信息 + ⋮ + 箭头。
class HomeRepoCard extends StatelessWidget {
  const HomeRepoCard({
    super.key,
    required this.name,
    required this.pinned,
    required this.onTap,
    required this.onTogglePin,
    required this.onDelete,
    this.source,
    this.lastOpened,
    this.syncedAt,
    this.fileCount,
    this.large = false,
    this.syncIssue,
    this.syncIssueConflict = false,
  });

  final String name;
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final VoidCallback onDelete;
  final String? source;
  final String? lastOpened;
  final DateTime? syncedAt;
  final int? fileCount;
  final bool large;

  /// Localized warning shown when the last sync failed or diverged.
  final String? syncIssue;
  final bool syncIssueConflict;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final strings = context.strings;
    final last = lastOpened;
    final fileName = last == null ? null : homeFileBase(last);
    final subtitleParts = <String>[
      if (syncedAt != null)
        strings(
          'home.syncedAt',
          args: {'time': homeRelativeTime(syncedAt!, strings)},
        ),
      if (fileName != null)
        strings('home.recentFile', args: {'file': fileName}),
    ];
    return Material(
      color: tokens.card,
      borderRadius: BorderRadius.circular(large ? 20 : 16),
      child: InkWell(
        borderRadius: BorderRadius.circular(large ? 20 : 16),
        onTap: onTap,
        child: Container(
          padding: large
              ? const EdgeInsets.symmetric(horizontal: 22, vertical: 20)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(large ? 20 : 16),
            border: Border.all(color: tokens.border),
          ),
          child: Row(
            children: [
              HomeMonogram(label: homeMonogram(name), size: large ? 56 : 40),
              SizedBox(width: large ? 18 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: large ? 19 : 15.5,
                              fontWeight: large
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: tokens.title,
                            ),
                          ),
                        ),
                        if (pinned) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.push_pin,
                            size: large ? 14 : 12,
                            color: tokens.pin,
                          ),
                        ],
                      ],
                    ),
                    if (large) ...[
                      if ((source ?? '').isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          [
                            source!,
                            if (fileCount != null)
                              strings(
                                'home.fileCount',
                                args: {'count': fileCount},
                              ),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: tokens.meta),
                        ),
                      ],
                      if (syncedAt != null || fileName != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (syncedAt != null) ...[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: tokens.green,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                strings(
                                  'home.synced',
                                  args: {
                                    'time': homeRelativeTime(
                                      syncedAt!,
                                      strings,
                                    ),
                                  },
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.green,
                                ),
                              ),
                            ],
                            if (syncedAt != null && fileName != null)
                              const SizedBox(width: 16),
                            if (fileName != null)
                              Flexible(
                                child: Text(
                                  strings(
                                    'home.lastReadFile',
                                    args: {'file': fileName},
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.section,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ] else if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitleParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: tokens.meta),
                      ),
                    ],
                    if (syncIssue != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(
                            syncIssueConflict
                                ? Icons.sync_problem
                                : Icons.error_outline,
                            size: 14,
                            color: tokens.red,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              syncIssue!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: tokens.red,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              PopupMenuButton<String>(
                tooltip: strings('common.moreActions'),
                icon: Icon(Icons.more_vert, size: 20, color: tokens.section),
                onSelected: (value) {
                  switch (value) {
                    case 'pin':
                      onTogglePin();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'pin',
                    child: Row(
                      children: [
                        Icon(Icons.push_pin_outlined, size: 20),
                        SizedBox(width: 12),
                        Text(
                          strings(pinned ? 'home.unpinRepo' : 'home.pinRepo'),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, size: 20, color: tokens.red),
                        SizedBox(width: 12),
                        Text(
                          strings('home.deleteRepo'),
                          style: TextStyle(color: tokens.red),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Icon(Icons.chevron_right, size: 17, color: tokens.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// 本地文件夹白卡：绿 tint 图标章 + ⋮（刷新/移除）+ 箭头。
class HomeLocalCard extends StatelessWidget {
  const HomeLocalCard({
    super.key,
    required this.name,
    required this.onTap,
    required this.onRefresh,
    required this.onRemove,
    this.fileCount,
  });

  final String name;
  final VoidCallback onTap;
  final VoidCallback onRefresh;
  final VoidCallback onRemove;
  final int? fileCount;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final strings = context.strings;
    return Material(
      color: tokens.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.border),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tokens.greenTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.folder_open, size: 22, color: tokens.green),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.title,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      fileCount == null
                          ? strings('home.localFolder')
                          : strings(
                              'home.localFolderCount',
                              args: {'count': fileCount},
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: tokens.meta),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              PopupMenuButton<String>(
                tooltip: strings('common.moreActions'),
                icon: Icon(Icons.more_vert, size: 20, color: tokens.section),
                onSelected: (value) {
                  switch (value) {
                    case 'refresh':
                      onRefresh();
                    case 'remove':
                      onRemove();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'refresh',
                    child: Row(
                      children: [
                        Icon(Icons.sync, size: 20),
                        SizedBox(width: 12),
                        Text(strings('home.refreshMirror')),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'remove',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, size: 20, color: tokens.red),
                        SizedBox(width: 12),
                        Text(
                          strings('home.removeFolder'),
                          style: TextStyle(color: tokens.red),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Icon(Icons.chevron_right, size: 17, color: tokens.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opened-files folder card: files opened from other apps are kept here.
class HomeOpenedFilesCard extends StatelessWidget {
  const HomeOpenedFilesCard({
    super.key,
    required this.fileCount,
    required this.onTap,
  });

  final int fileCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final strings = context.strings;
    return Material(
      color: tokens.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.border),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tokens.greenTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.file_open_outlined,
                  size: 22,
                  color: tokens.green,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      strings('loose.folderTitle'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.title,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      fileCount > 0
                          ? strings(
                              'loose.folderCount',
                              args: {'count': fileCount},
                            )
                          : strings('loose.folderEmpty'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: tokens.meta),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 17, color: tokens.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// 本地 Tab 的虚线「添加本地文件夹」卡（唯一添加入口）。
class HomeAddLocalCard extends StatelessWidget {
  const HomeAddLocalCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: CustomPaint(
          painter: _DashedBorderPainter(color: tokens.border),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: tokens.greenTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.create_new_folder_outlined,
                    size: 21,
                    color: tokens.green,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.s('home.addLocalFolder'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: tokens.secondary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Markdown / Notebook',
                        style: TextStyle(fontSize: 12, color: tokens.meta),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.add, size: 20, color: tokens.green),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
