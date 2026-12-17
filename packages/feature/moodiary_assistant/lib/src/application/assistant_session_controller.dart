import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moodiary_assistant/src/application/assistant_session_config.dart';
import 'package:moodiary_assistant/src/application/chat_controller.dart';
import 'package:moodiary_assistant/src/application/chat_items.dart';
import 'package:moodiary_assistant/src/application/context_compaction_controller.dart';
import 'package:moodiary_assistant/src/application/diary_citation.dart';
import 'package:moodiary_assistant/src/application/session_title_controller.dart';
import 'package:moodiary_assistant/src/application/tool_approval.dart';
import 'package:moodiary_assistant/src/data/assistant.dart';
import 'package:moodiary_assistant/src/data/assistant_defs.dart';
import 'package:moodiary_assistant/src/data/assistant_tools.dart';
import 'package:moodiary_assistant/src/data/chat_repository.dart';
import 'package:moodiary_assistant/src/data/llm_preset_repository.dart';
import 'package:moodiary_assistant/src/data/llm_provider_repository.dart';
import 'package:moodiary_assistant/src/data/memory_repository.dart';
import 'package:moodiary_assistant/src/data/model_resolver.dart';
import 'package:moodiary_assistant/src/data/tool_call_data.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_semantic/moodiary_semantic.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

enum AssistantSubmitResult { ignored, queued, started }

/// Dependencies needed by [AssistantSessionController]. Built once by the
/// keep-alive registry provider so controllers can outlive pages.
class AssistantSessionDeps {
  const AssistantSessionDeps({
    required this.service,
    required this.chats,
    required this.providers,
    required this.presets,
    required this.memories,
    required this.index,
    required this.resolver,
    required this.configResolver,
  });

  final AssistantService service;
  final ChatRepository chats;
  final LlmProviderRepository providers;
  final LlmPresetRepository presets;
  final MemoryRepository memories;
  final EmbedIndexService index;
  final ModelResolver resolver;
  final AssistantSessionConfigResolver configResolver;
}

/// Runtime owner of one conversation's generation. Lives in
/// [AssistantSessionRegistry] rather than a page State, so leaving the chat
/// page or backgrounding the app does not cancel the stream.
class AssistantSessionController extends ChangeNotifier {
  AssistantSessionController({
    required AssistantSessionDeps deps,
    ChatSession? initialSession,
    List<String> draftAttachedDiaryIds = const [],
    this.onSessionBound,
  }) : _deps = deps,
       _chat = AssistantChatController(repository: deps.chats),
       _session = initialSession,
       _sessionId = initialSession?.id,
       _draftAttachedDiaryIds = List.of(
         draftAttachedDiaryIds.take(assistantMaxAttachedDiaries),
       ) {
    _chat.sessionId = _sessionId;
    _compaction = ContextCompactionController(deps.service, deps.resolver);
    _title = SessionTitleController(deps.service, deps.resolver);
  }

  final AssistantSessionDeps _deps;
  final AssistantChatController _chat;
  late final ContextCompactionController _compaction;
  late final SessionTitleController _title;

  /// Called when a draft conversation creates its persisted session.
  final void Function(AssistantSessionController controller, String sessionId)?
  onSessionBound;

  ChatSession? _session;
  String? _sessionId;
  List<String> _draftAttachedDiaryIds;

  AssistantSessionConfig _activeConfig = AssistantSessionConfig.empty;

  StreamSubscription<AssistantStreamEvent>? _streamSub;
  AssistantTurn? _streamingMessage;

  DateTime? _reasoningStart;
  String _streamingReasoning = '';
  int _thinkingMillis = 0;
  bool _thinkingActive = false;

  List<String> _staleReplyIds = [];

  int _generation = 0;

  bool _running = false;
  bool _truncated = false;
  int _lastTurnInputTokens = 0;

  final ToolApprovalGate _approvalGate = ToolApprovalGate();
  ToolApprovalRequest? _approval;

  AssistantPermissionMode? _sessionPermission;
  String? _queuedText;

  int _attached = 0;
  int _auxTasks = 0;
  bool _disposed = false;

  AssistantChatController get chat => _chat;
  ChatSession? get session => _session;
  String? get sessionId => _sessionId;
  bool get isRunning => _running;
  bool get isBusy => _running || _auxTasks > 0;
  int get attachedCount => _attached;
  bool get canRelease => _attached <= 0 && !isBusy;
  int get lastTurnInputTokens => _lastTurnInputTokens;
  ToolApprovalRequest? get pendingApproval => _approval;
  AssistantPermissionMode? get sessionPermission => _sessionPermission;
  AssistantPermissionMode get permissionMode =>
      _sessionPermission ??
      AssistantPermissionMode.fromId(MoodiaryKVs.assistantPermissionMode.get());

  List<String> get attachedDiaryIds {
    final raw = _session?.attachedDiaryIds ?? _draftAttachedDiaryIds;
    if (raw.length <= assistantMaxAttachedDiaries) return raw;
    return raw.take(assistantMaxAttachedDiaries).toList(growable: false);
  }

  bool get hasPendingCompaction {
    final session = _session;
    if (session == null) return false;
    return _compaction.hasPending(
      session: session,
      orderedMessages: _compactionMessages(),
    );
  }

  void attach() {
    _attached++;
    _approvalGate.setForeground(true);
  }

  void detach() {
    if (_attached > 0) _attached--;
    _approvalGate.setForeground(_attached > 0);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _beginAux() {
    _auxTasks++;
    _notify();
  }

  void _endAux() {
    if (_auxTasks > 0) _auxTasks--;
    _notify();
  }

  Future<void> load() async {
    final session = _session;
    if (session == null) return;
    await _chat.loadSession(session.id);
    if (_disposed) return;
    _syncCompactionNotice();
    _syncModelSwitchNotices();
  }

  Future<void> updateSession(ChatSession updated) async {
    await _deps.chats.upsertSession(updated);
    if (_disposed || _session?.id != updated.id) return;
    _session = updated;
    _syncModelSwitchNotices();
    _syncCompactionNotice();
    _notify();
  }

  void setPermissionMode(AssistantPermissionMode? mode) {
    if (_sessionPermission == mode) return;
    _sessionPermission = mode;
    _notify();
  }

  Future<void> setAttachedDiaryIds(List<String> ids) async {
    final seen = <String>{};
    final next = [
      for (final id in ids)
        if (id.isNotEmpty && seen.add(id)) id,
    ].take(assistantMaxAttachedDiaries).toList(growable: false);
    if (listEquals(next, attachedDiaryIds)) return;
    final session = _session;
    if (session == null) {
      _draftAttachedDiaryIds = next;
      _notify();
      return;
    }
    final updated = session.copyWith(attachedDiaryIds: next);
    await _deps.chats.upsertSession(updated);
    if (_disposed || _session?.id != session.id) return;
    _session = updated;
    _notify();
  }

  /// 待发送的引用随消息一起落库，发送时消费掉，不再常驻输入区。
  void _consumeAttachedDiaryIds() {
    final session = _session;
    if (session == null) {
      _draftAttachedDiaryIds = const [];
      return;
    }
    if (session.attachedDiaryIds.isEmpty) return;
    final updated = session.copyWith(attachedDiaryIds: const []);
    _session = updated;
    unawaited(_deps.chats.upsertSession(updated));
  }

  Future<AssistantSubmitResult> submit(
    String text, {
    String imageName = '',
    required AssistantSessionConfig config,
  }) async {
    text = text.trim();
    if (_approval != null && text.isNotEmpty) {
      _queuedText = [?_queuedText, text].join('\n');
      resolveApproval(false);
      return AssistantSubmitResult.queued;
    }
    if ((text.isEmpty && imageName.isEmpty) || _running) {
      return AssistantSubmitResult.ignored;
    }
    _activeConfig = config;
    final gen = ++_generation;
    _staleReplyIds = [];
    final base = DateTime.timestamp();
    final citedIds = attachedDiaryIds;
    final userMsg = AssistantTurn.user(
      citedIds.isEmpty ? text : citeDiaries(text, citedIds),
      imageName: imageName,
      createdAt: base,
    );
    _chat.add(userMsg);
    _consumeAttachedDiaryIds();
    _setRunning(true);
    final imageLabel = l10n.assistant.imageMessageLabel;
    unawaited(
      _generate(
        gen: gen,
        sessionSeedText: text.isEmpty ? imageLabel : text,
        userMessage: userMsg,
        placeholderAt: base.add(const Duration(milliseconds: 1)),
        config: config,
      ),
    );
    return AssistantSubmitResult.started;
  }

  Future<void> regenerate({required AssistantSessionConfig config}) async {
    if (_running) return;
    _activeConfig = config;
    final gen = ++_generation;
    _streamSub?.cancel();
    _streamSub = null;
    _streamingMessage = null;

    final items = _chat.items;
    var lastUserIdx = -1;
    for (var i = items.length - 1; i >= 0; i--) {
      final m = items[i];
      if (m is AssistantTurn && m.fromUser) {
        lastUserIdx = i;
        break;
      }
    }
    if (lastUserIdx == -1) return;
    final userMsg = items[lastUserIdx] as AssistantTurn;

    _setRunning(true);
    final trailing = items.sublist(lastUserIdx + 1).toList();
    _chat.batch(() {
      for (final m in trailing) {
        _chat.remove(m);
        if (m is AssistantTurn) _staleReplyIds.add(m.id);
      }
    });
    _syncModelSwitchNotices();
    if (_disposed || gen != _generation) return;

    await _generate(
      gen: gen,
      sessionSeedText: splitDiaryCitations(userMsg.text).text,
      userMessage: userMsg,
      placeholderAt: DateTime.timestamp(),
      config: config,
    );
  }

  Future<void> continueTurn({required AssistantSessionConfig config}) async {
    if (_running || _session == null) return;
    _activeConfig = config;
    final gen = ++_generation;
    _staleReplyIds = [];
    final base = DateTime.timestamp();
    final userMsg = AssistantTurn.user(continueTurnMarker, createdAt: base);
    _chat.add(userMsg);
    _setRunning(true);
    await _generate(
      gen: gen,
      sessionSeedText: '',
      userMessage: userMsg,
      placeholderAt: base.add(const Duration(milliseconds: 1)),
      config: config,
    );
  }

  String? stop({bool restoreQueued = true}) {
    if (!_running) return null;
    final queued = _queuedText;
    _queuedText = null;
    _approvalGate.declineAll();
    _generation++;
    _streamSub?.cancel();
    _streamSub = null;
    _finalizeStreaming(persist: true);
    _setRunning(false);
    return restoreQueued ? queued : null;
  }

  void resolveApproval(bool approved) {
    final id = _approval?.callId;
    if (id == null) return;
    _approval = null;
    _approvalGate.resolve(id, approved);
    _notify();
  }

  void _setRunning(bool value) {
    if (_running == value) return;
    _running = value;
    _notify();
  }

  Future<void> _generate({
    required int gen,
    required String sessionSeedText,
    required AssistantTurn userMessage,
    required DateTime placeholderAt,
    required AssistantSessionConfig config,
  }) async {
    try {
      await _runGenerate(
        gen: gen,
        sessionSeedText: sessionSeedText,
        userMessage: userMessage,
        placeholderAt: placeholderAt,
        config: config,
      );
    } catch (e) {
      if (_disposed || gen != _generation) return;
      _appendDelta(l10n.assistant.requestFailed(error: '$e'));
      _finalizeStreaming(persist: false);
      _setRunning(false);
    }
  }

  Future<void> _runGenerate({
    required int gen,
    required String sessionSeedText,
    required AssistantTurn userMessage,
    required DateTime placeholderAt,
    required AssistantSessionConfig config,
  }) async {
    final toolsActive = config.canUseTools;
    final memoryEnabled =
        toolsActive && (MoodiaryKVs.assistantMemoryEnabled.get() ?? true);
    final webEnabled =
        toolsActive && (MoodiaryKVs.assistantWebEnabled.get() ?? false);
    final allowedTools = memoryEnabled && webEnabled
        ? null
        : toolIdsFor(memoryEnabled: memoryEnabled, webEnabled: webEnabled);
    final factCount = memoryEnabled ? await _deps.memories.count() : null;
    if (_disposed || gen != _generation) return;
    final systemPrompt = buildStableSystemPrompt(
      toolsEnabled: toolsActive,
      memoryEnabled: memoryEnabled,
      userNotes: MoodiaryKVs.assistantUserNotes.get() ?? '',
      confirmsWrites: toolsActive && permissionMode.confirmsWrites,
      webEnabled: webEnabled,
    );
    final volatilePrefix = buildTurnContext(
      nowLocal: DateTime.now(),
      factCount: factCount,
      semanticSearch: _deps.index.enabled,
    );

    _resetThinkingState();
    _truncated = false;
    _lastTurnInputTokens = 0;
    final placeholder = AssistantTurn.assistant(
      '',
      streaming: true,
      createdAt: placeholderAt,
      model: config.modelId,
      providerId: config.providerId,
    );
    _chat.beginStreaming(placeholder);
    _streamingMessage = placeholder;
    _syncModelSwitchNotices();

    final history = _buildHistory(config);

    final request = _buildRequest(
      config,
      history,
      systemPrompt: systemPrompt,
      volatilePrefix: volatilePrefix,
      toolsActive: toolsActive,
      allowedTools: allowedTools,
      toolGate: _gateTool,
    );
    if (_disposed || gen != _generation) return;
    if (request == null) {
      _appendDelta(l10n.assistant.needProvider);
      _finalizeStreaming(persist: false);
      _setRunning(false);
      return;
    }

    final session = await _ensureSession(config, sessionSeedText, gen);
    if (_disposed || gen != _generation) return;
    if (session != null) {
      await _chat.persist(userMessage);
      if (_disposed || gen != _generation) return;
    }

    final needApiKeyText = l10n.assistant.needApiKey;
    var errored = false;
    try {
      _streamSub = _deps.service
          .chat(request)
          .listen(
            (event) {
              if (gen != _generation) return;
              switch (event) {
                case AssistantTextDelta(:final text):
                  _appendDelta(text);
                case AssistantReasoningDelta(:final text):
                  _appendReasoning(text);
                case AssistantToolCallEvent():
                  _freezeThinkingOnTool();
                case AssistantToolStartedEvent(
                  :final callId,
                  :final name,
                  :final argsJson,
                ):
                  _applyToolStarted(callId, name, argsJson);
                case AssistantToolFinishedEvent(:final callId, :final result):
                  _applyToolFinished(callId, result);
                case AssistantUsageEvent(
                  :final inputTokens,
                  :final outputTokens,
                ):
                  _applyUsage(inputTokens, outputTokens);
                case AssistantTurnEvent():
                  _applyTurn(event);
                case AssistantTurnDiscardedEvent():
                  _discardTurn();
              }
            },
            onError: (Object e) {
              if (gen != _generation) return;
              errored = true;
              if (e is AssistantNotConfiguredException) {
                _appendDelta(needApiKeyText);
              } else {
                _appendDelta(
                  l10n.assistant.streamError(error: _errorText(l10n, e)),
                );
              }
              _finalizeStreaming(persist: true);
              _setRunning(false);
              _scheduleCompact(config);
              unawaited(_flushQueued());
            },
            onDone: () {
              if (gen != _generation) return;
              if (errored) return;
              _finalizeStreaming(persist: true);
              _setRunning(false);
              _scheduleCompact(config);
              unawaited(_flushQueued());
            },
          );
    } catch (e) {
      _appendDelta(l10n.assistant.requestFailed(error: '$e'));
      _finalizeStreaming(persist: false);
      _setRunning(false);
    }
  }

  AssistantChatRequest? _buildRequest(
    AssistantSessionConfig config,
    List<AssistantMessage> history, {
    required String systemPrompt,
    required String volatilePrefix,
    required bool toolsActive,
    List<String>? allowedTools,
    AssistantToolGate? toolGate,
  }) {
    final provider = config.provider;
    if (provider == null || config.apiKey.isEmpty) return null;
    final route = _deps.resolver.resolve(provider, config.modelId);
    return AssistantChatRequest(
      type: route.protocol,
      baseUrl: route.baseUrl,
      apiKey: config.apiKey,
      model: route.modelId,
      systemPrompt: systemPrompt,
      volatilePrefix: volatilePrefix,
      maxTokens: config.maxTokens,
      history: history,
      reasoning: resolveReasoning(
        level: config.effectiveLevel,
        model: config.activeModel,
        maxTokens: config.maxTokens,
      ),
      tools: toolsActive,
      allowedTools: allowedTools,
      toolGate: toolGate,
      acceptsImage: config.canSendImage,
    );
  }

  List<AssistantMessage> _buildHistory(AssistantSessionConfig config) {
    final allowImages = config.historyAllowsImages;

    final raw =
        <
          ({String id, AssistantRole role, String content, String? imagePath})
        >[];
    for (final m in _chat.items) {
      if (m is! AssistantTurn) continue;
      final hasImage = m.imageName.isNotEmpty;
      var content = !m.fromUser
          ? _withToolRecord(m, config)
          : m.text == continueTurnMarker
          ? continueTurnForModel
          : diaryCitationForModel(m.text);
      if (hasImage && !allowImages) {
        content = content.isEmpty
            ? assistantImagePlaceholder
            : '$assistantImagePlaceholder\n\n$content';
      }
      if (content.isEmpty && !(hasImage && allowImages)) continue;
      raw.add((
        id: m.id,
        role: m.fromUser ? AssistantRole.user : AssistantRole.assistant,
        content: content,
        imagePath: hasImage && allowImages
            ? AppFiles.getRealPath('image', m.imageName)
            : null,
      ));
    }

    final session = _session;
    final summary = session?.compactedSummary;
    final watermark = session?.compactedUpToMessageId;
    var start = 0;
    if (summary != null && summary.isNotEmpty && watermark != null) {
      final at = raw.indexWhere((e) => e.id == watermark);
      if (at >= 0) start = at + 1;
    }
    final kept = raw.sublist(start);

    final result = <AssistantMessage>[];
    if (start > 0 && summary != null && summary.isNotEmpty) {
      result
        ..add(.user('[Summary of earlier conversation]\n$summary'))
        ..add(const .assistant('Understood — I have the earlier context.'));
    }

    for (final e in kept) {
      if (e.imagePath == null &&
          result.isNotEmpty &&
          result.last.role == e.role &&
          result.last.imagePath == null) {
        result.last = AssistantMessage(
          e.role,
          '${result.last.content}\n\n${e.content}',
        );
      } else {
        result.add(AssistantMessage(e.role, e.content, imagePath: e.imagePath));
      }
    }
    return result;
  }

  String _errorText(Translations l10n, Object error) =>
      switch (assistantErrorCode(error)) {
        'max_turns' => l10n.assistant.errorMaxTurns,
        'unknown_tool' => l10n.assistant.errorUnknownTool,
        'cancelled' => l10n.assistant.errorCancelled,
        _ => '$error',
      };

  String _withToolRecord(AssistantTurn turn, AssistantSessionConfig config) {
    if (!config.canUseTools) return turn.text;
    final record = AssistantToolRegistry.recordOf(turn.toolCalls);
    if (record.isEmpty) return turn.text;
    return turn.text.isEmpty ? record : '$record\n\n${turn.text}';
  }

  Future<ChatSession?> _ensureSession(
    AssistantSessionConfig config,
    String firstUserText,
    int gen,
  ) async {
    final existing = _session;
    if (existing != null) return existing;
    final provider = config.provider;
    if (provider == null) return null;
    final session = ChatSession.create(
      providerId: provider.id,
      model: config.modelId,
      reasoningEffort: config.reasoningLevel ?? reasoningFollowValue,
    );
    await _deps.chats.upsertSession(session);
    if (_disposed || gen != _generation) return null;
    _session = session;
    _sessionId = session.id;
    _chat.sessionId = session.id;
    onSessionBound?.call(this, session.id);
    _startTitle(session, firstUserText, config);
    _notify();
    return session;
  }

  void _startTitle(
    ChatSession session,
    String firstUserText,
    AssistantSessionConfig config,
  ) {
    if (config.provider == null || config.apiKey.isEmpty) return;
    _beginAux();
    unawaited(() async {
      try {
        await _generateTitle(session, firstUserText, config);
      } catch (_) {
        // Title generation is best-effort; failures never affect the reply.
      } finally {
        _endAux();
      }
    }());
  }

  Future<void> _generateTitle(
    ChatSession session,
    String firstUserText,
    AssistantSessionConfig config,
  ) async {
    final provider = config.provider;
    if (provider == null || config.apiKey.isEmpty) return;
    final updated = await _title.maybeTitle(
      session: session,
      firstUserText: firstUserText,
      provider: provider,
      model: config.modelId,
      apiKey: config.apiKey,
    );
    final current = _session;
    if (updated == null || _disposed || current?.id != session.id) return;
    final merged = current!.copyWith(title: updated.title);
    await _deps.chats.upsertSession(merged);
    if (_disposed || _session?.id != session.id) return;
    _session = merged;
    _notify();
  }

  Future<void> _flushQueued() async {
    final queued = _queuedText;
    _queuedText = null;
    if (queued == null || _disposed || _running) return;
    await submit(queued, config: _activeConfig);
  }

  Future<ChatSession?> maybeCompact({
    required AssistantSessionConfig config,
    bool force = false,
  }) async {
    final session = _session;
    if (session == null || (!force && _lastTurnInputTokens <= 0)) return null;
    final provider = config.provider;
    if (provider == null || config.apiKey.isEmpty) return null;
    _beginAux();
    try {
      final updated = await _compaction.maybeCompact(
        session: session,
        orderedMessages: _compactionMessages(),
        lastInputTokens: _lastTurnInputTokens,
        contextLimit: config.contextLimit,
        provider: provider,
        model: config.modelId,
        apiKey: config.apiKey,
        force: force,
      );
      final current = _session;
      if (updated == null || _disposed || current?.id != session.id) {
        return null;
      }
      final merged = current!.copyWith(
        compactedSummary: updated.compactedSummary,
        compactedUpToMessageId: updated.compactedUpToMessageId,
        compactedAt: updated.compactedAt,
        compactedInputTokensAtTrigger: updated.compactedInputTokensAtTrigger,
      );
      await _deps.chats.upsertSession(merged);
      if (_disposed || _session?.id != session.id) return null;
      _session = merged;
      _syncCompactionNotice();
      _notify();
      return merged;
    } catch (_) {
      return null;
    } finally {
      _endAux();
    }
  }

  void _scheduleCompact(AssistantSessionConfig config) {
    if (_disposed || _session == null) return;
    unawaited(maybeCompact(config: config).catchError((_) => null));
  }

  List<CompactionMessage> _compactionMessages() => [
    for (final m in _chat.items)
      if (m is AssistantTurn && !m.isEmpty)
        (
          id: m.id,
          fromUser: m.fromUser,
          text: m.text.isEmpty ? assistantImagePlaceholder : m.text,
        ),
  ];

  void _syncCompactionNotice() {
    _chat.batch(() {
      _chat.removeWhere((m) => m is AssistantCompactionNotice);
      final session = _session;
      final watermark = session?.compactedUpToMessageId;
      if (session?.compactedSummary == null || watermark == null) return;
      final idx = _chat.indexOfId(watermark);
      if (idx < 0) return;
      _chat.insertAt(idx + 1, AssistantCompactionNotice(watermark));
    });
  }

  void _syncModelSwitchNotices() {
    _chat.batch(() {
      _chat.removeWhere((m) => m is AssistantModelSwitchNotice);
      for (final notice in modelSwitchNoticesFor(_chat.items)) {
        final idx = _chat.indexOfId(notice.beforeId);
        if (idx >= 0) _chat.insertAt(idx, notice);
      }
    });
  }

  Future<void> restoreFullHistory() async {
    final session = _session;
    if (session == null || session.compactedSummary == null) return;
    final restored = session.copyWith(
      compactedSummary: null,
      compactedUpToMessageId: null,
      compactedAt: null,
      compactedInputTokensAtTrigger: null,
    );
    await _deps.chats.upsertSession(restored);
    if (_disposed || _session?.id != session.id) return;
    _session = restored;
    _syncCompactionNotice();
    _notify();
  }

  void _finalizeStreaming({required bool persist}) {
    _approvalGate.declineAll();
    final hadApproval = _approval != null;
    _approval = null;
    final cur = _streamingMessage;
    _streamingMessage = null;
    if (cur != null) {
      if (cur.text.isEmpty) {
        _chat.batch(() {
          _chat.remove(cur);
          _chat.endStreaming();
        });
      } else {
        final settled = cur.settled.copyWith(truncated: _truncated);
        _chat.batch(() {
          _chat.replace(settled);
          _chat.endStreaming();
        });
        if (persist) {
          unawaited(_chat.persist(settled));
          _purgeStaleReplies();
        }
      }
    }
    _syncModelSwitchNotices();
    if (hadApproval) _notify();
  }

  void _applyTurn(AssistantTurnEvent event) {
    _truncated = event.finishReason == 'length';
    if (event.inputTokens > 0) _lastTurnInputTokens = event.inputTokens;
  }

  void _discardTurn() {
    final cur = _streamingMessage;
    if (cur == null) return;
    _streamingReasoning = '';
    _syncReasoning(cur.copyWith(text: ''));
  }

  void _purgeStaleReplies() {
    if (_staleReplyIds.isEmpty) return;
    final ids = _staleReplyIds;
    _staleReplyIds = [];
    for (final id in ids) {
      unawaited(_chat.deleteMessage(id));
    }
  }

  void _appendDelta(String delta) {
    if (delta.isEmpty) return;
    _freezeThinkingTimer();
    final cur = _streamingMessage;
    if (cur == null) return;
    _syncReasoning(cur.copyWith(text: cur.text + delta));
  }

  void _appendReasoning(String delta) {
    if (delta.isEmpty) return;
    final cur = _streamingMessage;
    if (cur == null) return;
    _reasoningStart ??= DateTime.timestamp();
    _thinkingActive = true;
    _streamingReasoning += delta;
    _syncReasoning(cur);
  }

  void _applyToolStarted(String callId, String name, String argsJson) {
    final cur = _streamingMessage;
    if (cur == null) return;
    if (cur.toolCalls.any((c) => c.callId == callId)) return;
    final next = cur.copyWith(
      toolCalls: [
        ...cur.toolCalls,
        AssistantToolCall(callId: callId, name: name, argsJson: argsJson),
      ],
    );
    _chat.updateStreaming(next);
    _streamingMessage = next;
  }

  void _applyToolFinished(String callId, String result) {
    final cur = _streamingMessage;
    if (cur == null) return;
    final index = cur.toolCalls.indexWhere((c) => c.callId == callId);
    if (index == -1) return;
    final updated = [...cur.toolCalls];
    updated[index] = updated[index].copyWith(result: result, done: true);
    AssistantToolRegistry.prepare(updated[index]);
    final next = cur.copyWith(toolCalls: updated);
    _chat.updateStreaming(next);
    _streamingMessage = next;
  }

  void _applyUsage(int inputTokens, int outputTokens) {
    final cur = _streamingMessage;
    if (cur == null || (inputTokens <= 0 && outputTokens <= 0)) return;
    final next = cur.copyWith(
      inputTokens: _lastTurnInputTokens > 0
          ? _lastTurnInputTokens
          : inputTokens,
      outputTokens: outputTokens,
    );
    _chat.updateStreaming(next);
    _streamingMessage = next;
  }

  void _freezeThinkingOnTool() {
    if (!_thinkingActive) return;
    _freezeThinkingTimer();
    final cur = _streamingMessage;
    if (cur != null) _syncReasoning(cur);
  }

  void _freezeThinkingTimer() {
    if (!_thinkingActive) return;
    _thinkingActive = false;
    final start = _reasoningStart;
    if (start != null) {
      _thinkingMillis += DateTime.timestamp().difference(start).inMilliseconds;
      _reasoningStart = null;
    }
  }

  int _liveThinkingMillis() {
    final start = _reasoningStart;
    if (_thinkingActive && start != null) {
      return _thinkingMillis +
          DateTime.timestamp().difference(start).inMilliseconds;
    }
    return _thinkingMillis;
  }

  void _syncReasoning(AssistantTurn message) {
    var next = message;
    if (_streamingReasoning.isNotEmpty) {
      next = next.copyWith(
        reasoning: _streamingReasoning,
        thinkingMillis: _liveThinkingMillis(),
        thinkingActive: _thinkingActive,
      );
    }
    if (_streamingMessage == null) return;
    _chat.updateStreaming(next);
    _streamingMessage = next;
  }

  void _resetThinkingState() {
    _reasoningStart = null;
    _streamingReasoning = '';
    _thinkingMillis = 0;
    _thinkingActive = false;
  }

  Future<bool> _gateTool(String callId, String name, String argsJson) async {
    final spec = AssistantToolRegistry.byId(name);
    if (spec == null) return true;
    final args = decodeJsonMap(argsJson) ?? const <String, dynamic>{};
    final tier = assistantToolTier(spec.tool, args);
    if (!assistantToolNeedsConfirmation(permissionMode, tier)) return true;
    if (_disposed) return false;
    final request = ToolApprovalRequest(
      callId: callId,
      tool: spec.tool,
      args: args,
      tier: tier,
    );
    _approval = request;
    _notify();
    final approved = await _approvalGate.request(callId);
    if (_approval?.callId == callId) {
      _approval = null;
      _notify();
    }
    return approved;
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _approvalGate.setForeground(false);
    _approvalGate.declineAll();
    _streamSub?.cancel();
    _streamSub = null;
    _approval = null;
    _queuedText = null;
    _chat.dispose();
    super.dispose();
  }
}
