import 'dart:async';

import 'package:flutter/material.dart';

/// Runs [task] behind a non-dismissible progress dialog labelled with [label].
///
/// The dialog is always removed in [finally], including when native PDF
/// generation or sharing throws.
Future<T> runPdfExportTask<T>(
  BuildContext context, {
  required String label,
  required Future<T> Function() task,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  var dialogOpen = true;
  unawaited(
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.6),
              ),
              const SizedBox(height: 16),
              Text(label, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    ).whenComplete(() => dialogOpen = false),
  );
  try {
    return await task();
  } finally {
    if (dialogOpen && navigator.mounted) {
      navigator.pop();
    }
  }
}
