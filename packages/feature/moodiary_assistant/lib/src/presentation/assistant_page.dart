import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:moodiary_assistant/src/application/assistant_session_config.dart';
import 'package:moodiary_assistant/src/application/assistant_session_controller.dart';
import 'package:moodiary_assistant/src/application/assistant_session_registry.dart';
import 'package:moodiary_assistant/src/application/chat_controller.dart';
import 'package:moodiary_assistant/src/application/chat_items.dart';
import 'package:moodiary_assistant/src/application/diary_citation.dart';
import 'package:moodiary_assistant/src/application/tool_approval.dart';
import 'package:moodiary_assistant/src/assistant_providers.dart';
import 'package:moodiary_assistant/src/data/assistant_defs.dart';
import 'package:moodiary_assistant/src/data/assistant_tools.dart';
import 'package:moodiary_assistant/src/data/model_resolver.dart';
import 'package:moodiary_assistant/src/data/tool_call_data.dart';
import 'package:moodiary_assistant/src/presentation/assistant_notice.dart';
import 'package:moodiary_assistant/src/presentation/assistant_tool_ui.dart';
import 'package:moodiary_assistant/src/presentation/chat_list.dart';
import 'package:moodiary_assistant/src/presentation/diary_citations.dart';
import 'package:moodiary_assistant/src/presentation/markdown_code_block.dart';
import 'package:moodiary_assistant/src/presentation/model_picker_sheet.dart';
import 'package:moodiary_assistant/src/presentation/note_picker_sheet.dart';
import 'package:moodiary_assistant/src/presentation/permission_mode_sheet.dart';
import 'package:moodiary_assistant/src/presentation/provider_logo.dart';
import 'package:moodiary_assistant/src/presentation/reasoning_label.dart';
import 'package:moodiary_assistant/src/presentation/tool_approval_card.dart';
import 'package:moodiary_assistant/src/presentation/tool_approval_preview.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_utils/moodiary_utils.dart';
import 'package:mui/mui.dart';

const double _kComposerControlSize = 40;

const double _kComposerPadding = 8;

const double _kComposerHeightEstimate = 102;

const double _kModelChipMinHeight = 32;

// 轮间 20，轮内 8
const double _kTurnGap = 20;

enum _ConversationAction { permission, compact, settings }

Widget _codeBlock(
  BuildContext context,
  String name,
  String code,
  bool closed,
) => MarkdownCodeBlock(name: name, code: code);

class AssistantPage extends ConsumerStatefulWidget {
  final String? initialSessionId;

  final String? initialTitle;

  final String? citedDiaryId;

  const AssistantPage({
    super.key,
    this.initialSessionId,
    this.initialTitle,
    this.citedDiaryId,
  });

  factory AssistantPage.fromRoute(GoRouterState state) => AssistantPage(
    initialSessionId: state.params['session_id'] as String?,
    initialTitle: state.params['title'] as String?,
    citedDiaryId: state.params['cited_diary_id'] as String?,
  );

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

String _sessionTitle(ChatSession? session, Translations l10n) {
  final title = session?.title.trim() ?? '';
  return title.isEmpty ? l10n.assistant.newChat : title;
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final _inputController = TextEditingController();
  final _inputFocusNode = FocusNode();
  final _chatScroll = ScrollController();
  final _listKey = GlobalKey<AssistantChatListState>();

  AssistantSessionController? _controller;
  AssistantSessionRegistry? _registry;

  bool _ready = true;
  bool _initialized = false;
  bool _wasSending = false;

  String? _reasoningLevel;

  final Map<String, LlmProvider> _providers = {};

  bool _resolved = false;
  bool _providerMissing = false;
  bool _catalogMissing = false;
  bool _modelMissing = false;

  LlmProvider? _provider;
  String _modelId = '';

  bool _canSendImage = false;

  List<String> _reasoningLevels = const [];

  LlmModelPreset? _activeModel;

  bool _canUseTools = true;

  String? _pendingImageName;

  late final _resolver = ModelResolver(ref.read(llmPresetRepositoryProvider));
  late final _configResolver = AssistantSessionConfigResolver(
    presets: ref.read(llmPresetRepositoryProvider),
    providers: ref.read(llmProviderRepositoryProvider),
    modelResolver: _resolver,
  );
  AssistantSessionConfig _config = AssistantSessionConfig.empty;

  ToolApprovalPreview? _approvalPreview;
  String? _approvalPreviewCallId;

  double _composerHeight = _kComposerHeightEstimate;

  bool _disclaimerAccepted = false;

  String _stagedProviderId = '';

  bool _hasUserTurn = false;

  String _lastItemId = '';

  final Map<String, ({AssistantTurn turn, Widget widget})> _turnWidgets = {};

  AssistantChatController? get _chat => _controller?.chat;

  ChatSession? get _session => _controller?.session;

  bool get _sending => _controller?.isRunning ?? false;

  ToolApprovalRequest? get _approval => _controller?.pendingApproval;

  List<String> get _attachedDiaryIds =>
      _controller?.attachedDiaryIds ?? const [];

  AssistantPermissionMode get _permissionMode =>
      _controller?.permissionMode ??
      AssistantPermissionMode.fromId(MoodiaryKVs.assistantPermissionMode.get());

  String _titleText(Translations l10n) {
    for (final candidate in [_session?.title, widget.initialTitle]) {
      final trimmed = candidate?.trim() ?? '';
      if (trimmed.isNotEmpty) return trimmed;
    }
    return l10n.assistant.newChat;
  }

  void _onInputFocusChanged() {
    if (_inputFocusNode.hasFocus) _listKey.currentState?.pinToBottom();
  }

  void _resolveApproval(bool approved) {
    _controller?.resolveApproval(approved);
  }

  Future<void> _pickPermission() async {
    final mode = await showPermissionModePicker(
      context,
      selected: _permissionMode,
      subtitle: context.l10n.assistant.permissionSessionOnly,
    );
    if (mode != null && mounted) _controller?.setPermissionMode(mode);
  }

  void _syncDerivedFromItems() {
    final items = _chat?.items ?? const <AssistantChatItem>[];
    _hasUserTurn = items.any((m) => m is AssistantTurn && m.fromUser);
    _lastItemId = items.isEmpty ? '' : items.last.id;
    if (_turnWidgets.isEmpty) return;
    final live = {for (final m in items) m.id};
    _turnWidgets.removeWhere((id, _) => !live.contains(id));
  }

  @override
  void initState() {
    super.initState();
    _disclaimerAccepted =
        MoodiaryKVs.assistantDisclaimerAccepted.get() ?? false;
    _reasoningLevel = MoodiaryKVs.assistantReasoningEffort.get();
    _inputFocusNode.addListener(_onInputFocusChanged);
    if (!_disclaimerAccepted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showDisclaimer();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    unawaited(_acquireController());
  }

  Future<void> _acquireController() async {
    final registry = ref.read(assistantSessionRegistryProvider);
    _registry = registry;
    final id = widget.initialSessionId;
    AssistantSessionController? controller;
    var synchronous = false;
    try {
      if (id == null) {
        controller = registry.acquireDraft(
          attachedDiaryIds: widget.citedDiaryId != null
              ? [widget.citedDiaryId!]
              : const [],
        );
      } else {
        // Warm sessions attach before the first build, so the history paints
        // in the very first frame with no loading placeholder flash.
        controller = registry.tryAcquire(id);
        synchronous = controller != null;
        controller ??= await registry.acquireSession(id);
      }
    } catch (_) {
      controller = null;
    }
    if (!mounted) {
      if (controller != null) registry.release(controller);
      return;
    }
    if (controller == null) {
      if (id != null) Navigator.of(context).maybePop();
      unawaited(_refreshReady());
      return;
    }
    _attachController(controller);
    if (id != null) {
      final session = controller.session;
      if (synchronous) {
        // Attached from `didChangeDependencies` before the first build: set
        // the field in place; the coming build already sees the controller
        // (and must not setState from `didChangeDependencies`).
        if (session != null) {
          _reasoningLevel = storedReasoningLevel(session.reasoningEffort);
        }
      } else {
        // Acquired asynchronously: the loading placeholder is on screen, so
        // rebuild right away to swap in the history instead of waiting for
        // the model/key resolution below.
        setState(() {
          if (session != null) {
            _reasoningLevel = storedReasoningLevel(session.reasoningEffort);
          }
        });
      }
    }
    await _refreshReady();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _listKey.currentState?.pinToBottom();
    });
  }

  void _attachController(AssistantSessionController controller) {
    _controller = controller;
    _wasSending = controller.isRunning;
    controller.addListener(_onControllerChanged);
    controller.chat.addListener(_syncDerivedFromItems);
    _syncDerivedFromItems();
    _approvalPreview = null;
    _approvalPreviewCallId = null;
    if (controller.pendingApproval != null) {
      _syncApprovalPreview();
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final wasRunning = _wasSending;
    final running = _sending;
    _wasSending = running;
    setState(() {});
    _syncApprovalPreview();
    if (wasRunning && !running) unawaited(_refreshReady());
  }

  void _syncApprovalPreview() {
    final request = _approval;
    if (request == null) {
      if (_approvalPreview != null || _approvalPreviewCallId != null) {
        setState(() {
          _approvalPreview = null;
          _approvalPreviewCallId = null;
        });
      }
      return;
    }
    if (_approvalPreviewCallId == request.callId) return;
    _approvalPreviewCallId = request.callId;
    if (_approvalPreview != null) {
      setState(() => _approvalPreview = null);
    }
    final l10n = context.l10n;
    unawaited(
      buildToolApprovalPreview(ref, request, l10n)
          .catchError(
            (Object _) => ToolApprovalPreview(
              subtitle: '',
              lines: const [],
              confirmLabel: l10n.common.ok,
            ),
          )
          .then((preview) {
            if (mounted && _approval?.callId == request.callId) {
              setState(() => _approvalPreview = preview);
            }
          }),
    );
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      controller.removeListener(_onControllerChanged);
      controller.chat.removeListener(_syncDerivedFromItems);
      _registry?.release(controller);
      _controller = null;
    }
    _inputFocusNode.removeListener(_onInputFocusChanged);
    _inputController.dispose();
    _inputFocusNode.dispose();
    _chatScroll.dispose();
    super.dispose();
  }

  Future<void> _refreshReady() async {
    final config = await _configResolver.resolve(
      session: _session,
      stagedProviderId: _stagedProviderId,
      currentModelId: _modelId,
      reasoningLevel: _reasoningLevel,
    );
    if (!mounted) return;
    final provider = config.provider;
    setState(() {
      _config = config;
      _resolved = true;
      _ready = config.ready;
      _providers
        ..clear()
        ..addAll(config.providers);
      _provider = provider;
      _providerMissing = config.providerMissing;
      _catalogMissing = config.catalogMissing;
      _modelMissing = config.modelMissing;
      _modelId = config.modelId;
      _activeModel = config.activeModel;
      _reasoningLevels = config.reasoningLevels;
      _canSendImage = config.canSendImage;
      _canUseTools = config.canUseTools;
      if (!config.canSendImage) _pendingImageName = null;
    });
  }

  Future<List<ProviderModels>> _providerGroups() async {
    final repo = ref.read(llmProviderRepositoryProvider);
    final providers = await repo.getAllProviders();
    final keys = await Future.wait(providers.map((p) => repo.getKey(p.id)));
    return [
      for (final (i, p) in providers.indexed)
        (
          provider: p,
          options: _resolver.optionsFor(p),
          hasKey: keys[i]?.isNotEmpty ?? false,
        ),
    ];
  }

  Future<void> _pickModel() async {
    final presets = ref.read(llmPresetRepositoryProvider);
    if (_sending) return;
    final groups = await _providerGroups();
    if (!mounted) return;
    if (groups.isEmpty) {
      await const AssistantProvidersRoute().push(context);
      await _refreshReady();
      return;
    }
    final choice = await showGlobalModelPicker(
      context,
      groups: groups,
      providerId: _provider?.id ?? '',
      modelId: _modelId,
      level: _reasoningLevel,
      catalogUpdatedAt: presets.cachedAt,
      onDownloadCatalog: () async {
        await presets.refresh();
        return _providerGroups();
      },
      onManageProviders: () async {
        await const AssistantProvidersRoute().push(context);
        await _refreshReady();
      },
      onFillKey: (provider) => _fillKey(provider.id),
    );
    if (choice == null || !mounted) return;
    if (!await _confirmSwitch(choice) || !mounted) return;
    final level = choice.level;
    final session = _session;
    final controller = _controller;
    if (session != null && controller != null) {
      await controller.updateSession(
        session.copyWith(
          providerId: choice.providerId,
          model: choice.modelId,
          reasoningEffort: level ?? reasoningFollowValue,
        ),
      );
      if (!mounted) return;
    }
    final levelChanged = level != _reasoningLevel;
    setState(() {
      _stagedProviderId = choice.providerId;
      _modelId = choice.modelId;
      _reasoningLevel = level;
    });
    MoodiaryKVs.assistantLastProviderId.set(choice.providerId);
    MoodiaryKVs.assistantLastModelId.set(choice.modelId);
    if (levelChanged) {
      if (level == null) {
        MoodiaryKVs.assistantReasoningEffort.remove();
      } else {
        MoodiaryKVs.assistantReasoningEffort.set(level);
      }
    }
    await _refreshReady();
    if (controller != null) {
      unawaited(controller.maybeCompact(config: _config));
    }
  }

  Future<void> _fillKey(String providerId) async {
    await AssistantProviderEditRoute(id: providerId).push(context);
    await _refreshReady();
  }

  Future<bool> _confirmSwitch(GlobalModelChoice choice) async {
    final providers = ref.read(llmProviderRepositoryProvider);
    if (choice.providerId == _provider?.id && choice.modelId == _modelId) {
      return true;
    }
    final provider = await providers.getProvider(choice.providerId);
    if (provider == null || !mounted) return true;
    final resolved = _resolver.resolve(provider, choice.modelId);
    final caps = AssistantSessionConfigResolver.capabilitiesFor(
      provider,
      resolved.preset,
    );
    final l10n = context.l10n;
    final notes = <String>[];
    if (!caps.attachment) {
      final images = (_chat?.items ?? const <AssistantChatItem>[])
          .whereType<AssistantTurn>()
          .where((m) => m.imageName.isNotEmpty)
          .length;
      if (images > 0) {
        notes.add(l10n.assistant.modelSwitchNoImages(count: images));
      }
      if (_pendingImageName != null) {
        notes.add(l10n.assistant.modelSwitchDropPending);
      }
    }
    final limit =
        resolved.preset?.contextLimit ?? assistantDefaultContextBudget;
    final lastInputTokens = _controller?.lastTurnInputTokens ?? 0;
    if (lastInputTokens > limit * assistantCompactionTriggerRatio) {
      notes.add(l10n.assistant.modelSwitchSmallerContext);
    }
    if (notes.isEmpty) return true;
    return MAlert.confirm(
      context,
      icon: LucideIcons.cpu,
      title: l10n.assistant.modelSwitchTitle,
      message: notes.join('\n'),
      confirmLabel: l10n.assistant.modelSwitchConfirm,
    );
  }

  Future<void> _compactNow() async {
    final controller = _controller;
    final session = _session;
    if (_sending || session == null || controller == null) return;
    final l10n = context.l10n;
    if (!controller.hasPendingCompaction) {
      toast.info(message: l10n.assistant.compactNothing);
      return;
    }
    final result = await controller.maybeCompact(config: _config, force: true);
    if (!mounted) return;
    if (result == null) {
      toast.error(message: l10n.assistant.compactFailed);
    } else {
      toast.success(message: l10n.assistant.compactedNow);
    }
  }

  void _onConversationAction(_ConversationAction action) {
    switch (action) {
      case .permission:
        unawaited(_pickPermission());
      case .compact:
        unawaited(_compactNow());
      case .settings:
        unawaited(_openSettings());
    }
  }

  String get _effectiveLevel => effectiveReasoningLevel(
    stored: _reasoningLevel,
    levels: _reasoningLevels,
  );

  Future<void> _openFullscreenComposer() async {
    final edited = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _FullscreenComposerPage(text: _inputController.text),
      ),
    );
    if (edited == null || !mounted) return;
    _inputController
      ..text = edited
      ..selection = TextSelection.collapsed(offset: edited.length);
    _inputFocusNode.requestFocus();
  }

  Future<void> _openSettings() async {
    await const AssistantSettingRoute().push(context);
    await _refreshReady();
  }

  Future<void> _showDisclaimer() async {
    final l10n = context.l10n;
    final agreed = await MAlert.confirm(
      context,
      icon: LucideIcons.shieldAlert,
      title: l10n.assistant.disclaimerTitle,
      message: l10n.assistant.disclaimerContent,
      confirmLabel: l10n.assistant.disclaimerAgree,
      cancelLabel: l10n.assistant.disclaimerDecline,
      barrierDismissible: false,
    );
    if (agreed) {
      MoodiaryKVs.assistantDisclaimerAccepted.set(true);
      if (!mounted) return;
      setState(() => _disclaimerAccepted = true);
      await _refreshReady();
    }
  }

  Future<void> _submit(String text) async {
    final controller = _controller;
    if (controller == null) return;
    final trimmed = text.trim();
    if (_approval != null && trimmed.isNotEmpty) {
      unawaited(
        controller.submit(
          trimmed,
          imageName: _pendingImageName ?? '',
          config: _config,
        ),
      );
      _inputController.clear();
      return;
    }
    final imageName = _pendingImageName;
    if ((trimmed.isEmpty && imageName == null) ||
        _sending ||
        !_disclaimerAccepted) {
      return;
    }
    unawaited(
      controller.submit(trimmed, imageName: imageName ?? '', config: _config),
    );
    _inputController.clear();
    _listKey.currentState?.pinToBottom();
    setState(() => _pendingImageName = null);
  }

  Future<void> _regenerate() async {
    final controller = _controller;
    if (_sending || !_disclaimerAccepted || controller == null) return;
    await controller.regenerate(config: _config);
    if (mounted) _listKey.currentState?.pinToBottom();
  }

  Future<void> _continueTurn() async {
    final controller = _controller;
    if (_sending ||
        !_disclaimerAccepted ||
        _session == null ||
        controller == null) {
      return;
    }
    await controller.continueTurn(config: _config);
    if (mounted) _listKey.currentState?.pinToBottom();
  }

  void _stop() {
    if (!_sending) return;
    final queued = _controller?.stop();
    if (queued != null) _inputController.text = queued;
  }

  Future<void> _restoreFullHistory() async {
    await _controller?.restoreFullHistory();
  }

  Future<void> _pickImage() async {
    final picker = ref.read(filePickerProvider);
    final decoder = ref.read(heifDecoderProvider);
    if (_sending) return;
    _inputFocusNode.unfocus();
    final files = await picker.pickImages(context, maxAssets: 1);
    if (files.isEmpty || !mounted) return;
    final first = files.first;
    final saved = await MediaManager.saveImages(
      decoder: decoder,
      imageFileList: [first],
    );
    final name = saved[first.path];
    if (name == null || !mounted) return;
    setState(() => _pendingImageName = name);
  }

  void _removePendingImage() {
    setState(() => _pendingImageName = null);
  }

  Future<void> _setAttachedDiaryIds(List<String> ids) async {
    final controller = _controller;
    if (controller == null) return;
    final seen = <String>{};
    final next = [
      for (final id in ids)
        if (id.isNotEmpty && seen.add(id)) id,
    ].take(assistantMaxAttachedDiaries).toList(growable: false);
    if (listEquals(next, _attachedDiaryIds)) return;
    if (!mounted) return;
    await controller.setAttachedDiaryIds(next);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _listKey.currentState?.pinToBottom();
    });
  }

  Future<void> _pickNotes() async {
    if (_sending) return;
    _inputFocusNode.unfocus();
    final picked = await showNoteAttachSheet(
      context,
      selected: _attachedDiaryIds,
      maxSelection: assistantMaxAttachedDiaries,
    );
    if (picked == null || !mounted) return;
    await _setAttachedDiaryIds(picked);
    if (!mounted || _attachedDiaryIds.isEmpty) return;
    if (!_canUseTools) {
      toast.info(message: context.l10n.assistant.attachNeedsTools);
    }
  }

  Future<void> _removeAttachedDiary(String id) async {
    if (_sending) return;
    await _setAttachedDiaryIds([
      for (final other in _attachedDiaryIds)
        if (other != id) other,
    ]);
  }

  void _dismissComposer() {
    if (_inputFocusNode.hasFocus) _inputFocusNode.unfocus();
  }

  Widget _buildChat() {
    final chat = _chat;
    if (chat == null) {
      // The conversation runtime is still being acquired. An existing session
      // is about to show its history, so never flash the new-conversation
      // greeting here; a fresh draft is acquired synchronously and shows its
      // greeting below once attached.
      return widget.initialSessionId == null
          ? _EmptyConversation(bottomInset: _composerHeight)
          : const Center(child: CircularProgressIndicator());
    }
    if (_session == null && chat.items.isEmpty) {
      return _EmptyConversation(bottomInset: _composerHeight);
    }
    return AssistantChatList(
      key: _listKey,
      controller: chat,
      scrollController: _chatScroll,
      itemBuilder: _buildItem,
      scrollToBottomBuilder: _buildScrollToBottom,
      onPointerDown: _dismissComposer,
      itemGap: _kTurnGap,
      bottomPadding: _composerHeight + 8,
    );
  }

  Widget _buildItem(BuildContext context, AssistantChatItem item, int index) {
    return switch (item) {
      AssistantTurn() => _buildTurn(item),
      AssistantCompactionNotice() => _CompactionNoticeChip(
        summary: _session?.compactedSummary ?? '',
        onRestore: _restoreFullHistory,
      ),
      AssistantModelSwitchNotice(:final model, :final providerId) =>
        _ModelSwitchChip(
          model: switch (_providers[providerId]) {
            final p? =>
              '${p.name} · ${_resolver.resolve(p, model).preset?.name ?? model}',
            null => model,
          },
        ),
    };
  }

  Widget _buildTurn(AssistantTurn turn) {
    final isLast = _lastItemId == turn.id;
    if (!isLast && !turn.streaming) {
      final cached = _turnWidgets[turn.id];
      if (cached != null && identical(cached.turn, turn)) return cached.widget;
      final built = _composeTurn(turn, live: false, last: false);
      _turnWidgets[turn.id] = (turn: turn, widget: built);
      return built;
    }
    return _composeTurn(turn, live: !_sending && isLast, last: isLast);
  }

  Widget _composeTurn(
    AssistantTurn turn, {
    required bool live,
    required bool last,
  }) {
    if (turn.fromUser) {
      final (:diaryIds, :text) = splitDiaryCitations(turn.text);
      return _UserBubble(
        text: text == continueTurnMarker
            ? context.l10n.assistant.continueTurn
            : text,
        imageName: turn.imageName,
        citedDiaryIds: diaryIds,
        onRetry: live ? _regenerate : null,
      );
    }
    return _AssistantBubble(
      text: turn.text,
      reasoning: turn.reasoning,
      thinkingMillis: turn.thinkingMillis,
      thinkingActive: turn.thinkingActive,
      inputTokens: turn.inputTokens,
      outputTokens: turn.outputTokens,
      toolCalls: turn.toolCalls,
      diaryCitations: turn.diaryCitations,
      streaming: turn.streaming,
      showUsage: last,
      awaitingCallId: turn.streaming ? _approval?.callId : null,
      onRegenerate: (live && _hasUserTurn) ? _regenerate : null,
      onContinue: live && turn.truncated ? _continueTurn : null,
    );
  }

  Widget _buildScrollToBottom(
    BuildContext context,
    bool visible,
    VoidCallback onTap,
  ) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: _composerHeight + 8,
      child: Center(
        child: AnimatedSlide(
          offset: visible ? .zero : const Offset(0, 0.6),
          duration: Durations.short4,
          curve: Easing.standard,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: Durations.short4,
            child: IgnorePointer(
              ignoring: !visible,
              child: _ScrollToBottomButton(onTap: onTap),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConversation(BuildContext context) {
    final composer = _AssistantComposer(
      controller: _inputController,
      focusNode: _inputFocusNode,
      sending: _sending,
      onSend: () => _submit(_inputController.text),
      onStop: _stop,
      onSendImage: _canSendImage ? _pickImage : null,
      onFullscreen: _openFullscreenComposer,
      pendingImageName: _pendingImageName,
      onRemoveImage: _removePendingImage,
      attachedDiaryIds: _attachedDiaryIds,
      onRemoveAttachedDiary: _sending ? null : _removeAttachedDiary,
      onPickNotes: _sending ? null : _pickNotes,
      modelChip: _resolved ? _buildModelChip(context.l10n) : null,
      approval: _approval,
      approvalPreview: _approvalPreview,
      onApprove: () => _resolveApproval(true),
      onSkip: () => _resolveApproval(false),
    );

    return Column(
      children: [
        ?_statusBanner(context.l10n),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: _buildChat()),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _SizeReporter(
                  onHeight: (height) {
                    if (mounted) setState(() => _composerHeight = height);
                  },
                  child: composer,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget? _statusBanner(Translations l10n) {
    if (!_resolved) return null;
    final provider = _provider;
    if (provider == null) {
      return _StatusBanner(
        text: l10n.assistant.notConfiguredBanner,
        error: true,
        onTap: _openSettings,
      );
    }
    if (!_ready) {
      return _StatusBanner(
        text: l10n.assistant.providerKeyMissingBanner(name: provider.name),
        error: true,
        onTap: () => _fillKey(provider.id),
      );
    }
    if (_providerMissing) {
      return _StatusBanner(
        text: l10n.assistant.providerMissingBanner(name: provider.name),
        error: false,
        onTap: _sending ? null : _pickModel,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    final Widget chatArea = !_disclaimerAccepted
        ? _DisclaimerGate(onReview: _showDisclaimer)
        : _buildConversation(context);

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(_titleText(l10n), maxLines: 1, overflow: .ellipsis),
        actions: [
          MMenuButton<_ConversationAction>(
            tooltip: l10n.common.more,
            entries: [
              MMenuEntry(
                value: .permission,
                label: l10n.assistant.permissionTitle,
                icon: LucideIcons.shieldCheck,
                enabled: !_sending,
              ),
              MMenuEntry(
                value: .compact,
                label: l10n.assistant.menuCompactNow,
                icon: LucideIcons.foldVertical,
                enabled: _session != null && !_sending,
              ),
              MMenuEntry(
                value: .settings,
                label: l10n.assistant.menuSettings,
                icon: LucideIcons.settings2,
              ),
            ],
            onSelected: _onConversationAction,
            child: Padding(
              padding: const .all(12),
              child: Icon(
                LucideIcons.ellipsisVertical,
                color: context.theme.colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: chatArea,
    );
  }

  Widget _buildModelChip(Translations l10n) {
    return _ModelChip(
      provider: _provider,
      providerMissing: _providerMissing,
      modelLabel: _activeModel?.name ?? _modelId,
      modelMissing: _modelMissing,
      catalogMissing: _catalogMissing,
      levelLabel: _reasoningLevels.isEmpty
          ? ''
          : _effectiveLevel.isEmpty
          ? l10n.assistant.reasoningOff
          : reasoningLevelLabel(_effectiveLevel, l10n),
      onTap: _sending ? null : _pickModel,
    );
  }
}

class _ModelSwitchChip extends StatelessWidget {
  final String model;

  const _ModelSwitchChip({required this.model});

  @override
  Widget build(BuildContext context) {
    return AssistantNotice(
      icon: LucideIcons.cpu,
      kind: context.l10n.assistant.modelSwitched(model: model),
    );
  }
}

class _CompactionNoticeChip extends StatelessWidget {
  final String summary;
  final VoidCallback onRestore;

  const _CompactionNoticeChip({required this.summary, required this.onRestore});

  @override
  Widget build(BuildContext context) {
    return AssistantNotice(
      icon: LucideIcons.foldVertical,
      kind: context.l10n.assistant.compactionNotice,
      onTap: () => _showSheet(context),
    );
  }

  void _showSheet(BuildContext context) {
    MSheet.show<void>(
      context,
      builder: (sheetContext) {
        final l10n = sheetContext.l10n;
        return MSheetScaffold<void>(
          title: l10n.assistant.compactionSheetTitle,
          icon: LucideIcons.chevronsUpDown,
          actions: [
            MAction(label: l10n.common.cancel),
            MAction(
              label: l10n.assistant.compactionRestore,
              isPrimary: true,
              onPressed: () {
                Navigator.of(sheetContext).pop();
                onRestore();
              },
            ),
          ],
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Text(
                l10n.assistant.compactionSheetNote,
                style: sheetContext.theme.typography.bodySmall.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                summary.isEmpty ? '—' : summary,
                style: sheetContext.theme.typography.bodyMedium.onSurface,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DisclaimerGate extends StatelessWidget {
  final VoidCallback onReview;

  const _DisclaimerGate({required this.onReview});

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const .all(32),
        child: Column(
          mainAxisSize: .min,
          children: [
            Icon(LucideIcons.shield, size: 56, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              l10n.assistant.disclaimerGateTitle,
              textAlign: .center,
              style: context.theme.typography.titleMedium.onSurface,
            ),
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: onReview,
              icon: const Icon(LucideIcons.fileText),
              label: Text(l10n.assistant.disclaimerGateAction),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModelChip extends StatelessWidget {
  final LlmProvider? provider;
  final bool providerMissing;
  final String modelLabel;
  final bool modelMissing;
  final bool catalogMissing;
  final String levelLabel;
  final VoidCallback? onTap;

  const _ModelChip({
    required this.provider,
    required this.providerMissing,
    required this.modelLabel,
    required this.modelMissing,
    required this.catalogMissing,
    required this.levelLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = context.theme.colors;
    final typography = context.theme.typography;
    final provider = this.provider;
    final broken = modelLabel.isEmpty || modelMissing;

    return MInkWell.fade(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _kModelChipMinHeight),
        child: Padding(
          padding: const .symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: .min,
            children: [
              if (providerMissing)
                Icon(LucideIcons.triangleAlert, size: 16, color: scheme.error)
              else if (provider != null)
                ProviderLogo(
                  logoUrl: ProviderLogo.urlOf(provider.presetId),
                  size: 18,
                ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  modelLabel.isEmpty
                      ? l10n.assistant.historyModelUnset
                      : modelLabel,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: broken
                      ? typography.labelSmall.error
                      : typography.labelSmall.onSurface,
                ),
              ),
              if (modelMissing) ...[
                const SizedBox(width: 6),
                Text(
                  l10n.assistant.modelNotInCatalog,
                  style: typography.labelSmall.error,
                ),
              ] else if (catalogMissing) ...[
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.cloudOff,
                  size: 14,
                  color: scheme.onSurfaceVariant,
                ),
              ],
              if (levelLabel.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  '· $levelLabel',
                  style: typography.labelSmall.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyConversation extends StatelessWidget {
  final double bottomInset;

  const _EmptyConversation({required this.bottomInset});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hour = DateTime.now().hour;
    final greeting = hour < 5 || hour >= 18
        ? l10n.assistant.emptyGreetingEvening
        : hour < 11
        ? l10n.assistant.emptyGreetingMorning
        : l10n.assistant.emptyGreetingAfternoon;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset),
      child: Center(
        child: Column(
          mainAxisSize: .min,
          children: [
            Text(
              greeting,
              style: context.theme.typography.titleLarge.emphasized.onSurface,
            ),
            const SizedBox(height: 6),
            Text(
              l10n.assistant.emptySubtitle,
              textAlign: .center,
              style: context.theme.typography.bodyMedium.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final String text;
  final bool error;
  final VoidCallback? onTap;

  const _StatusBanner({
    required this.text,
    required this.error,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final typography = context.theme.typography.bodyMedium;
    return Material(
      color: error ? scheme.errorContainer : scheme.secondaryContainer,
      child: MInkWell(
        onTap: onTap,
        child: Padding(
          padding: const .all(12),
          child: Row(
            children: [
              Icon(
                LucideIcons.triangleAlert,
                color: error
                    ? scheme.onErrorContainer
                    : scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: error
                      ? typography.onErrorContainer
                      : typography.onSecondaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssistantComposer extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool sending;
  final VoidCallback onSend;
  final VoidCallback onStop;

  final VoidCallback? onSendImage;
  final VoidCallback onFullscreen;
  final String? pendingImageName;
  final VoidCallback onRemoveImage;
  final List<String> attachedDiaryIds;
  final ValueChanged<String>? onRemoveAttachedDiary;
  final VoidCallback? onPickNotes;
  final Widget? modelChip;
  final ToolApprovalRequest? approval;
  final ToolApprovalPreview? approvalPreview;
  final VoidCallback onApprove;
  final VoidCallback onSkip;

  const _AssistantComposer({
    required this.controller,
    required this.focusNode,
    required this.sending,
    required this.onSend,
    required this.onStop,
    required this.onSendImage,
    required this.onFullscreen,
    required this.pendingImageName,
    required this.onRemoveImage,
    required this.attachedDiaryIds,
    required this.onRemoveAttachedDiary,
    required this.onPickNotes,
    required this.modelChip,
    required this.approval,
    required this.approvalPreview,
    required this.onApprove,
    required this.onSkip,
  });

  @override
  State<_AssistantComposer> createState() => _AssistantComposerState();
}

class _AssistantComposerState extends State<_AssistantComposer> {
  bool _overflowing = false;
  bool _panelOpen = false;

  @override
  void didUpdateWidget(_AssistantComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sending && !oldWidget.sending) _panelOpen = false;
  }

  int _maxLines(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    if (scale >= 1.6) return 3;
    if (scale >= 1.3) return 4;
    return 6;
  }

  void _togglePanel() {
    if (widget.sending) return;
    setState(() => _panelOpen = !_panelOpen);
  }

  void _closePanel() {
    if (_panelOpen) setState(() => _panelOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final l10n = context.l10n;
    const radius = MuiRadius.xl;
    final approval = widget.approval;
    final inputEnabled = !widget.sending || approval != null;
    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: .fromLTRB(12, 0, 12, 8 + MediaQuery.paddingOf(context).bottom),
        child: GestureDetector(
          behavior: .opaque,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              if (approval != null) ...[
                ToolApprovalCard(
                  request: approval,
                  preview: widget.approvalPreview,
                  onApprove: widget.onApprove,
                  onSkip: widget.onSkip,
                ),
                const SizedBox(height: 8),
              ],
              MGlassContainer.card(
                borderRadius: radius.topLeft.x,
                padding: const .all(_kComposerPadding),
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    AnimatedSize(
                      duration: Durations.short4,
                      curve: Easing.standard,
                      alignment: .bottomLeft,
                      child: _panelOpen
                          ? Padding(
                              padding: const .fromLTRB(4, 2, 4, 4),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (widget.onSendImage
                                      case final onSendImage?)
                                    _ComposerPanelAction(
                                      icon: LucideIcons.image,
                                      label: l10n.assistant.toolSendImage,
                                      onTap: () {
                                        _closePanel();
                                        onSendImage();
                                      },
                                    ),
                                  if (widget.onPickNotes
                                      case final onPickNotes?)
                                    _ComposerPanelAction(
                                      icon: LucideIcons.notebookPen,
                                      label: l10n.assistant.importNotes,
                                      onTap: () {
                                        _closePanel();
                                        onPickNotes();
                                      },
                                    ),
                                ],
                              ),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                    if (widget.attachedDiaryIds.isNotEmpty)
                      Padding(
                        padding: const .fromLTRB(8, 6, 8, 2),
                        child: DiaryCitations(
                          ids: widget.attachedDiaryIds,
                          raised: true,
                          onRemove: widget.onRemoveAttachedDiary,
                        ),
                      ),
                    if (widget.pendingImageName != null)
                      _ComposerImagePreview(
                        imageName: widget.pendingImageName!,
                        onRemove: widget.onRemoveImage,
                      ),
                    Padding(
                      padding: const .fromLTRB(8, 8, 8, 6),
                      child: NotificationListener<ScrollMetricsNotification>(
                        onNotification: (notification) {
                          final overflowing =
                              notification.metrics.maxScrollExtent > 0;
                          if (overflowing != _overflowing) {
                            setState(() => _overflowing = overflowing);
                          }
                          return false;
                        },
                        child: MField(
                          controller: widget.controller,
                          focusNode: widget.focusNode,
                          enabled: inputEnabled,
                          maxLines: _maxLines(context),
                          variant: .plain,
                          showClear: false,
                          textInputAction: .send,
                          hintText: l10n.assistant.inputHint,
                          onSubmitted: (_) => widget.onSend(),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: .spaceBetween,
                      children: [
                        Tooltip(
                          message: l10n.assistant.composerAdd,
                          child: MInkWell.fade(
                            onTap: widget.sending ? null : _togglePanel,
                            child: SizedBox.square(
                              dimension: _kComposerControlSize,
                              child: AnimatedRotation(
                                turns: _panelOpen ? 0.125 : 0,
                                duration: Durations.short4,
                                curve: Easing.standard,
                                child: Icon(
                                  LucideIcons.plus,
                                  color: widget.sending
                                      ? scheme.onSurfaceVariant.withValues(
                                          alpha: 0.38,
                                        )
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: .end,
                            children: [
                              if (_overflowing) ...[
                                Tooltip(
                                  message: l10n.assistant.composerFullscreen,
                                  child: MInkWell.fade(
                                    onTap: widget.onFullscreen,
                                    child: SizedBox.square(
                                      dimension: _kComposerControlSize,
                                      child: Icon(
                                        LucideIcons.maximize2,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              if (widget.modelChip case final chip?) ...[
                                Flexible(child: chip),
                                const SizedBox(width: 8),
                              ],
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: widget.controller,
                                builder: (context, value, _) {
                                  if (widget.sending && approval == null) {
                                    return MCircleButton(
                                      tooltip: l10n.assistant.stop,
                                      onPressed: widget.onStop,
                                      size: _kComposerControlSize,
                                      icon: const Icon(LucideIcons.square),
                                    );
                                  }
                                  final canSend =
                                      value.text.trim().isNotEmpty ||
                                      (approval == null &&
                                          widget.pendingImageName != null);
                                  return MCircleButton(
                                    tooltip: l10n.assistant.send,
                                    onPressed: canSend ? widget.onSend : null,
                                    size: _kComposerControlSize,
                                    icon: const Icon(LucideIcons.arrowUp),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComposerPanelAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ComposerPanelAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: MuiRadius.md,
      clipBehavior: .antiAlias,
      child: MInkWell(
        onTap: onTap,
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: .min,
            children: [
              Icon(icon, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                label,
                style: context.theme.typography.labelMedium.onSurface,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SizeReporter extends StatefulWidget {
  final Widget child;
  final ValueChanged<double> onHeight;

  const _SizeReporter({required this.child, required this.onHeight});

  @override
  State<_SizeReporter> createState() => _SizeReporterState();
}

class _SizeReporterState extends State<_SizeReporter> {
  final _key = GlobalKey();
  double _last = -1;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final height = box.size.height;
      if ((height - _last).abs() < 0.5) return;
      _last = height;
      widget.onHeight(height);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _schedule();
        return true;
      },
      child: SizeChangedLayoutNotifier(
        child: KeyedSubtree(key: _key, child: widget.child),
      ),
    );
  }
}

class _ScrollToBottomButton extends StatelessWidget {
  final VoidCallback onTap;

  const _ScrollToBottomButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return MCircleButton(
      tooltip: context.l10n.assistant.scrollToBottom,
      onPressed: onTap,
      tone: .plain,
      size: 36,
      elevated: true,
      icon: const Icon(LucideIcons.chevronDown),
    );
  }
}

class _ComposerImagePreview extends StatelessWidget {
  final String imageName;
  final VoidCallback onRemove;

  const _ComposerImagePreview({
    required this.imageName,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    return Padding(
      padding: const .fromLTRB(8, 6, 8, 2),
      child: Align(
        alignment: .centerLeft,
        child: Stack(
          clipBehavior: .none,
          children: [
            ClipRRect(
              borderRadius: MuiRadius.inside(
                MuiRadius.xl,
                _kComposerPadding * 2,
              ),
              child: Image.file(
                File(AppFiles.getRealPath('image', imageName)),
                width: 72,
                height: 72,
                fit: .cover,
                errorBuilder: (_, _, _) => _brokenImage(scheme, 72),
              ),
            ),
            Positioned(
              top: -6,
              right: -6,
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    shape: .circle,
                    border: .all(color: scheme.surfaceContainer, width: 2),
                  ),
                  padding: const .all(2),
                  child: Icon(
                    LucideIcons.x,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Size? _imageBox(String path, BoxConstraints limit) {
  try {
    final (width, height) = ImageSizeManager().getSize(path);
    if (width <= 0 || height <= 0) return null;
    return limit.constrainSizeAndAttemptToPreserveAspectRatio(
      Size(width.toDouble(), height.toDouble()),
    );
  } catch (_) {
    return null;
  }
}

Widget _brokenImage(ColorScheme scheme, double size) => Container(
  width: size,
  height: size,
  color: scheme.surfaceContainerHighest,
  child: Icon(LucideIcons.imageOff, color: scheme.onSurfaceVariant),
);

class _UserBubble extends StatelessWidget {
  final String text;
  final String imageName;
  final List<String> citedDiaryIds;
  final VoidCallback? onRetry;

  const _UserBubble({
    required this.text,
    this.imageName = '',
    this.citedDiaryIds = const [],
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final maxWidth = MediaQuery.sizeOf(context).width * 0.82;
    final hasImage = imageName.isNotEmpty;
    final hasText = text.isNotEmpty;

    final parts = <Widget>[];
    if (citedDiaryIds.isNotEmpty) {
      parts.add(
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, minWidth: 180),
          child: DiaryCitations(ids: citedDiaryIds),
        ),
      );
      if (hasImage || hasText) parts.add(const SizedBox(height: 6));
    }
    if (hasImage) {
      final path = AppFiles.getRealPath('image', imageName);
      final limit = BoxConstraints(maxWidth: maxWidth, maxHeight: 260);
      final box = _imageBox(path, limit);
      parts.add(
        ClipRRect(
          borderRadius: .circular(14),
          child: ColoredBox(
            color: scheme.surfaceContainerHighest,
            child: ConstrainedBox(
              constraints: limit,
              child: Image.file(
                File(path),
                width: box?.width,
                height: box?.height,
                fit: .cover,
                errorBuilder: (_, _, _) => _brokenImage(scheme, 120),
              ),
            ),
          ),
        ),
      );
    }
    if (hasText) {
      if (hasImage) parts.add(const SizedBox(height: 6));
      parts.add(
        Container(
          constraints: BoxConstraints(maxWidth: maxWidth),
          padding: const .symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: const .only(
              topLeft: .circular(16),
              topRight: .circular(16),
              bottomLeft: .circular(16),
              bottomRight: .circular(4),
            ),
          ),
          child: SelectableText(
            text,
            style: context.theme.typography.bodyMedium.onSurface,
          ),
        ),
      );
    }

    final content = Column(
      crossAxisAlignment: .end,
      mainAxisSize: .min,
      children: parts,
    );

    if (onRetry == null) return content;
    return Column(
      crossAxisAlignment: .end,
      mainAxisSize: .min,
      children: [
        content,
        _BubbleActionButton(
          icon: LucideIcons.rotateCw,
          label: context.l10n.assistant.regenerate,
          onTap: onRetry!,
        ),
      ],
    );
  }
}

String _compactTokens(int n) {
  if (n < 1000) return '$n';
  if (n < 1000000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '${(n / 1000000).toStringAsFixed(1)}M';
}

String _durationText(int millis) {
  final secs = millis / 1000;
  if (secs >= 10) return secs.toStringAsFixed(0);
  return (secs < 0.1 ? 0.1 : secs).toStringAsFixed(1);
}

String _reasoningPeek(String reasoning, {required bool tail}) {
  final lines = [
    for (final line in reasoning.split('\n'))
      if (line.trim().isNotEmpty)
        line.trim().replaceAll(RegExp(r'^[#>\-*\s]+'), ''),
  ];
  if (lines.isEmpty) return '';
  return tail ? lines.last : lines.first;
}

class _AssistantBubble extends StatelessWidget {
  final String text;
  final String reasoning;
  final int thinkingMillis;
  final bool thinkingActive;
  final int inputTokens;
  final int outputTokens;
  final List<AssistantToolCall> toolCalls;
  final List<DiaryCitation> diaryCitations;
  final bool streaming;
  final bool showUsage;
  final VoidCallback? onRegenerate;

  final String? awaitingCallId;

  final VoidCallback? onContinue;

  const _AssistantBubble({
    required this.text,
    required this.reasoning,
    required this.thinkingMillis,
    required this.thinkingActive,
    required this.inputTokens,
    required this.outputTokens,
    required this.toolCalls,
    required this.diaryCitations,
    required this.streaming,
    required this.showUsage,
    this.onRegenerate,
    this.awaitingCallId,
    this.onContinue,
  });

  String _citationLabel(Translations l10n, DiaryCitationKind kind) =>
      switch (kind) {
        .read => l10n.assistant.citationRead,
        .created => l10n.assistant.citationCreated,
        .updated => l10n.assistant.citationUpdated,
        .deleted => l10n.assistant.citationDeleted,
      };

  IconData _citationIcon(DiaryCitationKind kind) => switch (kind) {
    .read => LucideIcons.bookOpenText,
    .created => LucideIcons.filePlus2,
    .updated => LucideIcons.filePenLine,
    .deleted => LucideIcons.trash2,
  };

  List<Widget> _toolRows(BuildContext context, Translations l10n) {
    final rows = <Widget>[];
    final placed = <DiaryCitationKind>{};
    for (final (i, call) in toolCalls.indexed) {
      if (!citesDiaries(call)) {
        rows.add(
          _toolNotice(
            context,
            call,
            i,
            awaiting: call.callId == awaitingCallId,
          ),
        );
        continue;
      }
      final kind = diaryCitationKindOf(call.name)!;
      if (!placed.add(kind)) continue;
      final group = [
        for (final c in diaryCitations)
          if (c.kind == kind) c.id,
      ];
      if (group.isEmpty) continue;
      rows.add(
        AssistantNotice(
          key: ValueKey('citations-${kind.name}'),
          stateKey: 'citations-${kind.name}',
          icon: _citationIcon(kind),
          kind: _citationLabel(l10n, kind),
          summary: l10n.assistant.citationCount(count: group.length),
          detailPadding: const .fromLTRB(0, 2, 0, 6),
          detail: (context) => DiaryCitations(ids: group),
        ),
      );
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final l10n = context.l10n;

    final hasText = text.isNotEmpty;
    final showThinking = thinkingActive || reasoning.isNotEmpty;

    Widget? bubble;
    if (hasText) {
      bubble = SelectionArea(
        child: GptMarkdown(
          text,
          style: context.theme.typography.bodyMedium.onSurface,
          codeBuilder: _codeBlock,
        ),
      );
    } else if (!showThinking) {
      bubble = const Padding(
        padding: .symmetric(vertical: 4),
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final stacked = <Widget>[
      if (showThinking)
        AssistantNotice(
          key: const ValueKey('thinking'),
          stateKey: 'thinking',
          hideSummaryWhenExpanded: true,
          icon: thinkingActive ? null : LucideIcons.brain,
          kind: thinkingActive
              ? l10n.assistant.thinking
              : l10n.assistant.thoughtFor(
                  duration: _durationText(thinkingMillis),
                ),
          summary: _reasoningPeek(reasoning, tail: thinkingActive),
          detail: reasoning.isEmpty
              ? null
              : (context) => GptMarkdown(
                  reasoning,
                  style: context.theme.typography.bodySmall.onSurfaceVariant,
                  codeBuilder: _codeBlock,
                ),
        ),
      ..._toolRows(context, l10n),
      ?bubble,
    ];

    if (!hasText || streaming) {
      return _fullWidth(
        Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: stacked,
        ),
      );
    }

    final hasTokens = showUsage && (inputTokens > 0 || outputTokens > 0);
    return _fullWidth(
      Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          ...stacked,
          Wrap(
            crossAxisAlignment: .center,
            children: [
              _BubbleActionButton(
                icon: LucideIcons.copy,
                label: l10n.assistant.copyTooltip,
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  toast.success(message: l10n.assistant.copied);
                },
              ),
              if (onRegenerate != null)
                _BubbleActionButton(
                  icon: LucideIcons.rotateCw,
                  label: l10n.assistant.regenerate,
                  onTap: onRegenerate!,
                ),
              if (onContinue case final onContinue?) ...[
                Padding(
                  padding: const .symmetric(horizontal: 6, vertical: 4),
                  child: Text(
                    l10n.assistant.truncatedNotice,
                    style: context.theme.typography.labelSmall.onSurfaceVariant,
                  ),
                ),
                _BubbleActionButton(
                  icon: LucideIcons.arrowRight,
                  label: l10n.assistant.continueTurn,
                  onTap: onContinue,
                ),
              ],
              if (hasTokens)
                Padding(
                  padding: const .symmetric(horizontal: 6, vertical: 4),
                  child: DefaultTextStyle.merge(
                    style: context.theme.typography.labelSmall.onSurfaceVariant,
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        Icon(
                          LucideIcons.arrowUp,
                          size: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 2),
                        Text(_compactTokens(inputTokens)),
                        const SizedBox(width: 8),
                        Icon(
                          LucideIcons.arrowDown,
                          size: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 2),
                        Text(_compactTokens(outputTokens)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _toolNotice(
  BuildContext context,
  AssistantToolCall call,
  int index, {
  bool awaiting = false,
}) {
  final spec = AssistantToolRegistry.byId(call.name);
  final display = spec == null
      ? null
      : assistantToolDisplay(context, spec.tool);
  final title = display?.title ?? call.name;
  final stateKey = call.callId.isEmpty ? 'tool#$index' : call.callId;
  if (awaiting) {
    return AssistantNotice(
      key: ValueKey(stateKey),
      icon: display?.icon ?? LucideIcons.wrench,
      kind: title,
      summary: context.l10n.assistant.toolAwaitingConfirm,
    );
  }
  if (!call.done) {
    return AssistantNotice(key: ValueKey(stateKey), kind: title);
  }
  final input = toolCallData(call).input;
  return AssistantNotice(
    key: ValueKey(stateKey),
    stateKey: stateKey,
    icon: display?.icon ?? LucideIcons.wrench,
    kind: title,
    summary: AssistantToolRegistry.summaryOf(call),
    detail: input.isEmpty && call.result.isEmpty
        ? null
        : (context) => AssistantToolDetail(args: input, result: call.result),
  );
}

Widget _fullWidth(Widget child) => SizedBox(width: .infinity, child: child);

class _BubbleActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _BubbleActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    return MInkWell.fade(
      onTap: onTap,
      child: Padding(
        padding: const .symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: .min,
          children: [
            Icon(icon, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(
              label,
              style: context.theme.typography.bodySmall.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class AssistantSessionListPage extends ConsumerWidget {
  const AssistantSessionListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.assistant.settingFunctionAIAssistant),
        actions: [
          IconButton(
            tooltip: l10n.assistant.menuSettings,
            icon: const Icon(LucideIcons.settings2),
            onPressed: () => const AssistantSettingRoute().push(context),
          ),
        ],
      ),
      body: _SessionListView(
        onSelect: (session) {
          // Warm the runtime up before pushing so the conversation opens with
          // its history already loaded, the way a running session does.
          unawaited(
            ref.read(assistantSessionRegistryProvider).preload(session.id),
          );
          unawaited(
            AssistantConversationRoute(
              sessionId: session.id,
              title: session.title,
            ).push(context),
          );
        },
        onDelete: (session) => ref
            .read(assistantSessionRegistryProvider)
            .deleteSession(session.id),
        padding: .only(bottom: 8 + MediaQuery.paddingOf(context).bottom),
      ),
    );
  }
}

@visibleForTesting
enum SessionHistoryBucket { today, last7, earlier }

typedef SessionHistoryGroup = ({
  SessionHistoryBucket bucket,
  List<ChatSession> sessions,
});

@visibleForTesting
List<SessionHistoryGroup> sessionHistoryGroups(
  List<ChatSession> sessions, {
  required DateTime now,
}) {
  final local = now.toLocal();
  final today = DateTime(local.year, local.month, local.day);
  final weekAgo = today.subtract(const Duration(days: 7));
  final buckets = <SessionHistoryBucket, List<ChatSession>>{};
  for (final session in sessions) {
    final at = session.updatedAt.toLocal();
    final bucket = !at.isBefore(today)
        ? SessionHistoryBucket.today
        : !at.isBefore(weekAgo)
        ? SessionHistoryBucket.last7
        : SessionHistoryBucket.earlier;
    (buckets[bucket] ??= <ChatSession>[]).add(session);
  }
  return [
    for (final bucket in SessionHistoryBucket.values)
      if (buckets[bucket] case final list?) (bucket: bucket, sessions: list),
  ];
}

sealed class _HistoryEntry {
  const _HistoryEntry();
}

final class _HistoryHeader extends _HistoryEntry {
  final SessionHistoryBucket bucket;

  const _HistoryHeader(this.bucket);
}

final class _HistoryRow extends _HistoryEntry {
  final ChatSession session;
  final SessionHistoryBucket bucket;

  const _HistoryRow(this.session, this.bucket);
}

class _SessionListView extends ConsumerStatefulWidget {
  final void Function(ChatSession session) onSelect;

  final void Function(ChatSession session) onDelete;

  final EdgeInsetsGeometry padding;

  const _SessionListView({
    required this.onSelect,
    required this.onDelete,
    this.padding = EdgeInsets.zero,
  });

  @override
  ConsumerState<_SessionListView> createState() => _SessionListViewState();
}

class _SessionListViewState extends ConsumerState<_SessionListView> {
  List<ChatSession>? _sessions;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref
        .read(chatRepositoryProvider)
        .sessionEvents
        .listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final sessions = await ref.read(chatRepositoryProvider).getAllSessions();
    if (mounted) setState(() => _sessions = sessions);
  }

  List<_HistoryEntry> _entries(List<ChatSession> sessions) {
    return [
      for (final group in sessionHistoryGroups(
        sessions,
        now: DateTime.now(),
      )) ...[
        _HistoryHeader(group.bucket),
        for (final session in group.sessions)
          _HistoryRow(session, group.bucket),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    if (sessions == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (sessions.isEmpty) return const _EmptySessions();
    final registry = ref.watch(assistantSessionRegistryProvider);
    return ListenableBuilder(
      listenable: registry,
      builder: (context, _) {
        final entries = _entries(sessions);
        return ListView.builder(
          padding: widget.padding,
          itemCount: entries.length,
          itemBuilder: (context, index) => switch (entries[index]) {
            _HistoryHeader(:final bucket) => _HistoryGroupLabel(bucket),
            _HistoryRow(:final session, :final bucket) => _sessionRow(
              registry,
              session,
              bucket,
            ),
          },
        );
      },
    );
  }

  Widget _sessionRow(
    AssistantSessionRegistry registry,
    ChatSession session,
    SessionHistoryBucket bucket,
  ) {
    // Warm the runtime as soon as the row is built (visible or within the
    // cache extent) so a tap opens with the history already in memory; the
    // registry drops warm-but-unopened controllers again after a grace.
    unawaited(registry.preload(session.id));
    return _SessionTile(
      session: session,
      bucket: bucket,
      running: registry.isRunning(session.id),
      onTap: () => widget.onSelect(session),
      onDelete: () => widget.onDelete(session),
    );
  }
}

class _HistoryGroupLabel extends StatelessWidget {
  final SessionHistoryBucket bucket;

  const _HistoryGroupLabel(this.bucket);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = switch (bucket) {
      .today => l10n.assistant.historyToday,
      .last7 => l10n.assistant.historyLast7,
      .earlier => l10n.assistant.historyEarlier,
    };
    return Padding(
      padding: const .fromLTRB(16, 18, 16, 4),
      child: Text(
        label,
        style: context.theme.typography.labelSmall.onSurfaceVariant,
      ),
    );
  }
}

class _EmptySessions extends ConsumerStatefulWidget {
  const _EmptySessions();

  @override
  ConsumerState<_EmptySessions> createState() => _EmptySessionsState();
}

class _EmptySessionsState extends ConsumerState<_EmptySessions> {
  late final _repo = ref.read(llmProviderRepositoryProvider);
  late final StreamSubscription<void> _subscription;
  LlmProvider? _provider;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _subscription = _repo.providerEvents.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final provider = await _repo.getActiveProvider();
    if (!mounted) return;
    setState(() {
      _provider = provider;
      _loaded = true;
    });
  }

  Future<void> _hideAssistant() async {
    final confirmed = await MAlert.confirm(
      context,
      icon: LucideIcons.eyeOff,
      title: context.l10n.assistant.hideAssistantTitle,
      message: context.l10n.assistant.hideAssistantMessage,
      confirmLabel: context.l10n.common.hide,
    );
    if (!confirmed || !mounted) return;
    final bottom = MediaQuery.paddingOf(context).bottom + 12;
    MSnackbar.show(
      context,
      message: context.l10n.assistant.assistantHidden,
      action: MSnackbarAction(
        label: context.l10n.common.undo,
        onPressed: () => MoodiaryKVs.assistantEnabled.set(true),
      ),
      bottom: bottom,
    );
    MoodiaryKVs.assistantEnabled.set(false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final scheme = context.theme.colors;
    final l10n = context.l10n;
    final connected = _provider != null;
    final (icon, title, actionLabel, action) = connected
        ? (
            LucideIcons.messagesSquare,
            l10n.assistant.historyEmpty,
            l10n.assistant.newChat,
            () => const AssistantConversationRoute().push(context),
          )
        : (
            LucideIcons.cloudOff,
            l10n.assistant.noModelConnected,
            l10n.assistant.connectModel,
            () => const AssistantProvidersRoute().push(context),
          );
    return Center(
      child: Column(
        mainAxisSize: .min,
        children: [
          Icon(icon, size: 48, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(title, style: context.theme.typography.titleMedium.onSurface),
          const SizedBox(height: 24),
          FilledButton(onPressed: action, child: Text(actionLabel)),
          if (!connected) ...[
            const SizedBox(height: 4),
            TextButton(
              onPressed: _hideAssistant,
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
              ),
              child: Text(l10n.assistant.hideAssistant),
            ),
          ],
        ],
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  final ChatSession session;
  final SessionHistoryBucket bucket;
  final bool running;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _SessionTile({
    required this.session,
    required this.bucket,
    required this.running,
    required this.onTap,
    required this.onDelete,
  });

  String _time() => switch (bucket) {
    .today => TimeFormat.clock(session.updatedAt),
    .last7 => TimeFormat.weekdayShort(session.updatedAt),
    .earlier => TimeFormat.relative(session.updatedAt),
  };

  Future<bool> _confirmDelete(BuildContext context) async {
    final l10n = context.l10n;
    return MAlert.confirm(
      context,
      title: l10n.common.delete,
      message: _sessionTitle(session, l10n),
      confirmLabel: l10n.common.delete,
      isDestructive: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final typography = context.theme.typography;
    final l10n = context.l10n;
    return Dismissible(
      key: ValueKey(session.id),
      direction: .endToStart,
      confirmDismiss: (_) => _confirmDelete(context),
      onDismissed: (_) => onDelete(),
      background: ColoredBox(
        color: scheme.errorContainer,
        child: Align(
          alignment: .centerRight,
          child: Padding(
            padding: const .only(right: 20),
            child: Icon(
              LucideIcons.trash2,
              size: 20,
              color: scheme.onErrorContainer,
            ),
          ),
        ),
      ),
      child: MInkWell(
        onTap: onTap,
        child: Padding(
          padding: const .symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _sessionTitle(session, l10n),
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: typography.bodyMedium.onSurface,
                ),
              ),
              const SizedBox(width: 12),
              if (running) ...[
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    semanticsLabel: l10n.assistant.thinking,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text(_time(), style: typography.labelSmall.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullscreenComposerPage extends StatefulWidget {
  final String text;

  const _FullscreenComposerPage({required this.text});

  @override
  State<_FullscreenComposerPage> createState() =>
      _FullscreenComposerPageState();
}

class _FullscreenComposerPageState extends State<_FullscreenComposerPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.text,
  )..selection = TextSelection.collapsed(offset: widget.text.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.assistant.composerFullscreen),
        actions: [
          Padding(
            padding: const .only(right: 8),
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(_controller.text),
              child: Text(l10n.common.ok),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const .fromLTRB(16, 8, 16, 16),
          child: MField(
            controller: _controller,
            autofocus: true,
            maxLines: null,
            expands: true,
            variant: .plain,
            showClear: false,
            hintText: l10n.assistant.inputHint,
          ),
        ),
      ),
    );
  }
}
