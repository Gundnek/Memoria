import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_diary/moodiary_diary.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/location_service_tiles.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

class DiarySettingPage extends ConsumerWidget {
  const DiarySettingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.diarySettings)),
      body: Padding(
        padding: const .symmetric(horizontal: 12.0),
        child: CustomScrollView(
          slivers: [
            MSliverSettingGroup(
              title: context.l10n.app.diaryPrefsHome,
              children: const [_HomeViewTile()],
            ),
            MSliverSettingGroup(
              title: context.l10n.app.diaryPrefsEditor,
              children: [
                _KvSwitchTile(
                  kv: .firstLineIndent,
                  title: context.l10n.app.firstLineIndent,
                  icon: LucideIcons.indent,
                ),
                _KvSwitchTile(
                  kv: .showWritingTime,
                  title: context.l10n.app.showWritingTime,
                  icon: LucideIcons.clock,
                ),
                _KvSwitchTile(
                  kv: .showWordCount,
                  title: context.l10n.app.showWordCount,
                  icon: LucideIcons.hash,
                ),
                SettingListTile(
                  leading: Icon(
                    LucideIcons.panelBottom,
                    color: context.theme.colors.onSurfaceVariant,
                  ),
                  title: context.l10n.editor.toolbar.settingsTitle,
                  trailing: Icon(
                    LucideIcons.chevronRight,
                    color: context.theme.colors.onSurfaceVariant,
                  ),
                  onTap: () => const EditorToolbarSettingRoute().push(context),
                ),
              ],
            ),
            MSliverSettingGroup(
              title: context.l10n.app.diaryPrefsWeather,
              children: [
                _GatedKvSwitchTile(
                  kv: .autoWeather,
                  title: context.l10n.app.autoWeather,
                  subtitle: context.l10n.app.autoWeatherSubtitle,
                  icon: LucideIcons.cloud,
                ),
                _GatedKvSwitchTile(
                  kv: .autoPosition,
                  title: context.l10n.app.autoPosition,
                  subtitle: context.l10n.app.autoPositionSubtitle,
                  icon: LucideIcons.mapPin,
                ),
                _KvSwitchTile(
                  kv: .autoNearestPlace,
                  title: context.l10n.app.autoNearestPlace,
                  subtitle: context.l10n.app.autoNearestPlaceSubtitle,
                  icon: LucideIcons.mapPinned,
                ),
                ...buildQweatherTiles(context, ref),
              ],
            ),
            MSliverSettingGroup(
              title: context.l10n.app.servicesMap,
              children: buildMapTiles(context, ref),
            ),
            SliverGap(context.safeBottom),
          ],
        ),
      ),
    );
  }
}

/// 首页视图模式（时间线 / 信息流）、排序与卡片字段：一次性设置，放设置页。
class _HomeViewTile extends ConsumerWidget {
  const _HomeViewTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(kvValueProvider(MoodiaryKVs.homeViewMode));
    final label = switch (ViewModeType.getType(mode)) {
      .timeline => context.l10n.diary.viewModeTimeline,
      .feed => context.l10n.diary.viewModeFeed,
    };
    return SettingListTile(
      leading: Icon(
        LucideIcons.layoutList,
        color: context.theme.colors.onSurfaceVariant,
      ),
      title: context.l10n.diary.pageViewModeButton,
      subtitle: label,
      trailing: Icon(
        LucideIcons.chevronRight,
        color: context.theme.colors.onSurfaceVariant,
      ),
      onTap: () => ViewModeSheet.show(context),
    );
  }
}

class _KvSwitchTile extends ConsumerWidget {
  final MoodiaryKVs<bool> kv;
  final String title;
  final String? subtitle;
  final IconData icon;

  const _KvSwitchTile({
    required this.kv,
    required this.title,
    required this.icon,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(kvValueProvider(kv));
    return SettingSwitchListTile(
      title: title,
      subtitle: subtitle,
      secondary: Icon(icon, color: context.theme.colors.onSurfaceVariant),
      value: value,
      onChanged: (v) => kv.set(v),
    );
  }
}

/// 依赖和风天气凭据的开关：没配好时显示为禁用，凭据就在同一组的下面两条。
class _GatedKvSwitchTile extends ConsumerWidget {
  final MoodiaryKVs<bool> kv;
  final String title;
  final String subtitle;
  final IconData icon;

  const _GatedKvSwitchTile({
    required this.kv,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = ref
        .watch(secretKvProvider(MoodiarySecureKVs.qweatherKey))
        .value;
    final host = ref.watch(kvValueOrProvider(MoodiaryKVs.qweatherApiHost, ''));
    final ready = host.isNotEmpty && (key?.isNotEmpty ?? false);
    if (ready) {
      return _KvSwitchTile(
        kv: kv,
        title: title,
        subtitle: subtitle,
        icon: icon,
      );
    }
    return SettingListTile(
      leading: Icon(icon, color: context.theme.colors.onSurfaceVariant),
      title: title,
      subtitle: context.l10n.app.qweatherRequired,
      trailing: const Switch(value: false, onChanged: null),
    );
  }
}
