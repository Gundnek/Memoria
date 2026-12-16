import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_assistant/moodiary_assistant.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_native/moodiary_native.dart';

/// Keeps assistant generation alive while Moodiary is not in the foreground.
///
/// Flutter streams keep running across app lifecycle changes on their own, so
/// this widget only tracks whether any conversation is generating and whether
/// the app is in the background. Platform keep-alive hooks (Android foreground
/// service, iOS background task) hook into [_startKeepAlive] and
/// [_stopKeepAlive].
class AssistantBackgroundCoordinator extends ConsumerStatefulWidget {
  final Widget child;

  const AssistantBackgroundCoordinator({super.key, required this.child});

  @override
  ConsumerState<AssistantBackgroundCoordinator> createState() =>
      _AssistantBackgroundCoordinatorState();
}

class _AssistantBackgroundCoordinatorState
    extends ConsumerState<AssistantBackgroundCoordinator> {
  late final AppLifecycleListener _lifecycle;
  AssistantSessionRegistry? _registry;
  bool _background = false;
  bool _keepAlive = false;
  bool _nativeKeepAlive = false;
  Future<void> _keepAliveQueue = Future<void>.value();

  @override
  void initState() {
    super.initState();
    final initial = WidgetsBinding.instance.lifecycleState;
    _background = initial != null && _isBackground(initial);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycleState);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final registry = ref.read(assistantSessionRegistryProvider);
    if (identical(registry, _registry)) return;
    _registry?.removeListener(_onRunningChanged);
    _registry = registry;
    registry.addListener(_onRunningChanged);
    _syncKeepAlive();
  }

  @override
  void dispose() {
    _registry?.removeListener(_onRunningChanged);
    _lifecycle.dispose();
    super.dispose();
  }

  static bool _isBackground(AppLifecycleState state) => switch (state) {
    .resumed || .inactive => false,
    .hidden || .paused || .detached => true,
  };

  void _onLifecycleState(AppLifecycleState state) {
    final background = _isBackground(state);
    if (background == _background) return;
    _background = background;
    _syncKeepAlive();
  }

  void _onRunningChanged() => _syncKeepAlive();

  void _syncKeepAlive() {
    final active = _background && (_registry?.hasRunning ?? false);
    if (active == _keepAlive) return;
    _keepAlive = active;
    if (active) {
      _startKeepAlive();
    } else {
      _stopKeepAlive();
    }
  }

  void _startKeepAlive() => _syncPlatformKeepAlive(true);

  void _stopKeepAlive() => _syncPlatformKeepAlive(false);

  void _syncPlatformKeepAlive(bool enabled) {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _keepAliveQueue = _keepAliveQueue.then((_) async {
      if (enabled == _nativeKeepAlive) return;
      try {
        if (Platform.isAndroid) {
          await AssistantKeepAliveApi().setKeepAlive(
            enabled,
            l10n.app.assistantKeepAliveNotificationText,
            l10n.app.assistantKeepAliveChannelName,
          );
        } else {
          await AssistantBackgroundTaskApi().setActive(enabled);
        }
        _nativeKeepAlive = enabled;
      } catch (e, s) {
        logger.e(
          'AssistantBackgroundCoordinator: toggling keep-alive failed',
          error: e,
          stackTrace: s,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
