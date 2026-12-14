import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/kv_switch_tiles.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/location_service_tiles.dart';
import 'package:mui/mui.dart';

/// 天气与位置设置页（原日记设置页的「天气与位置」组）：天气 / 位置开关、
/// 和风天气凭据与地图源。
class WeatherLocationPage extends ConsumerWidget {
  const WeatherLocationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.diaryPrefsWeather)),
      body: Padding(
        padding: const .symmetric(horizontal: 8.0),
        child: CustomScrollView(
          slivers: [
            MSliverSettingGroup(
              children: [
                GatedKvSwitchTile(
                  kv: .autoWeather,
                  title: context.l10n.app.autoWeather,
                  subtitle: context.l10n.app.autoWeatherSubtitle,
                  icon: LucideIcons.cloud,
                ),
                GatedKvSwitchTile(
                  kv: .autoPosition,
                  title: context.l10n.app.autoPosition,
                  subtitle: context.l10n.app.autoPositionSubtitle,
                  icon: LucideIcons.mapPin,
                ),
                KvSwitchTile(
                  kv: .autoNearestPlace,
                  title: context.l10n.app.autoNearestPlace,
                  subtitle: context.l10n.app.autoNearestPlaceSubtitle,
                  icon: LucideIcons.mapPinned,
                ),
                ...buildQweatherTiles(context, ref),
                // 地图源与天地图 Key 原是独立「地图」组，并入后放在 API Host 之后
                ...buildMapTiles(context, ref),
              ],
            ),
            SliverGap(context.safeBottom),
          ],
        ),
      ),
    );
  }
}
