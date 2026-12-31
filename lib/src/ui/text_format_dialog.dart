import 'package:material_ui/material_ui.dart';

import '../i18n/app_strings.dart';
import '../utils/text_encoding.dart';
import 'text_format_labels.dart';

/// 文本编码与换行风格设置对话框；返回确认后的组合，取消返回 null。
Future<(TextFileEncoding, TextLineEnding)?> showTextFormatDialog(
  BuildContext context, {
  required TextFileEncoding encoding,
  required TextLineEnding lineEnding,
}) {
  var selectedEncoding = encoding;
  var selectedLineEnding = lineEnding;
  return showDialog<(TextFileEncoding, TextLineEnding)>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) {
        final theme = Theme.of(context);
        final endings = <TextLineEnding>[
          if (selectedLineEnding == TextLineEnding.mixed) TextLineEnding.mixed,
          if (selectedLineEnding == TextLineEnding.none) TextLineEnding.none,
          TextLineEnding.lf,
          TextLineEnding.crlf,
          TextLineEnding.cr,
        ];
        return AlertDialog(
          title: Text(context.s('code.fileFormat')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<TextFileEncoding>(
                  key: const ValueKey('editor-encoding-dropdown'),
                  initialValue: selectedEncoding,
                  decoration: InputDecoration(
                    labelText: context.s('code.fileEncoding'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final value in TextFileEncoding.values)
                      DropdownMenuItem(
                        value: value,
                        child: Text(encodingDisplayName(context, value)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedEncoding = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<TextLineEnding>(
                  key: const ValueKey('editor-line-ending-dropdown'),
                  initialValue: selectedLineEnding,
                  decoration: InputDecoration(
                    labelText: context.s('code.lineEnding'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final value in endings)
                      DropdownMenuItem(
                        value: value,
                        child: Text(lineEndingDisplayName(context, value)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedLineEnding = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  context.s('code.formatHint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.s('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, (
                selectedEncoding,
                selectedLineEnding,
              )),
              child: Text(context.s('code.apply')),
            ),
          ],
        );
      },
    ),
  );
}
