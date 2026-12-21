import 'dart:async';

import 'package:flutter/material.dart';

import '../diagnostics/app_log.dart';
import 'image_prefetch.dart';

/// 打开仓库「离线图片预缓存」对话框：先扫描笔记中的远程图片，再带进度
/// 逐张缓存；支持取消、继续、重试失败项，全部复用 [ImageDiskCache]。
Future<void> showImagePrefetchDialog(
  BuildContext context, {
  required String repoRoot,
  required bool useDefaults,
  required List<String> customRules,
  Set<String>? onlyPaths,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ImagePrefetchDialog(
      repoRoot: repoRoot,
      useDefaults: useDefaults,
      customRules: customRules,
      onlyPaths: onlyPaths,
    ),
  );
}

class ImagePrefetchDialog extends StatefulWidget {
  const ImagePrefetchDialog({
    required this.repoRoot,
    required this.useDefaults,
    required this.customRules,
    this.onlyPaths,
    super.key,
  });

  final String repoRoot;
  final bool useDefaults;
  final List<String> customRules;

  /// When set, only these repository-relative chapter paths are scanned.
  final Set<String>? onlyPaths;

  @override
  State<ImagePrefetchDialog> createState() => _ImagePrefetchDialogState();
}

class _ImagePrefetchDialogState extends State<ImagePrefetchDialog> {
  ImagePrefetchPlan? _plan;
  ImagePrefetchProgress? _progress;
  ImagePrefetchResult? _result;
  ImagePrefetchCancelToken? _cancelToken;
  String? _error;
  bool _scanning = true;
  bool _running = false;
  bool _cancelling = false;
  int _runSeq = 0;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _error = null;
      _plan = null;
      _result = null;
      _progress = null;
    });
    try {
      final plan = await buildImagePrefetchPlanInBackground(
        widget.repoRoot,
        useDefaults: widget.useDefaults,
        customRules: widget.customRules,
        onlyPaths: widget.onlyPaths,
      );
      if (_disposed || !mounted) return;
      setState(() {
        _plan = plan;
        _scanning = false;
      });
      if (!plan.isEmpty) unawaited(_run());
    } on Object catch (e, st) {
      AppLog.instance.warn(
        'image-prefetch',
        '扫描远程图片失败: ${widget.repoRoot}',
        details: '$e\n$st',
      );
      if (_disposed || !mounted) return;
      setState(() {
        _scanning = false;
        _error = '扫描失败：$e';
      });
    }
  }

  Future<void> _run() async {
    final plan = _plan;
    if (_running || plan == null || plan.isEmpty) return;
    final seq = ++_runSeq;
    final token = ImagePrefetchCancelToken();
    setState(() {
      _running = true;
      _cancelling = false;
      _result = null;
      _error = null;
      _cancelToken = token;
      _progress = ImagePrefetchProgress(
        total: plan.urls.length,
        completed: 0,
        downloaded: 0,
        reused: 0,
        failed: 0,
        currentUrl: plan.urls.first,
        done: false,
      );
    });
    final result = await prefetchImages(
      urls: plan.urls,
      cancelToken: token,
      onProgress: (progress) {
        if (_disposed || !mounted || seq != _runSeq) return;
        setState(() => _progress = progress);
      },
    );
    if (_disposed || !mounted || seq != _runSeq) return;
    setState(() {
      _running = false;
      _cancelling = false;
      _cancelToken = null;
      _result = result;
    });
  }

  void _cancel() {
    if (!_running || _cancelling) return;
    _cancelToken?.cancel();
    setState(() => _cancelling = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('离线图片预缓存'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _content(theme),
        ),
      ),
      actions: _actions(context),
    );
  }

  List<Widget> _content(ThemeData theme) {
    if (_scanning) {
      return [
        const LinearProgressIndicator(),
        const SizedBox(height: 12),
        const Text('正在扫描笔记中的网络图片…'),
      ];
    }
    final error = _error;
    if (error != null && _plan == null) {
      return [
        Text(error, style: TextStyle(color: theme.colorScheme.error)),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(onPressed: _scan, child: const Text('重新扫描')),
        ),
      ];
    }
    final plan = _plan;
    if (plan == null) return const [Text('暂无内容')];
    if (plan.isEmpty) {
      return [
        const Text('这个仓库的笔记里没有需要缓存的网络图片。'),
        const SizedBox(height: 6),
        Text(
          '已扫描 ${plan.fileCount} 个文件；本地图片随仓库离线可用，无需预缓存。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ];
    }
    final progress = _progress;
    final result = _result;
    final children = <Widget>[];
    if (result != null) {
      final cancelled = result.cancelled;
      final tone = cancelled || result.failed > 0
          ? theme.colorScheme.error
          : theme.colorScheme.primary;
      final summary = cancelled
          ? '已取消：已处理 ${result.completed} / ${result.total} 张'
          : result.failed > 0
          ? '完成：成功 ${result.downloaded + result.reused} 张，失败 ${result.failed} 张'
          : '全部 ${result.total} 张网络图片已缓存，离线可读';
      children.add(
        Text(summary, style: theme.textTheme.bodyMedium?.copyWith(color: tone)),
      );
      children.add(const SizedBox(height: 6));
      children.add(
        Text(
          '新缓存 ${result.downloaded} 张 · 复用已有 ${result.reused} 张'
          '${result.failed > 0 ? ' · 失败 ${result.failed} 张' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
      if (result.failedUrls.isNotEmpty) {
        children.add(const SizedBox(height: 8));
        children.add(
          Text(
            result.failedUrls.take(3).join('\n'),
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
    } else if (progress != null) {
      final fraction = progress.fraction;
      children.add(LinearProgressIndicator(value: fraction));
      children.add(const SizedBox(height: 12));
      children.add(
        Text(
          _cancelling
              ? '正在取消，等待当前图片结束…'
              : '已处理 ${progress.completed} / ${progress.total} 张',
        ),
      );
      children.add(const SizedBox(height: 4));
      children.add(
        Text(
          '新缓存 ${progress.downloaded} 张 · 复用 ${progress.reused} 张'
          '${progress.failed > 0 ? ' · 失败 ${progress.failed} 张' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
      if (progress.currentUrl.isNotEmpty && !_cancelling) {
        children.add(const SizedBox(height: 8));
        children.add(
          Text(
            progress.currentUrl,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
    }
    final errorNow = _error;
    if (errorNow != null) {
      children.add(const SizedBox(height: 8));
      children.add(
        Text(errorNow, style: TextStyle(color: theme.colorScheme.error)),
      );
    }
    return children;
  }

  List<Widget> _actions(BuildContext context) {
    final plan = _plan;
    if (_running) {
      return [
        TextButton(
          onPressed: _cancelling ? null : _cancel,
          child: Text(_cancelling ? '正在取消…' : '取消缓存'),
        ),
      ];
    }
    if (_scanning || plan == null) {
      return [
        TextButton(
          onPressed: _scanning ? null : () => Navigator.pop(context),
          child: Text(_scanning ? '请稍候' : '关闭'),
        ),
      ];
    }
    if (plan.isEmpty) {
      return [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ];
    }
    final result = _result;
    return [
      if (result != null && result.cancelled)
        TextButton(onPressed: _run, child: const Text('继续缓存')),
      if (result != null && result.failed > 0)
        FilledButton(onPressed: _run, child: const Text('重试失败')),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ];
  }
}
