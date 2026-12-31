import 'package:material_ui/material_ui.dart';

/// Shows a dialog and disposes [controllers] after its route is fully removed.
///
/// `showDialog` completes as soon as the route is popped, while the dialog can
/// still be animating out and its text fields still listen to the controllers.
/// Handling disposal in a widget owned by the route avoids using a controller
/// after it has been disposed.
Future<T?> showDialogWithControllers<T>({
  required BuildContext context,
  required List<ChangeNotifier> controllers,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) =>
        _DialogControllerDisposer(controllers: controllers, builder: builder),
  );
}

class _DialogControllerDisposer extends StatefulWidget {
  const _DialogControllerDisposer({
    required this.controllers,
    required this.builder,
  });

  final List<ChangeNotifier> controllers;
  final WidgetBuilder builder;

  @override
  State<_DialogControllerDisposer> createState() =>
      _DialogControllerDisposerState();
}

class _DialogControllerDisposerState extends State<_DialogControllerDisposer> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
