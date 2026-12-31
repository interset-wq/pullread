import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../books/book_site.dart';
import '../../notes/note_scanner.dart';
import 'web_reader_page.dart';

/// 电子书 Pages 模式入口：整本书作为一个多页站点在 WebView 里打开，
/// 章节切换、书目录与全书搜索都由站内前端完成。
class BookPagesPage extends StatelessWidget {
  const BookPagesPage({required this.repoRoot, required this.site, super.key});

  final String repoRoot;
  final BookSite site;

  @override
  Widget build(BuildContext context) {
    final page = site.initialPage;
    final absolute = p.joinAll([repoRoot, ...page.path.split('/')]);
    final note = NoteFile(
      relativePath: page.path,
      absolutePath: absolute,
      modified: DateTime.fromMillisecondsSinceEpoch(0),
      sizeBytes: 0,
    );
    return WebReaderPage(note: note, repoRoot: repoRoot, book: site);
  }
}
