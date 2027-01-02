import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/ai_client.dart';
import '../../ai/ai_error_messages.dart';
import '../../ai/ai_secret_store.dart';
import '../../ai/ai_settings.dart';
import '../../ai/ai_types.dart';
import '../../i18n/app_strings.dart';
import 'settings_components.dart';

/// Settings → AI Assistant: opt-in provider configuration and connection test.
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({this.focus, this.settings, this.client, super.key});

  /// Anchor to scroll to when opened from settings search.
  final String? focus;

  /// Injectable settings instance for widget tests; defaults to the singleton.
  final AiSettings? settings;

  /// Injectable provider for connection-test widget tests.
  final AiProvider? client;

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  AiSettings? _settings;
  final TextEditingController _baseUrl = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  final FocusNode _baseUrlFocus = FocusNode();
  final FocusNode _modelFocus = FocusNode();
  final FocusNode _apiKeyFocus = FocusNode();

  bool _showKey = false;
  bool _testing = false;
  String? _testMessage;
  bool _testOk = false;
  bool _keyTouched = false;
  List<AiModelInfo> _models = const [];
  String? _modelsBaseUrl;
  int _modelsRevision = 0;
  bool _loadingModels = false;
  String? _modelsMessage;
  bool _modelsError = false;
  bool _lastUsesPlainHttp = false;
  bool _autoPasteBusy = false;

  @override
  void initState() {
    super.initState();
    _baseUrlFocus.addListener(_onFocusChange);
    _modelFocus.addListener(_onFocusChange);
    _apiKeyFocus.addListener(_onFocusChange);
    _baseUrl.addListener(_onFieldChanged);
    _model.addListener(_onFieldChanged);
    _apiKey.addListener(_onFieldChanged);
    final injected = widget.settings;
    if (injected != null) {
      _bind(injected);
    } else {
      final existing = AiSettings.instance;
      if (existing != null) {
        _bind(existing);
      } else {
        unawaited(_loadSettings());
      }
    }
  }

  Future<void> _loadSettings() async {
    final loaded = await AiSettings.load();
    if (!mounted) return;
    setState(() => _bind(loaded));
  }

  void _bind(AiSettings settings) {
    _settings = settings;
    _baseUrl.text = settings.baseUrl;
    _model.text = settings.model;
    unawaited(_loadKey());
  }

  Future<void> _loadKey() async {
    final key = await AiSecretStore.read();
    if (!mounted || _keyTouched || _apiKey.text.isNotEmpty) return;
    _apiKey.text = normalizeAiApiKey(key ?? '');
  }

  void _onFieldChanged() {
    if (!mounted) return;
    final baseChanged = _baseUrl.text.trim() != _modelsBaseUrl;
    final usesHttp = _usesPlainHttp;
    final httpChanged = usesHttp != _lastUsesPlainHttp;
    _lastUsesPlainHttp = usesHttp;
    if (_apiKeyFocus.hasFocus) _keyTouched = true;
    setState(() {
      if (_testMessage != null || httpChanged) {
        _testMessage = null;
      }
      if (baseChanged) {
        _models = const [];
        _modelsMessage = null;
        _modelsBaseUrl = null;
        _modelsRevision++;
      }
    });
  }

  void _onFocusChange() {
    if (!mounted) return;
    final lostBase = !_baseUrlFocus.hasFocus;
    final lostModel = !_modelFocus.hasFocus;
    final lostKey = !_apiKeyFocus.hasFocus;
    if (lostBase) unawaited(_commitBaseUrl());
    if (lostModel) unawaited(_commitModel());
    if (lostKey) unawaited(_commitKey());
    // Avoid rebuilding during a focus gain transition: it can dismiss the IME
    // on Android. Commits above notify settings when values actually changed.

    if (_baseUrlFocus.hasFocus && _baseUrl.text.trim().isEmpty) {
      unawaited(_autoPasteBaseUrl());
    }
    if (_apiKeyFocus.hasFocus && _apiKey.text.trim().isEmpty) {
      unawaited(_autoPasteApiKey());
    }
  }

  Future<void> _autoPasteBaseUrl() async {
    await _autoPasteInto(
      controller: _baseUrl,
      focusNode: _baseUrlFocus,
      transform: (text) {
        final uri = Uri.tryParse(text);
        return uri != null && (uri.scheme == 'https' || uri.scheme == 'http')
            ? text
            : null;
      },
    );
  }

  Future<void> _autoPasteApiKey() async {
    await _autoPasteInto(
      controller: _apiKey,
      focusNode: _apiKeyFocus,
      transform: (text) {
        if (text.contains('\n')) return null;
        final key = normalizeAiApiKey(text);
        return key.isEmpty ? null : key;
      },
    );
  }

  Future<void> _autoPasteInto({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String? Function(String text) transform,
  }) async {
    if (_autoPasteBusy || !mounted) return;
    if (!focusNode.hasFocus || controller.text.trim().isNotEmpty) return;
    _autoPasteBusy = true;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted ||
          !focusNode.hasFocus ||
          controller.text.trim().isNotEmpty) {
        return;
      }
      if (text.isEmpty) return;
      final value = transform(text);
      if (value == null || value.isEmpty) return;
      controller.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    } on Object {
      // Clipboard access is best-effort; manual paste still works.
    } finally {
      _autoPasteBusy = false;
    }
  }

  Future<void> _pasteFromClipboard(
    TextEditingController controller, {
    bool normalizeKey = false,
  }) async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      var text = data?.text?.trim() ?? '';
      if (normalizeKey) text = normalizeAiApiKey(text);
      if (text.isEmpty || !mounted) return;
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    } on Object {
      // Ignore clipboard failures.
    }
  }

  void _clearField(TextEditingController controller) {
    controller.clear();
  }

  Future<void> _commitBaseUrl() async {
    final settings = _settings;
    if (settings == null) return;
    await settings.setBaseUrl(_baseUrl.text);
  }

  Future<void> _commitModel() async {
    final settings = _settings;
    if (settings == null) return;
    await settings.setModel(_model.text);
  }

  Future<void> _commitKey() async {
    await AiSecretStore.write(normalizeAiApiKey(_apiKey.text));
    _keyTouched = false;
  }

  Future<void> _commitAll() async {
    final settings = _settings;
    if (settings == null) return;
    await Future.wait([
      settings.setBaseUrl(_baseUrl.text),
      settings.setModel(_model.text),
      AiSecretStore.write(normalizeAiApiKey(_apiKey.text)),
    ]);
    _keyTouched = false;
  }

  bool get _usesPlainHttp {
    final uri = Uri.tryParse(_baseUrl.text.trim());
    return uri != null && uri.scheme.toLowerCase() == 'http';
  }

  Future<void> _loadModels() async {
    final settings = _settings;
    if (settings == null || _loadingModels) return;
    _apiKeyFocus.unfocus();
    _baseUrlFocus.unfocus();
    _modelFocus.unfocus();
    await _commitAll();
    if (!mounted) return;
    final strings = context.strings;
    final apiKey = normalizeAiApiKey(_apiKey.text);
    final validation = validateAiConfig(
      settings.config,
      apiKey: apiKey,
      requireModel: false,
    );
    if (validation != null) {
      setState(() {
        _models = const [];
        _modelsRevision++;
        _modelsError = true;
        _modelsMessage = aiErrorMessage(strings, validation);
      });
      return;
    }
    setState(() {
      _loadingModels = true;
      _modelsMessage = null;
      _modelsError = false;
    });
    try {
      final client = widget.client ?? OpenAiCompatibleClient();
      final models = await client.listModels(
        config: settings.config,
        apiKey: apiKey,
      );
      if (!mounted || _baseUrl.text.trim() != settings.baseUrl) return;
      setState(() {
        _models = models;
        _modelsBaseUrl = settings.baseUrl;
        _modelsRevision++;
        _modelsError = models.isEmpty;
        _modelsMessage = models.isEmpty
            ? strings('settings.ai.model.empty')
            : strings(
                'settings.ai.model.loaded',
                args: {'count': models.length},
              );
      });
    } on Object catch (error) {
      if (!mounted || _baseUrl.text.trim() != settings.baseUrl) return;
      setState(() {
        _models = const [];
        _modelsBaseUrl = settings.baseUrl;
        _modelsRevision++;
        _modelsError = true;
        _modelsMessage = aiErrorMessage(strings, error);
      });
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  Future<void> _selectModel(String id) async {
    final settings = _settings;
    _model.text = id;
    if (settings != null) await settings.setModel(id);
    if (!mounted) return;
    setState(() => _testMessage = null);
  }

  Future<void> _testConnection() async {
    final settings = _settings;
    if (settings == null || _testing) return;
    _apiKeyFocus.unfocus();
    _baseUrlFocus.unfocus();
    _modelFocus.unfocus();
    await _commitAll();
    if (!mounted) return;
    final strings = context.strings;
    final apiKey = normalizeAiApiKey(_apiKey.text);
    final validation = settings.validate(apiKey: apiKey);
    if (validation != null) {
      setState(() {
        _testOk = false;
        _testMessage = aiErrorMessage(strings, validation);
      });
      return;
    }
    setState(() {
      _testing = true;
      _testMessage = null;
    });
    try {
      final client = widget.client ?? OpenAiCompatibleClient();
      await client.testConnection(config: settings.config, apiKey: apiKey);
      if (!mounted) return;
      setState(() {
        _testOk = true;
        _testMessage = strings('settings.ai.testSuccess');
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _testOk = false;
        _testMessage = aiErrorMessage(strings, error);
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  void dispose() {
    final url = _baseUrl.text;
    final model = _model.text;
    final key = normalizeAiApiKey(_apiKey.text);
    final settings = _settings;
    if (settings != null) {
      unawaited(
        Future.wait([
          settings.setBaseUrl(url),
          settings.setModel(model),
          if (_keyTouched || key.isNotEmpty) AiSecretStore.write(key),
        ]),
      );
    }
    _baseUrlFocus.removeListener(_onFocusChange);
    _modelFocus.removeListener(_onFocusChange);
    _apiKeyFocus.removeListener(_onFocusChange);
    _baseUrl.removeListener(_onFieldChanged);
    _model.removeListener(_onFieldChanged);
    _apiKey.removeListener(_onFieldChanged);
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    _baseUrlFocus.dispose();
    _modelFocus.dispose();
    _apiKeyFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    if (settings == null) {
      return SettingsSubpage(
        title: context.s('settings.ai.title'),
        focus: widget.focus,
        children: const [
          Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }
    final theme = Theme.of(context);
    final strings = context.strings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => SettingsSubpage(
        title: strings('settings.ai.title'),
        focus: widget.focus,
        children: [
          SettingsSection(
            children: [
              SettingsAnchor(
                id: 'aiEnabled',
                child: SettingsSwitchTile(
                  icon: Icons.auto_awesome_outlined,
                  title: strings('settings.ai.enable.title'),
                  subtitle: strings('settings.ai.enable.subtitle'),
                  value: settings.enabled,
                  onChanged: (value) async {
                    await _commitAll();
                    await settings.setEnabled(value);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                child: Text(
                  strings('settings.ai.privacy'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          SettingsSection(
            title: strings('settings.ai.provider.section'),
            children: [
              const SizedBox(height: 4),
              SettingsAnchor(
                id: 'aiBaseUrl',
                child: TextField(
                  key: const ValueKey('ai-base-url-field'),
                  controller: _baseUrl,
                  focusNode: _baseUrlFocus,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration:
                      settingsInputDecoration(
                        context,
                        hint: strings('settings.ai.baseUrl.hint'),
                      ).copyWith(
                        labelText: strings('settings.ai.baseUrl.title'),
                        helperText: strings('settings.ai.baseUrl.help'),
                        helperMaxLines: 2,
                        border: const OutlineInputBorder(),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_baseUrl.text.isNotEmpty)
                              IconButton(
                                key: const ValueKey('ai-base-url-clear'),
                                tooltip: strings('settings.ai.field.clear'),
                                icon: const Icon(Icons.clear),
                                onPressed: () => _clearField(_baseUrl),
                              ),
                            IconButton(
                              key: const ValueKey('ai-base-url-paste'),
                              tooltip: strings('settings.ai.field.paste'),
                              icon: const Icon(Icons.paste_outlined),
                              onPressed: () => _pasteFromClipboard(_baseUrl),
                            ),
                          ],
                        ),
                      ),
                ),
              ),
              const SizedBox(height: 12),
              SettingsAnchor(
                id: 'aiModel',
                child: TextField(
                  key: const ValueKey('ai-model-field'),
                  controller: _model,
                  focusNode: _modelFocus,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration:
                      settingsInputDecoration(
                        context,
                        hint: strings('settings.ai.model.hint'),
                      ).copyWith(
                        labelText: strings('settings.ai.model.title'),
                        border: const OutlineInputBorder(),
                      ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('ai-load-models-button'),
                  onPressed: _loadingModels ? null : _loadModels,
                  icon: _loadingModels
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.list_alt_outlined, size: 18),
                  label: Text(
                    strings(
                      _loadingModels
                          ? 'settings.ai.model.loading'
                          : 'settings.ai.model.load',
                    ),
                  ),
                ),
              ),
              if (_modelsMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _modelsMessage!,
                    key: const ValueKey('ai-models-status'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _modelsError
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (_models.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Builder(
                    builder: (context) {
                      final typed = _model.text.trim();
                      final selected = _models.any((model) => model.id == typed)
                          ? typed
                          : null;
                      return KeyedSubtree(
                        key: ValueKey(
                          'ai-model-picker-$_modelsRevision-$selected',
                        ),
                        child: DropdownButtonFormField<String>(
                          key: const ValueKey('ai-model-picker'),
                          initialValue: selected,
                          isExpanded: true,
                          decoration:
                              settingsInputDecoration(
                                context,
                                hint: strings('settings.ai.model.listHint'),
                              ).copyWith(
                                labelText: strings(
                                  'settings.ai.model.listLabel',
                                ),
                                border: const OutlineInputBorder(),
                              ),
                          items: [
                            for (final model in _models)
                              DropdownMenuItem<String>(
                                value: model.id,
                                child: Text(
                                  model.idSubtitle == null
                                      ? model.label
                                      : '${model.label} · ${model.id}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) unawaited(_selectModel(value));
                          },
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
              SettingsAnchor(
                id: 'aiApiKey',
                child: TextField(
                  key: const ValueKey('ai-api-key-field'),
                  controller: _apiKey,
                  focusNode: _apiKeyFocus,
                  obscureText: !_showKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    unawaited(_commitKey());
                    _apiKeyFocus.unfocus();
                  },
                  decoration:
                      settingsInputDecoration(
                        context,
                        hint: strings('settings.ai.apiKey.hint'),
                      ).copyWith(
                        labelText: strings('settings.ai.apiKey.title'),
                        helperText: strings('settings.ai.apiKey.help'),
                        helperMaxLines: 2,
                        border: const OutlineInputBorder(),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_apiKey.text.isNotEmpty)
                              IconButton(
                                key: const ValueKey('ai-api-key-clear'),
                                tooltip: strings('settings.ai.field.clear'),
                                icon: const Icon(Icons.clear),
                                onPressed: () => _clearField(_apiKey),
                              ),
                            IconButton(
                              key: const ValueKey('ai-api-key-paste'),
                              tooltip: strings('settings.ai.field.paste'),
                              icon: const Icon(Icons.paste_outlined),
                              onPressed: () => _pasteFromClipboard(
                                _apiKey,
                                normalizeKey: true,
                              ),
                            ),
                            IconButton(
                              tooltip: strings(
                                _showKey
                                    ? 'settings.ai.apiKey.hide'
                                    : 'settings.ai.apiKey.show',
                              ),
                              icon: Icon(
                                _showKey
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                              onPressed: () =>
                                  setState(() => _showKey = !_showKey),
                            ),
                          ],
                        ),
                      ),
                ),
              ),
              if (_usesPlainHttp) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer.withAlpha(140),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 20,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          strings('settings.ai.insecure.warning'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onErrorContainer,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 4),
              SettingsAnchor(
                id: 'aiInsecure',
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(strings('settings.ai.insecure.title')),
                  subtitle: Text(
                    strings('settings.ai.insecure.subtitle'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.allowInsecureHttp,
                  onChanged: (value) async {
                    await _commitAll();
                    await settings.setAllowInsecureHttp(value);
                  },
                ),
              ),
              const SizedBox(height: 8),
              SettingsAnchor(
                id: 'aiTest',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: const ValueKey('ai-test-button'),
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering_outlined, size: 18),
                    label: Text(
                      strings(
                        _testing ? 'settings.ai.testing' : 'settings.ai.test',
                      ),
                    ),
                  ),
                ),
              ),
              if (_testMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _testMessage!,
                    key: const ValueKey('ai-test-status'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _testOk
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
          SettingsSection(
            title: strings('settings.ai.permissions.section'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                child: Text(
                  strings('settings.ai.permissions.help'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
              SettingsAnchor(
                id: 'aiPermMeta',
                child: SwitchListTile(
                  key: const ValueKey('ai-perm-meta'),
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.bookmark_add_outlined),
                  title: Text(strings('settings.ai.perm.meta.title')),
                  subtitle: Text(
                    strings('settings.ai.perm.meta.subtitle'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.allowMetaWrite,
                  onChanged: (value) async {
                    await settings.setAllowMetaWrite(value);
                  },
                ),
              ),
              SettingsAnchor(
                id: 'aiPermLocal',
                child: SwitchListTile(
                  key: const ValueKey('ai-perm-local'),
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.edit_note_outlined),
                  title: Text(strings('settings.ai.perm.local.title')),
                  subtitle: Text(
                    strings('settings.ai.perm.local.subtitle'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.allowLocalWrite,
                  onChanged: (value) async {
                    await settings.setAllowLocalWrite(value);
                  },
                ),
              ),
              SettingsAnchor(
                id: 'aiPermDiagnostics',
                child: SwitchListTile(
                  key: const ValueKey('ai-perm-diagnostics'),
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.bug_report_outlined),
                  title: Text(strings('settings.ai.perm.diagnostics.title')),
                  subtitle: Text(
                    strings('settings.ai.perm.diagnostics.subtitle'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.allowDiagnostics,
                  onChanged: (value) async {
                    await settings.setAllowDiagnostics(value);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
