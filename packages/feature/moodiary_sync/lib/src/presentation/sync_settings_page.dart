import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_sync/src/presentation/widget/user_key_tile.dart';

/// 同步设置页：自动同步 / 端到端加密 / 传输行为。
///
/// 这五条原先内联在备份与迁移页的「云端同步」组里，现收敛为一个入口。
class SyncSettingsPage extends StatelessWidget {
  const SyncSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.sync.syncSettingsSection)),
      body: Padding(
        padding: const .symmetric(horizontal: 8.0),
        child: CustomScrollView(
          slivers: [
            const MSliverSettingGroup(
              children: [
                _AutoSyncTile(),
                _PollIntervalTile(),
                UserKeyTile(),
                _ConcurrencyTile(),
                _LightweightScanTile(),
              ],
            ),
            SliverGap(context.safeBottom),
          ],
        ),
      ),
    );
  }
}

const List<int> _pollPresets = [10, 15, 30, 60, 120, 300, 600];

const int _frequentThreshold = 30;

String _fmtInterval(int seconds) {
  if (seconds < 60) return l10n.sync.seconds(count: seconds);
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return s == 0
      ? l10n.sync.minutes(count: m)
      : l10n.sync.minutesSeconds(minutes: m, seconds: s);
}

class _AutoSyncTile extends ConsumerWidget {
  const _AutoSyncTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(kvValueProvider(MoodiaryKVs.autoSync));
    final seconds = ref.watch(kvValueProvider(MoodiaryKVs.syncPollInterval));
    return SettingSwitchListTile(
      title: context.l10n.sync.autoSync,
      subtitle: context.l10n.sync.autoSyncSubtitleDetail(
        interval: _fmtInterval(seconds),
      ),
      secondary: const Icon(LucideIcons.refreshCw),
      value: enabled,
      onChanged: (v) => MoodiaryKVs.autoSync.set(v),
    );
  }
}

class _PollIntervalTile extends ConsumerWidget {
  const _PollIntervalTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(kvValueProvider(MoodiaryKVs.autoSync));
    final seconds = ref.watch(kvValueProvider(MoodiaryKVs.syncPollInterval));
    return SettingListTile(
      title: context.l10n.sync.pollInterval,
      subtitle: context.l10n.sync.pollIntervalSubtitle,
      leading: const Icon(LucideIcons.timer),
      trailing: Text(
        _fmtInterval(seconds),
        style: enabled
            ? context.theme.typography.bodyMedium.primary
            : context.theme.typography.bodyMedium.onSurfaceVariant,
      ),
      onTap: enabled ? () => _editPollInterval(context, seconds) : null,
    );
  }

  Future<void> _editPollInterval(BuildContext context, int current) async {
    int index = 0;
    for (var i = 0; i < _pollPresets.length; i++) {
      if (_pollPresets[i] <= current) index = i;
    }
    final picked = await MSheet.show<int>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final seconds = _pollPresets[index];
          final tooFrequent = seconds < _frequentThreshold;
          return MSheetScaffold<int>(
            title: l10n.sync.pollInterval,
            subtitle: _fmtInterval(seconds),
            icon: LucideIcons.timer,
            actions: [
              MAction(label: ctx.l10n.common.cancel),
              MAction(
                label: ctx.l10n.common.ok,
                value: _pollPresets[index],
                isPrimary: true,
              ),
            ],
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                Text(
                  l10n.sync.pollIntervalNote,
                  style: tooFrequent
                      ? ctx.theme.typography.bodySmall.error
                      : ctx.theme.typography.bodySmall.onSurfaceVariant,
                ),
                Slider(
                  value: index.toDouble(),
                  min: 0,
                  max: (_pollPresets.length - 1).toDouble(),
                  divisions: _pollPresets.length - 1,
                  label: _fmtInterval(seconds),
                  onChanged: (v) => setSheetState(() => index = v.round()),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked != null) MoodiaryKVs.syncPollInterval.set(picked);
  }
}

class _ConcurrencyTile extends ConsumerWidget {
  const _ConcurrencyTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(kvValueProvider(MoodiaryKVs.syncConcurrency));
    return SettingListTile(
      title: context.l10n.sync.concurrency,
      subtitle: context.l10n.sync.concurrencySubtitle,
      leading: const Icon(LucideIcons.server),
      trailing: Text(
        '$value',
        style: context.theme.typography.bodyMedium.primary,
      ),
      onTap: () => _editConcurrency(context, value),
    );
  }

  Future<void> _editConcurrency(BuildContext context, int current) async {
    double value = current.clamp(1, 16).toDouble();
    final picked = await MSheet.show<int>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return MSheetScaffold<int>(
            title: l10n.sync.concurrency,
            subtitle: '${value.round()}',
            icon: LucideIcons.server,
            actions: [
              MAction(label: ctx.l10n.common.cancel),
              MAction(
                label: ctx.l10n.common.ok,
                value: value.round(),
                isPrimary: true,
              ),
            ],
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                Text(
                  l10n.sync.concurrencyNote,
                  style: ctx.theme.typography.bodySmall.onSurfaceVariant,
                ),
                Slider(
                  value: value,
                  min: 1,
                  max: 16,
                  divisions: 15,
                  label: '${value.round()}',
                  onChanged: (v) => setSheetState(() => value = v),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked != null) MoodiaryKVs.syncConcurrency.set(picked);
  }
}

class _LightweightScanTile extends ConsumerWidget {
  const _LightweightScanTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(kvValueProvider(MoodiaryKVs.syncLightweightScan));
    return SettingSwitchListTile(
      title: context.l10n.sync.lightweightScan,
      subtitle: context.l10n.sync.lightweightScanSubtitle,
      secondary: const Icon(LucideIcons.gauge),
      value: enabled,
      onChanged: (v) => MoodiaryKVs.syncLightweightScan.set(v),
    );
  }
}
