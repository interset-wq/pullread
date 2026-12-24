import 'dart:async';

import 'package:flutter/material.dart';

import '../i18n/app_strings.dart';
import '../notes/file_artifact.dart';
import '../notes/note_scanner.dart';
import '../utils/dir_size.dart';
import 'artifact_icon.dart';
import 'artifact_platform.dart';
import 'hex_view.dart';

/// PDF、Office、音视频和其他二进制资产的只读查看页。
///
/// 打开时尝试交给系统查看器（Android Intent / iOS QuickLook）；系统没有
/// 可用查看器或失败时，保留分页十六进制预览作为回退。文件始终只读，
/// 原生侧只把缓存副本交给查看器。
class ArtifactViewerPage extends StatefulWidget {
  const ArtifactViewerPage({required this.note, super.key});

  final NoteFile note;

  @override
  State<ArtifactViewerPage> createState() => _ArtifactViewerPageState();
}

enum _ArtifactNotice { noViewer, platformUnsupported, failed }

class _ArtifactViewerPageState extends State<ArtifactViewerPage> {
  bool _opening = false;
  _ArtifactNotice? _notice;
  String? _noticeError;

  String get _fileName => widget.note.relativePath.split('/').last;

  String get _mimeType => mimeTypeForExtension(widget.note.extension);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openWithSystem());
    });
  }

  Future<void> _openWithSystem() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _notice = null;
      _noticeError = null;
    });
    final result = await openArtifactWithSystemViewer(
      path: widget.note.absolutePath,
      fileName: _fileName,
      mimeType: _mimeType,
    );
    if (!mounted) return;
    setState(() {
      _opening = false;
      switch (result.status) {
        case ArtifactOpenStatus.opened:
          _notice = null;
          _noticeError = null;
        case ArtifactOpenStatus.noViewer:
          _notice = _ArtifactNotice.noViewer;
          _noticeError = null;
        case ArtifactOpenStatus.unsupported:
          _notice = _ArtifactNotice.platformUnsupported;
          _noticeError = null;
        case ArtifactOpenStatus.failed:
          _notice = _ArtifactNotice.failed;
          _noticeError = result.error;
      }
    });
  }

  Widget _buildSummary(ThemeData theme) {
    final strings = context.strings;
    final extension = widget.note.extension;
    final formatLabel = extension.isEmpty
        ? strings('artifact.unknownFormat')
        : extension.substring(1).toUpperCase();
    final meta = strings(
      'artifact.metaLine',
      args: {
        'format': formatLabel,
        'size': formatBytes(widget.note.sizeBytes),
        'mime': _mimeType,
      },
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    artifactIconForExtension(extension),
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('artifact-open-external'),
              onPressed: _opening ? null : _openWithSystem,
              icon: _opening
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.open_in_new),
              label: Text(
                strings(
                  _opening ? 'artifact.opening' : 'artifact.openWithSystem',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotice(ThemeData theme) {
    final notice = _notice;
    if (notice == null) return const SizedBox.shrink();
    final strings = context.strings;
    final (
      IconData icon,
      String text,
      Color background,
      Color foreground,
    ) = switch (notice) {
      _ArtifactNotice.noViewer => (
        Icons.info_outline,
        strings('artifact.noViewer'),
        theme.colorScheme.secondaryContainer,
        theme.colorScheme.onSecondaryContainer,
      ),
      _ArtifactNotice.platformUnsupported => (
        Icons.info_outline,
        strings('artifact.platformUnsupported'),
        theme.colorScheme.secondaryContainer,
        theme.colorScheme.onSecondaryContainer,
      ),
      _ArtifactNotice.failed => (
        Icons.error_outline,
        strings(
          'artifact.openFailed',
          args: {'error': _noticeError ?? strings('artifact.unknownError')},
        ),
        theme.colorScheme.errorContainer,
        theme.colorScheme.onErrorContainer,
      ),
    };
    return Container(
      key: const ValueKey('artifact-notice'),
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(_fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const ValueKey('artifact-open-external-appbar'),
            tooltip: strings('artifact.openWithSystem'),
            icon: const Icon(Icons.open_in_new),
            onPressed: _opening ? null : _openWithSystem,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildSummary(theme),
          _buildNotice(theme),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
            child: Row(
              children: [
                Icon(
                  Icons.data_object,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  strings('artifact.hexPreview'),
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
          ),
          Expanded(child: HexView(path: widget.note.absolutePath)),
        ],
      ),
    );
  }
}
