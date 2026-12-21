import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ui/reader/reader_tab_controller.dart';

void main() {
  test('tab sessions keep stable ids and active tab when closing others', () {
    final controller = ReaderTabController.instance;
    controller.tabs.clear();
    // Reset private ids through the public close path.
    while (controller.tabs.isNotEmpty) {
      controller.close(0);
    }
    addTearDown(() {
      while (controller.tabs.isNotEmpty) {
        controller.close(0);
      }
      controller.takeExitRequest();
    });

    controller.open('/repos/a');
    controller.open('/repos/b');
    controller.open('/repos/a');
    expect(controller.tabs, ['/repos/a', '/repos/b', '/repos/a']);
    expect(controller.tabIds.toSet(), hasLength(3));
    final ids = controller.tabIds;
    expect(controller.activeId, ids[2]);

    controller.select(1);
    expect(controller.activeRepo, '/repos/b');
    controller.close(0);
    expect(controller.tabs, ['/repos/b', '/repos/a']);
    expect(controller.activeRepo, '/repos/b');
    expect(controller.tabIds, [ids[1], ids[2]]);

    controller.close(1);
    expect(controller.tabs, ['/repos/b']);
    expect(controller.activeId, ids[1]);

    controller.close(0);
    expect(controller.isEmpty, isTrue);
    expect(controller.activeId, 0);
  });

  test('closing the active tab falls back to a neighbour and clamps', () {
    final controller = ReaderTabController.instance;
    while (controller.tabs.isNotEmpty) {
      controller.close(0);
    }
    addTearDown(() {
      while (controller.tabs.isNotEmpty) {
        controller.close(0);
      }
    });
    controller.open('/repos/a');
    controller.open('/repos/b');
    controller.open('/repos/c');
    controller.select(1);
    controller.close(1);
    expect(controller.activeRepo, '/repos/a');
    controller.close(0);
    expect(controller.activeRepo, '/repos/c');
    controller.close(5);
    expect(controller.tabs, ['/repos/c']);
  });

  test('exit requests are consumed once', () {
    final controller = ReaderTabController.instance;
    controller.takeExitRequest();
    expect(controller.takeExitRequest(), isFalse);
    controller.requestExit();
    expect(controller.takeExitRequest(), isTrue);
    expect(controller.takeExitRequest(), isFalse);
  });
}
