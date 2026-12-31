import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../i18n/app_strings.dart';
import '../notes/file_artifact.dart';
import 'code_font.dart';

/// 十六进制预览每页读取的字节数（256 行，避免一次把大文件读进内存）。
const int kHexPageBytes = 4 * 1024;

/// 分页十六进制查看器：按需读取任意大小的二进制文件，显示偏移、十六进制
/// 字节与 ASCII 列，并支持上一页/下一页。
class HexView extends StatefulWidget {
  const HexView({required this.path, this.pageSize = kHexPageBytes, super.key});

  final String path;
  final int pageSize;

  @override
  State<HexView> createState() => _HexViewState();
}

class _HexViewState extends State<HexView> {
  int _page = 0;
  int _totalBytes = 0;
  Uint8List _bytes = Uint8List(0);
  bool _loading = true;
  bool _loaded = false;
  String? _error;
  int _loadSeq = 0;

  int get _pageCount => _totalBytes <= 0
      ? 1
      : (_totalBytes + widget.pageSize - 1) ~/ widget.pageSize;

  @override
  void initState() {
    super.initState();
    unawaited(_load(0));
  }

  @override
  void didUpdateWidget(covariant HexView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.pageSize != widget.pageSize) {
      _page = 0;
      _totalBytes = 0;
      _bytes = Uint8List(0);
      _loaded = false;
      _loading = true;
      _error = null;
      unawaited(_load(0));
    }
  }

  Future<void> _load(int page) async {
    final seq = ++_loadSeq;
    try {
      final file = File(widget.path);
      final total = await file.length();
      final pages = total <= 0
          ? 1
          : (total + widget.pageSize - 1) ~/ widget.pageSize;
      final target = page.clamp(0, pages - 1);
      final start = target * widget.pageSize;
      final length = total <= 0 ? 0 : math.min(widget.pageSize, total - start);
      Uint8List bytes = Uint8List(0);
      if (length > 0) {
        final raf = await file.open();
        try {
          await raf.setPosition(start);
          final raw = Uint8List(length);
          var read = 0;
          while (read < length) {
            final chunk = await raf.read(length - read);
            if (chunk.isEmpty) break;
            raw.setRange(read, read + chunk.length, chunk);
            read += chunk.length;
          }
          bytes = read == length ? raw : Uint8List.sublistView(raw, 0, read);
        } finally {
          await raf.close();
        }
      }
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _page = target;
        _totalBytes = total;
        _bytes = bytes;
        _loaded = true;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _goToPage(int page) {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_load(page));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            strings('artifact.readFailed', args: {'error': error}),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    if (!_loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_totalBytes == 0) {
      return Center(
        child: Text(
          strings('artifact.emptyFile'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final pages = _pageCount;
    final start = _page * widget.pageSize;
    final endOffset = _bytes.isEmpty ? start : start + _bytes.length - 1;
    final dump = formatHexDump(_bytes, offset: start);
    return Column(
      children: [
        if (_loading)
          const LinearProgressIndicator(minHeight: 2)
        else
          const SizedBox(height: 2),
        Expanded(
          child: Container(
            width: double.infinity,
            color: theme.colorScheme.surfaceContainerLow,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  dump,
                  style: currentCodeFontStyle().copyWith(
                    fontSize: 12,
                    height: 1.55,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
        Material(
          color: theme.colorScheme.surface,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('hex-prev'),
                    tooltip: strings('artifact.previousPage'),
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _loading || _page <= 0
                        ? null
                        : () => _goToPage(_page - 1),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          strings(
                            'artifact.hexPage',
                            args: {'page': _page + 1, 'pages': pages},
                          ),
                          style: theme.textTheme.labelMedium,
                        ),
                        Text(
                          strings(
                            'artifact.hexOffsetRange',
                            args: {
                              'start': _hexOffset(start),
                              'end': _hexOffset(endOffset),
                            },
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('hex-next'),
                    tooltip: strings('artifact.nextPage'),
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _loading || _page >= pages - 1
                        ? null
                        : () => _goToPage(_page + 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _hexOffset(int value) => value.toRadixString(16).padLeft(8, '0');
}
