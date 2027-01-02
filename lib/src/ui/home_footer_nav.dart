/// Footer tab indices stay stable across optional tabs:
/// 0 repositories, 1 bookshelf, 2 tabs, 3 Lumi, 4 settings.
int footerDestinationIndex(
  int logical, {
  required bool showBooksTab,
  required bool aiEnabled,
}) {
  if (logical == 0) return 0;
  if (logical == 1) return showBooksTab ? 1 : 0;
  var index = showBooksTab ? 2 : 1;
  if (logical == 2) return index;
  index++;
  if (aiEnabled) {
    if (logical == 3) return index;
    index++;
  }
  return index;
}

int footerLogicalTab(
  int destinationIndex, {
  required bool showBooksTab,
  required bool aiEnabled,
}) {
  var cursor = 0;
  if (destinationIndex == cursor) return 0;
  cursor++;
  if (showBooksTab) {
    if (destinationIndex == cursor) return 1;
    cursor++;
  }
  if (destinationIndex == cursor) return 2;
  cursor++;
  if (aiEnabled) {
    if (destinationIndex == cursor) return 3;
    cursor++;
  }
  return 4;
}
