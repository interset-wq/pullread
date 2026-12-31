import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../diagnostics/app_log.dart';
import '../export/pdf_export.dart';
import '../i18n/app_strings.dart';

/// Formats raw native render/print progress into a localized status line.
String formatPdfProgress(PdfExportProgress progress, AppStrings strings) {
  switch (progress.stage) {
    case 'book':
      if (progress.total <= 0) return strings('pdf.preparing');
      if (progress.done <= 0) {
        return strings(
          'pdf.preparingChapters',
          args: {'total': progress.total},
        );
      }
      return strings(
        'pdf.renderingChapters',
        args: {'done': progress.done, 'total': progress.total},
      );
    case 'note':
      return strings('pdf.renderingNote');
    case 'print':
      return strings('pdf.printing');
    default:
      return strings('pdf.preparing');
  }
}

/// Native foreground-notification channel for background PDF exports.
///
/// Android keeps a progress notification with a cancel action and replaces it
/// with a tappable result notification when done. Platforms without the channel
/// (iOS, tests) silently fall back to the in-app progress banner.
class PdfTaskNotificationChannel {
  const PdfTaskNotificationChannel._();

  static const MethodChannel channel = MethodChannel('pullread/pdf_task');

  static Future<void> start({
    required String title,
    required String notificationTitle,
    required String detail,
    required double? fraction,
    required bool cancellable,
    required String channelName,
    required String cancelLabel,
    required String cancellingDetail,
  }) => _invoke('start', {
    'title': title,
    'notificationTitle': notificationTitle,
    'detail': detail,
    'fraction': fraction ?? -1.0,
    'cancellable': cancellable,
    'channelName': channelName,
    'cancelLabel': cancelLabel,
    'cancellingDetail': cancellingDetail,
  });

  static Future<void> update({
    required String title,
    required String notificationTitle,
    required String detail,
    required double? fraction,
    required bool cancellable,
  }) => _invoke('update', {
    'title': title,
    'notificationTitle': notificationTitle,
    'detail': detail,
    'fraction': fraction ?? -1.0,
    'cancellable': cancellable,
  });

  static Future<void> finish({
    required String title,
    required PdfExportFinishKind kind,
    String? resultTitle,
    String? resultText,
  }) => _invoke('finish', {
    'title': title,
    'kind': kind.name,
    if (resultTitle != null && resultTitle.isNotEmpty)
      'resultTitle': resultTitle,
    if (resultText != null && resultText.isNotEmpty)
      'resultText': resultText.length > 300
          ? '${resultText.substring(0, 300)}…'
          : resultText,
  });

  static Future<void> _invoke(String method, Map<String, Object?> args) async {
    try {
      await channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Platform has no notification channel: the in-app banner is enough.
    } on PlatformException {
      // Notification permission/FGS restrictions must not break the export.
    }
  }
}

enum PdfExportFinishKind { success, failed, cancelled }

/// Snapshot of the active background PDF export (used by the app-wide banner).
class PdfExportTaskStatus {
  const PdfExportTaskStatus({
    required this.title,
    required this.detail,
    this.fraction,
    this.cancellable = true,
    this.cancelling = false,
  });

  final String title;
  final String detail;

  /// 0~1 while rendering book chapters; null means indeterminate.
  final double? fraction;
  final bool cancellable;
  final bool cancelling;

  PdfExportTaskStatus copyWith({
    String? detail,
    double? fraction,
    bool? cancellable,
    bool? cancelling,
    bool clearFraction = false,
  }) => PdfExportTaskStatus(
    title: title,
    detail: detail ?? this.detail,
    fraction: clearFraction ? null : (fraction ?? this.fraction),
    cancellable: cancellable ?? this.cancellable,
    cancelling: cancelling ?? this.cancelling,
  );
}

/// Handle for one background PDF export: forwards progress, cancellation and
/// completion to the shared controller and notification channel.
class PdfExportTaskHandle {
  PdfExportTaskHandle._(this._controller, this.title);

  final PdfExportTaskController _controller;
  final String title;

  bool get isCancelled => _controller._isCancelRequested(this);

  void updateProgress(PdfExportProgress progress) =>
      _controller._updateProgress(this, progress);

  Future<void> finish({
    required PdfExportFinishKind kind,
    String? resultTitle,
    String? resultText,
  }) => _controller._finish(
    this,
    kind: kind,
    resultTitle: resultTitle,
    resultText: resultText,
  );
}

/// Global controller for the single background PDF export task.
///
/// Mirrors [CloneTaskController]: the export keeps running while the user
/// navigates or reads, progress is mirrored to the system notification and the
/// app-wide banner, and cancellation is available from both.
class PdfExportTaskController extends ChangeNotifier {
  PdfExportTaskController({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static final PdfExportTaskController instance = PdfExportTaskController();

  static const Duration notificationInterval = Duration(milliseconds: 250);

  final DateTime Function() _now;
  AppStrings _strings = AppStrings.en;
  PdfExportTaskStatus? _active;
  PdfExportTaskHandle? _handle;
  bool _cancelRequested = false;
  DateTime? _lastNotificationAt;
  double? _lastNotificationFraction;
  Future<void> _nativeQueue = Future<void>.value();

  PdfExportTaskStatus? get active => _active;
  bool get isExporting => _active != null;

  /// Serializes native notification calls so progress updates cannot arrive
  /// after the finish call.
  Future<void> whenNotificationsSent() => _nativeQueue;

  bool _isCancelRequested(PdfExportTaskHandle handle) =>
      identical(_handle, handle) && _cancelRequested;

  PdfExportTaskHandle begin({
    required String title,
    AppStrings? strings,
    bool cancellable = true,
  }) {
    if (_active != null) {
      throw StateError('A PDF export is already running');
    }
    _strings = strings ?? AppStrings.en;
    final detail = _strings('pdf.preparing');
    final status = PdfExportTaskStatus(
      title: title,
      detail: detail,
      cancellable: cancellable,
    );
    final handle = PdfExportTaskHandle._(this, title);
    _active = status;
    _handle = handle;
    _cancelRequested = false;
    _lastNotificationAt = null;
    _lastNotificationFraction = null;
    notifyListeners();
    unawaited(
      _enqueueNative(
        () => PdfTaskNotificationChannel.start(
          title: title,
          notificationTitle: _strings(
            'pdf.exportingTitle',
            args: {'title': title},
          ),
          detail: detail,
          fraction: null,
          cancellable: cancellable,
          channelName: _strings('pdf.notificationChannel'),
          cancelLabel: _strings('common.cancel'),
          cancellingDetail: _strings('pdf.cancelling'),
        ),
      ),
    );
    return handle;
  }

  /// Cancels the active export from the in-app banner.
  void requestCancel() {
    final status = _active;
    if (status == null || status.cancelling || !status.cancellable) return;
    _cancelRequested = true;
    final updated = status.copyWith(
      detail: _strings('pdf.cancelling'),
      clearFraction: true,
      cancellable: false,
      cancelling: true,
    );
    _active = updated;
    _lastNotificationAt = _now();
    _lastNotificationFraction = null;
    notifyListeners();
    unawaited(
      _enqueueNative(
        () => PdfTaskNotificationChannel.update(
          title: status.title,
          notificationTitle: _strings(
            'pdf.exportingTitle',
            args: {'title': status.title},
          ),
          detail: updated.detail,
          fraction: null,
          cancellable: false,
        ),
      ),
    );
    unawaited(PdfExporter.cancelActive());
  }

  void _updateProgress(PdfExportTaskHandle handle, PdfExportProgress progress) {
    if (!identical(_handle, handle)) return;
    final status = _active;
    if (status == null || status.cancelling) return;
    final detail = formatPdfProgress(progress, _strings);
    final fraction = progress.fraction;
    _active = status.copyWith(detail: detail, fraction: fraction);
    notifyListeners();

    final now = _now();
    final lastAt = _lastNotificationAt;
    final changedKind =
        (fraction == null) != (_lastNotificationFraction == null);
    final reachedEnd =
        fraction != null &&
        fraction >= 1.0 &&
        _lastNotificationFraction != fraction;
    final due =
        lastAt == null || now.difference(lastAt) >= notificationInterval;
    if (!due && !changedKind && !reachedEnd) return;
    _lastNotificationAt = now;
    _lastNotificationFraction = fraction;
    unawaited(
      _enqueueNative(
        () => PdfTaskNotificationChannel.update(
          title: status.title,
          notificationTitle: _strings(
            'pdf.exportingTitle',
            args: {'title': status.title},
          ),
          detail: detail,
          fraction: fraction,
          cancellable: status.cancellable,
        ),
      ),
    );
  }

  Future<void> _finish(
    PdfExportTaskHandle handle, {
    required PdfExportFinishKind kind,
    String? resultTitle,
    String? resultText,
  }) {
    if (!identical(_handle, handle)) return _nativeQueue;
    final title = _active?.title ?? handle.title;
    _active = null;
    _handle = null;
    _cancelRequested = false;
    notifyListeners();
    return _enqueueNative(
      () => PdfTaskNotificationChannel.finish(
        title: title,
        kind: kind,
        resultTitle: resultTitle,
        resultText: resultText,
      ),
    );
  }

  Future<void> _enqueueNative(Future<void> Function() action) {
    final next = _nativeQueue.then((_) => action());
    _nativeQueue = next;
    return next;
  }
}

/// App-wide non-blocking PDF export banner shown above the current page.
class PdfExportProgressBanner extends StatelessWidget {
  const PdfExportProgressBanner({this.controller, super.key});

  final PdfExportTaskController? controller;

  @override
  Widget build(BuildContext context) {
    final taskController = controller ?? PdfExportTaskController.instance;
    final scheme = Theme.of(context).colorScheme;
    final strings = context.strings;
    return ListenableBuilder(
      listenable: taskController,
      builder: (context, _) {
        final task = taskController.active;
        if (task == null) return const SizedBox.shrink();
        return SafeArea(
          bottom: false,
          child: Padding(
            // Keep the banner below the standard page toolbar so the back,
            // menu and title controls stay tappable while an export runs.
            padding: const EdgeInsets.fromLTRB(12, kToolbarHeight + 8, 12, 0),
            child: Material(
              key: const ValueKey('pdf-export-banner'),
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              color: scheme.surface,
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings(
                                  'pdf.exportingTitle',
                                  args: {'title': task.title},
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                task.detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (task.cancellable)
                          TextButton(
                            onPressed: task.cancelling
                                ? null
                                : taskController.requestCancel,
                            child: Text(strings('common.cancel')),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: task.fraction,
                        minHeight: 2.5,
                        backgroundColor: scheme.outlineVariant.withValues(
                          alpha: 0.4,
                        ),
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Starts a background PDF export without blocking the UI and updates the
/// shared banner/notification, then opens the share sheet when ready.
Future<void> launchBackgroundPdfExport({
  required BuildContext context,
  required String url,
  required String title,
  required String shareSubject,
  required String shareText,
  required FutureOr<void> Function() cleanup,
}) async {
  final strings = context.strings;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final controller = PdfExportTaskController.instance;
  if (controller.isExporting) {
    messenger?.showSnackBar(SnackBar(content: Text(strings('pdf.busy'))));
    try {
      await Future<void>.sync(() => cleanup());
    } on Object {
      // Best-effort cleanup for a rejected duplicate export.
    }
    return;
  }
  final handle = controller.begin(title: title, strings: strings);
  messenger?.showSnackBar(
    SnackBar(
      content: Text(strings('pdf.started', args: {'title': title})),
      duration: const Duration(seconds: 2),
    ),
  );
  unawaited(() async {
    try {
      final file = await PdfExporter.exportUrl(
        url: url,
        title: title,
        onProgress: handle.updateProgress,
      );
      await handle.finish(
        kind: PdfExportFinishKind.success,
        resultTitle: strings(
          'pdf.notificationDoneTitle',
          args: {'title': title},
        ),
        resultText: strings('pdf.notificationDoneText'),
      );
      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'application/pdf')],
            subject: shareSubject,
            text: shareText,
          ),
        );
      } on Object catch (e, st) {
        AppLog.instance.error(
          'export',
          'pdf share failed',
          error: e,
          stackTrace: st,
        );
        if (messenger != null && messenger.mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(strings('pdf.shareFailed'))),
          );
        }
      }
    } on PdfExportException catch (e, st) {
      if (e.cancelled) {
        await handle.finish(kind: PdfExportFinishKind.cancelled);
        if (messenger != null && messenger.mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(strings('pdf.cancelled'))),
          );
        }
      } else {
        AppLog.instance.error(
          'export',
          'pdf export failed',
          error: e,
          stackTrace: st,
        );
        await handle.finish(
          kind: PdfExportFinishKind.failed,
          resultTitle: strings(
            'pdf.notificationFailedTitle',
            args: {'title': title},
          ),
          resultText: strings('pdf.notificationFailedText'),
        );
        if (messenger != null && messenger.mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(strings('pdf.failed', args: {'error': e}))),
          );
        }
      }
    } on Object catch (e, st) {
      AppLog.instance.error(
        'export',
        'pdf export failed',
        error: e,
        stackTrace: st,
      );
      await handle.finish(
        kind: PdfExportFinishKind.failed,
        resultTitle: strings(
          'pdf.notificationFailedTitle',
          args: {'title': title},
        ),
        resultText: strings('pdf.notificationFailedText'),
      );
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(strings('pdf.failed', args: {'error': e}))),
        );
      }
    } finally {
      try {
        await Future<void>.sync(() => cleanup());
      } on Object {
        // Output is already finished; cleanup failure is non-fatal.
      }
    }
  }());
}
