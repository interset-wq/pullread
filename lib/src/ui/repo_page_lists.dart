part of 'repo_page.dart';

/// 仓库页条目列表：空目录、搜索结果、树模式与经典目录模式。
extension _RepoPageLists on _RepoPageState {
  Widget _buildRepoEntries(
    BuildContext context,
    ThemeData theme, {
    required AppStrings strings,
    required bool searching,
    required bool treeMode,
    required bool isEmpty,
    required List<String> dirs,
    required List<_TreeEntry>? entries,
    required List<NoteFile> notes,
  }) {
    return RefreshIndicator(
      onRefresh: _pull,
      child: isEmpty
          ? ListView(
              children: [
                const SizedBox(height: 120),
                // 首次扫描（无缓存）时显示进度，而不是误报「这里没有文件」
                Center(
                  child: _allNotes == null
                      ? const CircularProgressIndicator()
                      : Text(strings('repo.emptyFolder')),
                ),
              ],
            )
          : searching
          // 搜索模式：扁平结果列表，显示相对路径
          ? ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                for (final note in notes)
                  ListTile(
                    selected: _selectedNote?.absolutePath == note.absolutePath,
                    dense: true,
                    minVerticalPadding: 4,
                    leading: _noteIcon(note, theme),
                    title: Text(
                      '${note.fileName}${note.extension}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    subtitle: Text(
                      note.relativePath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: _fileTrailing(note, theme),
                    onTap: () => _openFile(note),
                    onLongPress: () => _onNoteLongPress(note),
                  ),
              ],
            )
          // 树模式（设置开关开启时）：就地展开/折叠的目录树
          : treeMode
          ? ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                for (final entry in entries!)
                  if (entry.isDir)
                    ListTile(
                      dense: true,
                      minVerticalPadding: 4,
                      contentPadding: EdgeInsets.only(
                        left: 16 + entry.depth * 20.0,
                        right: 16,
                      ),
                      leading: Icon(
                        _expandedDirs.contains(entry.dirRel)
                            ? Icons.folder_open_outlined
                            : Icons.folder_outlined,
                        color: theme.colorScheme.primary,
                        size: 22,
                      ),
                      title: Text(
                        entry.name!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      trailing: Icon(
                        _expandedDirs.contains(entry.dirRel)
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      onTap: () => _setStateInPart(() {
                        if (!_expandedDirs.remove(entry.dirRel!)) {
                          _expandedDirs.add(entry.dirRel!);
                        }
                      }),
                    )
                  else if (entry.isEmptyPlaceholder)
                    Padding(
                      padding: EdgeInsets.only(
                        left: 16 + entry.depth * 20.0 + 46,
                        top: 6,
                        bottom: 6,
                      ),
                      child: Text(
                        strings('repo.emptyDir'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    ListTile(
                      selected:
                          _selectedNote?.absolutePath ==
                          entry.note!.absolutePath,
                      dense: true,
                      minVerticalPadding: 4,
                      // 与同层目录行同缩进（不再额外 +22，
                      // 保证"目录与文件混排"时左侧对齐）
                      contentPadding: EdgeInsets.only(
                        left: 16 + entry.depth * 20.0,
                        right: 16,
                      ),
                      leading: _noteIcon(entry.note!, theme),
                      title: Text(
                        '${entry.note!.fileName}${entry.note!.extension}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      trailing: _fileTrailing(entry.note!, theme),
                      onTap: () => _openFile(entry.note!),
                      onLongPress: () => _onNoteLongPress(entry.note!),
                    ),
              ],
            )
          // 经典模式（默认）：点目录进入下一页，
          // 类似文件资源管理器；目录保留独立路由
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                for (final name in dirs)
                  ListTile(
                    dense: true,
                    minVerticalPadding: 4,
                    leading: Icon(
                      Icons.folder_outlined,
                      color: theme.colorScheme.primary,
                      size: 22,
                    ),
                    title: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => RepoPage(
                          repoDir: widget.repoDir,
                          subPath: widget.subPath.isEmpty
                              ? name
                              : '${widget.subPath}/$name',
                        ),
                      ),
                    ),
                  ),
                for (final note in notes)
                  ListTile(
                    selected: _selectedNote?.absolutePath == note.absolutePath,
                    dense: true,
                    minVerticalPadding: 4,
                    leading: Icon(
                      note.isBinaryArtifact
                          ? artifactIconForExtension(note.extension)
                          : note.isMarkdown
                          ? Icons.description_outlined
                          : note.isImage
                          ? Icons.image_outlined
                          : Icons.code_outlined,
                      color: note.isMarkdown
                          ? theme.colorScheme.onSurfaceVariant
                          : note.isImage
                          ? theme.colorScheme.tertiary
                          : theme.colorScheme.secondary,
                      size: 22,
                    ),
                    title: Text(
                      '${note.fileName}${note.extension}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    trailing: _fileTrailing(note, theme),
                    onTap: () => _openFile(note),
                    onLongPress: () => _onNoteLongPress(note),
                  ),
              ],
            ),
    );
  }
}

Widget _noteIcon(NoteFile note, ThemeData theme) => Icon(
  note.isBinaryArtifact
      ? artifactIconForExtension(note.extension)
      : note.isMarkdown
      ? Icons.description_outlined
      : note.isImage
      ? Icons.image_outlined
      : Icons.code_outlined,
  color: note.isMarkdown
      ? theme.colorScheme.onSurfaceVariant
      : note.isImage
      ? theme.colorScheme.tertiary
      : theme.colorScheme.secondary,
  size: 22,
);
