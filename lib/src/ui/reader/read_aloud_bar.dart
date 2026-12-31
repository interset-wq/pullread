import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../reader/read_aloud.dart';

/// Speeds offered by the read-aloud bar; persisted via `AppPrefs`.
const List<double> kReadAloudRates = [0.75, 1.0, 1.25, 1.5, 2.0];

String _formatRate(double value) {
  final fixed = value.toStringAsFixed(2);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Compact playback bar shown while a note or book chapter is being read
/// aloud. Pause/stop/restart and speed work while the app is backgrounded and
/// the Android foreground notification mirrors pause/stop.
class ReadAloudBar extends StatelessWidget {
  const ReadAloudBar({
    required this.state,
    required this.index,
    required this.total,
    required this.rate,
    required this.title,
    required this.onTogglePlay,
    required this.onStop,
    required this.onRestart,
    required this.onRateChanged,
    super.key,
  });

  final ReadAloudState state;
  final int index;
  final int total;
  final double rate;
  final String title;
  final VoidCallback onTogglePlay;
  final VoidCallback onStop;
  final VoidCallback onRestart;
  final ValueChanged<double> onRateChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final playing = state == ReadAloudState.playing;
    final position = total == 0 ? 0 : (index + 1).clamp(0, total);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('read-aloud-toggle'),
              tooltip: strings(
                playing ? 'reader.readAloudPause' : 'reader.readAloudResume',
              ),
              onPressed: onTogglePlay,
              icon: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isEmpty ? strings('reader.readAloud') : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge,
                  ),
                  Text(
                    strings(
                      'reader.readAloudProgress',
                      args: {'index': position, 'total': total},
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<double>(
              key: const ValueKey('read-aloud-speed'),
              tooltip: strings('reader.readAloudSpeed'),
              initialValue: rate,
              onSelected: onRateChanged,
              itemBuilder: (context) => [
                for (final value in kReadAloudRates)
                  PopupMenuItem<double>(
                    value: value,
                    child: Text(
                      strings(
                        'reader.readAloudSpeedValue',
                        args: {'rate': _formatRate(value)},
                      ),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                child: Text(
                  strings(
                    'reader.readAloudSpeedValue',
                    args: {'rate': _formatRate(rate)},
                  ),
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('read-aloud-restart'),
              tooltip: strings('reader.readAloudRestart'),
              onPressed: onRestart,
              icon: const Icon(Icons.replay_rounded),
            ),
            IconButton(
              key: const ValueKey('read-aloud-stop'),
              tooltip: strings('reader.readAloudStop'),
              onPressed: onStop,
              icon: const Icon(Icons.stop_rounded),
            ),
          ],
        ),
      ),
    );
  }
}
