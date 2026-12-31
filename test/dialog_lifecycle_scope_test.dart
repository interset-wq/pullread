import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ui/dialog_lifecycle_scope.dart';

class _TrackerController extends ChangeNotifier {
  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

void main() {
  testWidgets('controllers are disposed after the dialog route unmounts', (
    tester,
  ) async {
    final controller = _TrackerController();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                showDialogWithControllers<void>(
                  context: context,
                  controllers: [controller],
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Test dialog'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(controller.disposed, isFalse);

    await tester.tap(find.text('Close'));
    await tester.pump();
    expect(controller.disposed, isFalse);
    await tester.pumpAndSettle();
    expect(controller.disposed, isTrue);
  });
}
