import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moodiary_assistant/src/application/assistant_session_controller.dart';

/// Application-level owner of every live conversation runtime.
///
/// Controllers are keyed by session id so multiple conversations can generate
/// concurrently. A controller is released when no page is attached and it has
/// no running/auxiliary work left.
class AssistantSessionRegistry extends ChangeNotifier {
  AssistantSessionRegistry(this._deps);

  final AssistantSessionDeps _deps;

  final Map<String, AssistantSessionController> _sessions = {};

  final Set<AssistantSessionController> _drafts = {};

  final Map<AssistantSessionController, VoidCallback> _listeners = {};

  Set<String> _lastRunning = const {};

  bool _lastHasRunning = false;

  bool _disposed = false;

  AssistantSessionDeps get deps => _deps;

  Set<String> get runningSessionIds {
    final running = <String>{};
    for (final entry in _sessions.entries) {
      if (entry.value.isRunning) running.add(entry.key);
    }
    return running;
  }

  /// Whether any session (including an unbound draft) is generating. Used by
  /// background keep-alive coordination.
  bool get hasRunning =>
      _sessions.values.any((c) => c.isRunning) ||
      _drafts.any((c) => c.isRunning);

  bool isRunning(String sessionId) => _sessions[sessionId]?.isRunning ?? false;

  Future<AssistantSessionController?> acquireSession(String sessionId) async {
    final existing = _sessions[sessionId];
    if (existing != null) {
      existing.attach();
      return existing;
    }
    final session = await _deps.chats.getSession(sessionId);
    if (session == null || _disposed) return null;
    final raced = _sessions[sessionId];
    if (raced != null) {
      raced.attach();
      return raced;
    }
    final controller = AssistantSessionController(
      deps: _deps,
      initialSession: session,
      onSessionBound: _bind,
    );
    try {
      await controller.load();
    } catch (_) {
      controller.dispose();
      rethrow;
    }
    if (_disposed) {
      controller.dispose();
      return null;
    }
    final winner = _sessions[sessionId];
    if (winner != null) {
      controller.dispose();
      winner.attach();
      return winner;
    }
    _sessions[sessionId] = controller;
    _watch(controller);
    controller.attach();
    _notifyRunning();
    return controller;
  }

  AssistantSessionController acquireDraft({
    List<String> attachedDiaryIds = const [],
  }) {
    final controller = AssistantSessionController(
      deps: _deps,
      draftAttachedDiaryIds: attachedDiaryIds,
      onSessionBound: _bind,
    );
    _drafts.add(controller);
    _watch(controller);
    controller.attach();
    return controller;
  }

  void release(AssistantSessionController controller) {
    controller.detach();
    if (controller.canRelease) _scheduleRelease(controller);
  }

  Future<void> deleteSession(String sessionId) async {
    final controller = _sessions[sessionId];
    if (controller != null) {
      // Disposing stops the stream and declines any pending approval before
      // the row disappears, so a late reply can never be written back.
      _removeController(controller);
    }
    await _deps.chats.deleteSession(sessionId);
    _notifyRunning();
  }

  void _bind(AssistantSessionController controller, String sessionId) {
    if (_disposed) return;
    _drafts.remove(controller);
    final existing = _sessions[sessionId];
    if (existing != null && !identical(existing, controller)) {
      _removeController(existing);
    }
    _sessions[sessionId] = controller;
    _notifyRunning();
  }

  void _watch(AssistantSessionController controller) {
    void listener() {
      if (_disposed) return;
      _notifyRunning();
      if (controller.canRelease) _scheduleRelease(controller);
    }

    _listeners[controller] = listener;
    controller.addListener(listener);
  }

  bool _owns(AssistantSessionController controller) =>
      _sessions.containsValue(controller) || _drafts.contains(controller);

  void _scheduleRelease(AssistantSessionController controller) {
    scheduleMicrotask(() {
      if (_disposed) return;
      if (!_owns(controller)) return;
      if (!controller.canRelease) return;
      _removeController(controller);
    });
  }

  void _removeController(AssistantSessionController controller) {
    final listener = _listeners.remove(controller);
    if (listener != null) controller.removeListener(listener);
    _sessions.removeWhere((_, value) => identical(value, controller));
    _drafts.remove(controller);
    controller.dispose();
    _notifyRunning();
  }

  void _notifyRunning() {
    if (_disposed) return;
    final next = runningSessionIds;
    final any = hasRunning;
    if (setEquals(next, _lastRunning) && any == _lastHasRunning) return;
    _lastRunning = next;
    _lastHasRunning = any;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final entry in _listeners.entries) {
      entry.key.removeListener(entry.value);
    }
    _listeners.clear();
    final controllers = {..._sessions.values, ..._drafts};
    _sessions.clear();
    _drafts.clear();
    for (final controller in controllers) {
      controller.dispose();
    }
    super.dispose();
  }
}
