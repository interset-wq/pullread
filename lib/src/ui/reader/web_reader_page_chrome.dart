part of 'web_reader_page.dart';

extension _WebReaderPageChrome on _WebReaderPageState {
  Future<void> _showReaderTypographySheet() async {
    await showReaderTypographySheet(
      context,
      repoRoot: widget.repoRoot,
      bookKey: _bookTypographyKey,
      onChanged: _sendAppearance,
    );
    if (mounted) _updateUi(() {});
  }

  void _toggleFind() {
    if (_findOpen) {
      _closeFind();
      return;
    }
    _updateUi(() => _findOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _findFocus.requestFocus();
    });
  }

  void _closeFind() {
    _findDebounce?.cancel();
    _findController.clear();
    unawaited(_evaluate('window.reader && window.reader.clearFind()'));
    _updateUi(() {
      _findOpen = false;
      _findTotal = 0;
      _findIndex = 0;
    });
  }

  void _onFindChanged(String value) {
    _findDebounce?.cancel();
    _findDebounce = Timer(const Duration(milliseconds: 220), () {
      final query = value.trim();
      if (query.isEmpty) {
        unawaited(_evaluate('window.reader && window.reader.clearFind()'));
        if (mounted) {
          _updateUi(() {
            _findTotal = 0;
            _findIndex = 0;
          });
        }
        return;
      }
      unawaited(
        _evaluate('window.reader && window.reader.find(${jsonEncode(query)})'),
      );
    });
  }

  void _findNext(int direction) {
    unawaited(_evaluate('window.reader && window.reader.findNext($direction)'));
  }

  Future<void> _showToc() async {
    if (_toc.isEmpty) {
      _hint('这篇文档没有标题');
      return;
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final theme = Theme.of(context);
        final height = MediaQuery.sizeOf(context).height * 0.72;
        return SafeArea(
          child: SizedBox(
            height: height,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    '目录 · ${_toc.length} 项',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _toc.length,
                    itemBuilder: (context, index) {
                      final item = _toc[index];
                      final indent = (item.level - 1).clamp(0, 5) * 14.0;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.only(
                          left: 20 + indent,
                          right: 16,
                        ),
                        title: Text(
                          item.text.isEmpty ? '未命名标题' : item.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: item.level <= 2
                                ? FontWeight.w600
                                : FontWeight.w400,
                            fontSize: item.level <= 2 ? null : 13.5,
                          ),
                        ),
                        onTap: () => Navigator.pop(context, item.id),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null) {
      await _evaluate(
        'window.reader && window.reader.scrollToId(${jsonEncode(selected)})',
      );
    }
  }

  void _onMenu(String value) {
    switch (value) {
      case 'bookToc':
        unawaited(_evaluate('window.reader && window.reader.toggleSidebar()'));
      case 'bookSearch':
        unawaited(_evaluate('window.reader && window.reader.openSearch()'));
      case 'find':
        _toggleFind();
      case 'star':
        _toggleStar();
      case 'raw':
        _openRawSource();
      case 'font':
        unawaited(_showFontSheet());
      case 'typography':
        unawaited(_showReaderTypographySheet());
      case 'bookmark':
        _addBookmark();
      case 'bookmarks':
        unawaited(_showBookmarksSheet());
      case 'annotations':
        unawaited(_showNoteAnnotationsSheet());
      case 'copy':
        unawaited(_copyWithChoice());
      case 'card':
        unawaited(_exportShareCard());
      case 'edit':
        unawaited(_openEditor());
      case 'native':
        _openNativeReader();
      case 'reload':
        _reload();
      case 'top':
        _scrollToTop();
      case 'dir':
        _openRepoDir();
      case 'close':
        Navigator.pop(context);
    }
  }

  List<PopupMenuEntry<String>> _menuItems(BuildContext context) {
    final theme = Theme.of(context);
    final detailStyle = TextStyle(
      fontSize: 12.5,
      color: theme.colorScheme.onSurfaceVariant,
    );
    PopupMenuItem<String> header(String text) => PopupMenuItem<String>(
      enabled: false,
      height: 32,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 1.5,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    PopupMenuItem<String> tile(
      String value,
      IconData icon,
      String label, {
      String? detail,
    }) => PopupMenuItem<String>(
      value: value,
      height: 48,
      child: Row(
        children: [
          Icon(icon, size: 17),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          if (detail != null) Text(detail, style: detailStyle),
        ],
      ),
    );
    return [
      header('阅读'),
      if (_bookMode) ...[
        tile('bookToc', Icons.library_books_outlined, '书目录'),
        tile('bookSearch', Icons.manage_search, '全书搜索'),
      ],
      tile('find', Icons.search, '查找'),
      tile(
        'star',
        _starred ? Icons.star_rounded : Icons.star_outline_rounded,
        _starred ? '取消收藏' : '收藏',
      ),
      tile('raw', Icons.code, '原文源码'),
      tile(
        'font',
        Icons.format_size,
        '字号',
        detail: '${AppPrefs.instance?.readingFontSize.round() ?? 16} dp',
      ),
      tile(
        'typography',
        Icons.text_format,
        '排版',
        detail: ReaderFontFamily.label(_resolvedTypography().fontFamily),
      ),
      header('导航'),
      tile('top', Icons.vertical_align_top, '从头读'),
      tile('dir', Icons.folder_outlined, '所在目录'),
      header('书签'),
      tile('bookmark', Icons.bookmark_add_outlined, '在此处加书签'),
      tile(
        'bookmarks',
        Icons.bookmark_outline,
        '书签列表',
        detail: '${_noteBookmarks.length}',
      ),
      header('批注'),
      tile(
        'annotations',
        Icons.highlight_alt,
        '本文批注',
        detail: '$_noteAnnotationCount',
      ),
      header('导出与分享'),
      tile('copy', Icons.copy_outlined, '复制全文', detail: 'MD / 纯文本'),
      if (_isLocalMirrorMd) tile('edit', Icons.edit_outlined, '编辑'),
      tile('card', Icons.ios_share_outlined, '分享卡片'),
      header('渲染'),
      if (!_bookMode) tile('native', Icons.memory, '原生渲染', detail: '分屏 / 回退'),
      tile('reload', Icons.refresh, '重新加载'),
      tile('close', Icons.arrow_back, '返回'),
    ];
  }
}
