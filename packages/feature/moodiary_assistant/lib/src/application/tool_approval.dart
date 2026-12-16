import 'dart:async';

import 'package:moodiary_assistant/src/data/assistant_defs.dart';

class ToolApprovalRequest {
  final String callId;
  final AssistantTool tool;
  final Map<String, dynamic> args;
  final AssistantToolTier tier;

  const ToolApprovalRequest({
    required this.callId,
    required this.tool,
    required this.args,
    required this.tier,
  });
}

// 每个等待中的确认都要能被停止、退出页面或超时收掉，否则 Rust 那条 run 永远挂着。
// 页面全部离开时暂停超时计时（后台挂起等用户回来），重新挂载后重新计时。
class ToolApprovalGate {
  ToolApprovalGate({this.timeout = const Duration(minutes: 5)});

  final Duration timeout;

  final Map<String, Completer<bool>> _pending = {};

  final Map<String, Timer> _timers = {};

  bool _armed = true;

  bool get hasPending => _pending.isNotEmpty;

  /// Whether timeout countdown is active. Disabled while no chat page is
  /// attached to the session so background approvals wait for the user.
  void setForeground(bool foreground) {
    if (_armed == foreground) return;
    _armed = foreground;
    if (foreground) {
      for (final id in _pending.keys.toList()) {
        _arm(id);
      }
    } else {
      for (final timer in _timers.values) {
        timer.cancel();
      }
      _timers.clear();
    }
  }

  Future<bool> request(String callId) {
    final completer = Completer<bool>();
    _pending[callId] = completer;
    if (_armed) _arm(callId);
    return completer.future;
  }

  void _arm(String callId) {
    if (!_armed || !_pending.containsKey(callId)) return;
    _timers.remove(callId)?.cancel();
    _timers[callId] = Timer(timeout, () => resolve(callId, false));
  }

  void resolve(String callId, bool approved) {
    _timers.remove(callId)?.cancel();
    final completer = _pending.remove(callId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(approved);
    }
  }

  void declineAll() {
    for (final id in _pending.keys.toList()) {
      resolve(id, false);
    }
  }
}
