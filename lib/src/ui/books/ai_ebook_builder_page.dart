import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../ai/ai_client.dart';
import '../../ai/ai_ebook.dart';
import '../../ai/ai_error_messages.dart';
import '../../ai/ai_types.dart';
import '../../books/user_books.dart';
import '../../i18n/app_strings.dart';
import '../../notes/note_index.dart';
import '../../notes/note_scanner.dart';
import '../ai_access.dart';

/// Full-page flow that turns a topic plus optionally selected repository notes
/// into a user ebook whose chapters live inside `.meta/user_books/`.
///
/// The repository itself stays read-only: generated Markdown is stored as
/// virtual [UserChapter.content] entries and never written into repo files.
class AiEbookBuilderPage extends StatefulWidget {
  const AiEbookBuilderPage({
    required this.sources,
    this.initialSource,
    this.client,
    super.key,
  });

  final List<Directory> sources;
  final Directory? initialSource;
  final AiProvider? client;

  @override
  State<AiEbookBuilderPage> createState() => _AiEbookBuilderPageState();
}

class _AiEbookBuilderPageState extends State<AiEbookBuilderPage> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _topicController = TextEditingController();
  Directory? _source;
  List<NoteFile> _files = const [];
  final Set<String> _selectedPaths = <String>{};
  bool _loadingFiles = false;
  bool _generating = false;
  String? _status;
  String? _error;
  AiCancellation? _cancellation;

  @override
  void initState() {
    super.initState();
    _source = widget.initialSource ?? _firstSource();
    _loadFiles();
  }

  @override
  void dispose() {
    _cancellation?.cancel();
    _titleController.dispose();
    _topicController.dispose();
    super.dispose();
  }

  Directory? _firstSource() =>
      widget.sources.isEmpty ? null : widget.sources.first;

  Future<void> _loadFiles() async {
    final source = _source;
    if (source == null) return;
    setState(() {
      _loadingFiles = true;
      _files = const [];
      _selectedPaths.clear();
    });
    List<NoteFile> files;
    final cached = NoteIndexCache.read(source.path);
    if (cached != null) {
      files = cached;
    } else {
      try {
        files = await scanNotesInBackground(source.path);
        await NoteIndexCache.write(source.path, files);
      } on Object {
        files = const [];
      }
    }
    if (!mounted || _source != source) return;
    final sorted = [...files]
      ..sort(
        (a, b) => a.relativePath.toLowerCase().compareTo(
          b.relativePath.toLowerCase(),
        ),
      );
    setState(() {
      _files = sorted;
      _loadingFiles = false;
    });
  }

  Future<void> _pickSources() async {
    if (_loadingFiles) return;
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _NotePickerSheet(files: _files, selected: _selectedPaths),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedPaths
        ..clear()
        ..addAll(picked);
    });
  }

  String _openPreview(NoteFile file) {
    RandomAccessFile? raf;
    try {
      raf = File(file.absolutePath).openSync();
      final bytes = raf.readSync(8000);
      return utf8.decode(bytes, allowMalformed: true);
    } on Object {
      return '';
    } finally {
      try {
        raf?.closeSync();
      } on Object {
        // Ignore close failures; the preview is best-effort only.
      }
    }
  }

  String _buildSourceContext() {
    final buffer = StringBuffer();
    var remaining = kAiEbookMaxSourceChars;
    for (final file in _files) {
      if (!_selectedPaths.contains(file.relativePath)) continue;
      if (remaining <= 0) break;
      final raw = _openPreview(file);
      if (raw.trim().isEmpty) continue;
      final header = '### ${file.relativePath}\n';
      var body = raw.trim();
      final available = remaining - header.length;
      if (available <= 0) break;
      if (body.length > available) {
        body = body.substring(0, available);
      }
      buffer
        ..write(header)
        ..write(body)
        ..write('\n\n');
      remaining = kAiEbookMaxSourceChars - buffer.length;
    }
    return buffer.toString().trim();
  }

  void _stop() {
    _cancellation?.cancel();
    if (!mounted) return;
    setState(() {
      _status = context.s('books.aiCancelled');
    });
  }

  Future<void> _generate() async {
    if (_generating) return;
    final source = _source;
    if (source == null) return;
    final title = _titleController.text.trim();
    final instructions = _topicController.text.trim();
    if (title.isEmpty || instructions.isEmpty) {
      setState(() => _error = context.s('books.aiTitleRequired'));
      return;
    }
    final access = await prepareAiAccess(context);
    if (access == null || !mounted) return;
    final sourceContext = _buildSourceContext();
    final client = widget.client ?? OpenAiCompatibleClient();
    final cancellation = AiCancellation();
    final sessionId = newAiSessionId();
    final strings = context.strings;
    final language = _outputLanguageName(context);
    setState(() {
      _generating = true;
      _error = null;
      _status = strings('books.aiPlanning');
      _cancellation = cancellation;
    });

    try {
      final outlinePrompt = buildAiEbookOutlinePrompt(
        title: title,
        instructions: instructions,
        sourceContext: sourceContext,
        outputLanguage: language,
      );
      final outlineText = await collectAiText(
        client,
        config: access.config,
        apiKey: access.apiKey,
        messages: outlinePrompt.messages,
        cancellation: cancellation,
        sessionId: sessionId,
      );
      if (!mounted) return;
      if (cancellation.isCancelled) {
        setState(() {
          _error = strings('books.aiCancelled');
          _generating = false;
        });
        return;
      }
      final outline = parseAiEbookOutline(outlineText);
      if (outline.isEmpty) {
        setState(() {
          _error = strings('books.aiInvalidOutline');
          _generating = false;
        });
        return;
      }

      final generated = <UserChapter>[];
      final id = _newBookId(source.path);
      final usedPaths = <String>{};
      final previous = <String>[];
      for (var i = 0; i < outline.length; i++) {
        if (!mounted) return;
        if (cancellation.isCancelled) {
          setState(() {
            _error = strings('books.aiCancelled');
            _generating = false;
          });
          return;
        }
        final chapter = outline[i];
        setState(() {
          _status = strings(
            'books.aiWriting',
            args: {
              'index': i + 1,
              'total': outline.length,
              'title': chapter.title,
            },
          );
        });
        final prompt = buildAiEbookChapterPrompt(
          title: title,
          instructions: instructions,
          sourceContext: sourceContext,
          outline: outline,
          index: i,
          previousChapters: previous,
          outputLanguage: language,
        );
        final raw = await collectAiText(
          client,
          config: access.config,
          apiKey: access.apiKey,
          messages: prompt.messages,
          cancellation: cancellation,
          sessionId: sessionId,
        );
        if (!mounted) return;
        if (cancellation.isCancelled) {
          setState(() {
            _error = strings('books.aiCancelled');
            _generating = false;
          });
          return;
        }
        final markdown = _capGenerated(normalizeAiEbookChapterMarkdown(raw));
        if (markdown.isEmpty) {
          throw const AiException(AiErrorKind.empty);
        }
        final path = aiEbookChapterPath(
          bookId: id,
          index: i,
          title: chapter.title,
          used: usedPaths,
        );
        generated.add(
          UserChapter(
            path: path,
            title: chapter.title,
            depth: 0,
            content: markdown,
          ),
        );
        previous.add('${chapter.title}: ${chapter.summary}'.trim());
      }
      if (!mounted) return;
      if (cancellation.isCancelled) {
        setState(() {
          _error = strings('books.aiCancelled');
          _generating = false;
        });
        return;
      }

      final books = [...UserBookStore.read(source.path)];
      final description = instructions.length > 600
          ? instructions.substring(0, 600).trim()
          : instructions;
      final book = UserBook(
        id: id,
        title: title,
        rootPath: 'ai-books/$id',
        description: description,
        chapters: generated,
      );
      books.add(book);
      if (!UserBookStore.save(source.path, books)) {
        if (mounted) {
          setState(() {
            _error = strings('books.aiGenerateFailed');
            _generating = false;
          });
        }
        return;
      }
      if (!mounted) return;
      Navigator.of(context).pop(book);
    } catch (error) {
      if (!mounted) return;
      if (cancellation.isCancelled) {
        setState(() {
          _error = strings('books.aiCancelled');
          _generating = false;
        });
      } else {
        setState(() {
          _error = error is AiException
              ? aiErrorMessage(strings, error)
              : strings('books.aiGenerateFailed');
          _generating = false;
        });
      }
    } finally {
      if (mounted && identical(_cancellation, cancellation)) {
        if (_generating) setState(() => _generating = false);
        _cancellation = null;
      }
    }
  }

  static String _capGenerated(String markdown) {
    const limit = UserChapter.maxGeneratedContentChars;
    if (markdown.length <= limit) return markdown;
    var cut = limit;
    if (cut > 0) {
      final unit = markdown.codeUnitAt(cut - 1);
      if (unit >= 0xD800 && unit <= 0xDBFF) cut -= 1;
    }
    return markdown.substring(0, cut).trimRight();
  }

  static String _newBookId(String sourceRoot) {
    final existingIds = {
      for (final book in UserBookStore.read(sourceRoot)) book.id,
    };
    var stamp = DateTime.now().microsecondsSinceEpoch;
    var id = stamp.toString();
    var suffix = 1;
    while (existingIds.contains(id)) {
      id = '$stamp-${suffix++}';
    }
    return id;
  }

  static String? _outputLanguageName(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode;
    return switch (code) {
      'zh' => 'Simplified Chinese',
      'en' => 'English',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final selectedCount = _selectedPaths.length;
    return Scaffold(
      appBar: AppBar(title: Text(strings('books.aiBuilderTitle'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              strings('books.aiBuilderIntro'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            if (widget.sources.length > 1) ...[
              DropdownButtonFormField<Directory>(
                initialValue: _source,
                decoration: InputDecoration(
                  labelText: strings('books.sourceRepo'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final source in widget.sources)
                    DropdownMenuItem(
                      value: source,
                      child: Text(
                        source.path.split(RegExp(r'[\\/]')).last,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _generating
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _source = value);
                        unawaited(_loadFiles());
                      },
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const ValueKey('ai-ebook-title'),
              controller: _titleController,
              enabled: !_generating,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: strings('books.aiTitleLabel'),
                hintText: strings('books.aiTitleHint'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('ai-ebook-topic'),
              controller: _topicController,
              enabled: !_generating,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: strings('books.aiTopicLabel'),
                hintText: strings('books.aiTopicHint'),
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings('books.aiSourcesLabel'),
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _loadingFiles
                          ? strings('books.aiSourcesLoading')
                          : selectedCount == 0
                          ? strings('books.aiSourcesNone')
                          : strings(
                              'books.aiSourcesSelected',
                              args: {'count': selectedCount},
                            ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _generating || _loadingFiles
                              ? null
                              : _pickSources,
                          icon: const Icon(Icons.checklist_outlined, size: 18),
                          label: Text(strings('books.aiSourcesChoose')),
                        ),
                        if (selectedCount > 0)
                          TextButton(
                            onPressed: _generating
                                ? null
                                : () => setState(_selectedPaths.clear),
                            child: Text(strings('books.aiSourcesClear')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              strings('books.aiProviderPrivacy'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('ai-ebook-error'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withAlpha(140),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (_generating) ...[
              Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _status ?? strings('books.aiPlanning'),
                      key: const ValueKey('ai-ebook-status'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const ValueKey('ai-ebook-stop'),
                onPressed: _stop,
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: Text(strings('books.aiCancel')),
              ),
            ] else
              FilledButton.icon(
                key: const ValueKey('ai-ebook-generate'),
                onPressed: _generate,
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: Text(strings('books.aiGenerate')),
              ),
          ],
        ),
      ),
    );
  }
}

class _NotePickerSheet extends StatefulWidget {
  const _NotePickerSheet({required this.files, required this.selected});

  final List<NoteFile> files;
  final Set<String> selected;

  @override
  State<_NotePickerSheet> createState() => _NotePickerSheetState();
}

class _NotePickerSheetState extends State<_NotePickerSheet> {
  late final Set<String> _selected = {...widget.selected};
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final query = _query.trim().toLowerCase();
    final files = query.isEmpty
        ? widget.files
        : [
            for (final file in widget.files)
              if (file.relativePath.toLowerCase().contains(query)) file,
          ];
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    strings('books.aiSourcesTitle'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(_selected),
                  child: Text(strings('books.aiSourcesDone')),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const ValueKey('ai-ebook-source-search'),
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: strings('books.aiSourcesSearch'),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: files.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(strings('books.aiSourcesEmpty')),
                    ),
                  )
                : ListView.builder(
                    itemCount: files.length,
                    itemBuilder: (context, index) {
                      final file = files[index];
                      return CheckboxListTile(
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _selected.contains(file.relativePath),
                        title: Text(
                          file.relativePath,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onChanged: (checked) => setState(() {
                          if (checked == true) {
                            _selected.add(file.relativePath);
                          } else {
                            _selected.remove(file.relativePath);
                          }
                        }),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
