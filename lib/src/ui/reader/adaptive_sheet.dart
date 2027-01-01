import 'package:material_ui/material_ui.dart';

/// Shows a bottom sheet on phones and a centered constrained dialog on
/// wide screens so reader panels do not stretch edge-to-edge on tablets.
Future<T?> showAdaptiveReaderSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool showDragHandle = true,
  double maxWidth = 560,
  double maxHeightFactor = 0.86,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width < 720) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      showDragHandle: showDragHandle,
      builder: builder,
    );
  }
  return showDialog<T>(
    context: context,
    builder: (dialogContext) {
      final height = MediaQuery.sizeOf(dialogContext).height * maxHeightFactor;
      return Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: height),
          child: builder(dialogContext),
        ),
      );
    },
  );
}
