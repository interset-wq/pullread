import 'package:material_ui/material_ui.dart';

import '../i18n/app_strings.dart';

/// 展示搜索语法帮助（引号短语、AND/OR、字段过滤与正则）。
Future<void> showSearchSyntaxHelp(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final strings = dialogContext.strings;
      final theme = Theme.of(dialogContext);
      final mono = TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        color: theme.colorScheme.onSurface,
      );
      return AlertDialog(
        title: Text(strings('search.syntaxTitle')),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(strings('search.syntaxIntro')),
              const SizedBox(height: 10),
              Text(strings('search.syntaxFields')),
              const SizedBox(height: 10),
              Text(strings('search.syntaxRegex')),
              const SizedBox(height: 12),
              Text(
                strings('search.syntaxExamples'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              SelectableText(
                [
                  strings('search.syntaxExample1'),
                  strings('search.syntaxExample2'),
                  strings('search.syntaxExample3'),
                ].join('\n'),
                style: mono,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings('common.close')),
          ),
        ],
      );
    },
  );
}
