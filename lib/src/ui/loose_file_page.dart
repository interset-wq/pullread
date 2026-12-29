import 'package:flutter/material.dart';

import '../i18n/app_strings.dart';
import '../local/loose_file_service.dart';
import '../notes/note_scanner.dart';
import 'code_viewer.dart';
import 'markdown_viewer.dart';
import 'standalone_preview_page.dart';

/// Reader host for a temporary loose file opened from the system share sheet
/// or Files app. The temporary workspace (copy, progress and `.meta`) is
/// removed when this route is popped.
class LooseFilePage extends StatefulWidget {
  const LooseFilePage({required this.session, super.key});

  final LooseFileSession session;

  @override
  State<LooseFilePage> createState() => _LooseFilePageState();
}

class _LooseFilePageState extends State<LooseFilePage> {
  @override
  void dispose() {
    widget.session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.session.note;
    final repoRoot = widget.session.repoRoot;
    if (note.isMarkdown) {
      return MarkdownViewerPage(note: note, repoRoot: repoRoot);
    }
    if (note.isStandalonePreview) {
      return StandalonePreviewPage(note: note, repoRoot: repoRoot);
    }
    if (NoteScanner.codeExtensions.contains(note.extension)) {
      return CodeViewerPage(
        path: note.absolutePath,
        fileName: note.fileName + note.extension,
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(note.relativePath)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(context.s('loose.unsupported')),
        ),
      ),
    );
  }
}
