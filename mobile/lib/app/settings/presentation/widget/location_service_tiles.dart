import 'package:flutter_riverpod/flutter_riverpod.dart';
// 地图功能暂时下线：地图源 / 天地图 Key 入口已注释，不再需要 moodiary_diary。
// import 'package:moodiary_diary/moodiary_diary.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

/// 和风天气凭据：天气与位置开关依赖它，所以配置项跟着开关放在同一组。
List<Widget> buildQweatherTiles(BuildContext context, WidgetRef ref) => [
  _SecretKvTile(
    kv: .qweatherKey,
    title: context.l10n.app.qweatherKeyTitle,
    leading: Icon(
      LucideIcons.key,
      color: context.theme.colors.onSurfaceVariant,
    ),
  ),
  _KvTile(
    kv: .qweatherApiHost,
    title: context.l10n.app.qweatherHostTitle,
    subtitleWhenEmpty: context.l10n.app.servicesQweatherHostHint,
    leading: Icon(
      LucideIcons.server,
      color: context.theme.colors.onSurfaceVariant,
    ),
  ),
];

/// 地图源与天地图 Key（只有选了天地图才需要 Key）。
/// 地图功能暂时下线：整个入口已注释，恢复时连同 moodiary_diary import 一起放开。
// List<Widget> buildMapTiles(BuildContext context, WidgetRef ref) {
//   final source = MapTileSource.of(
//     ref.watch(kvValueProvider(MoodiaryKVs.mapTileSource)),
//   );
//   return [
//     SettingListTile(
//       leading: Icon(
//         LucideIcons.layers,
//         color: context.theme.colors.onSurfaceVariant,
//       ),
//       title: context.l10n.diary.mapSource,
//       subtitle: source?.label ?? context.l10n.common.notConfigured,
//       onTap: () => showMapSourcePicker(context),
//     ),
//     if (source == .tianditu)
//       _SecretKvTile(
//         kv: .tiandituKey,
//         title: context.l10n.diary.mapTiandituKey,
//         subtitleWhenEmpty: context.l10n.diary.mapTiandituKeyHint,
//         leading: Icon(
//           LucideIcons.key,
//           color: context.theme.colors.onSurfaceVariant,
//         ),
//       ),
//   ];
// }

class _KvTile extends ConsumerWidget {
  final MoodiaryKVs<String> kv;
  final String title;
  final Widget? leading;
  final String? subtitleWhenEmpty;

  const _KvTile({
    required this.kv,
    required this.title,
    this.leading,
    this.subtitleWhenEmpty,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(kvValueOrProvider(kv, ''));
    return SettingInputTile(
      title: title,
      leading: leading,
      value: value,
      subtitle: value.isEmpty
          ? (subtitleWhenEmpty ?? context.l10n.common.notConfigured)
          : context.l10n.common.configured,
      onValue: (v) async {
        kv.set(v);
        toast.success(message: l10n.app.servicesSaved);
      },
    );
  }
}

class _SecretKvTile extends ConsumerWidget {
  final MoodiarySecureKVs kv;
  final String title;
  final Widget? leading;
  // 地图功能暂时下线：原先只有天地图 Key 传它，恢复 buildMapTiles 时一并放开。
  // final String? subtitleWhenEmpty;

  const _SecretKvTile({
    required this.kv,
    required this.title,
    this.leading,
    // this.subtitleWhenEmpty,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(secretKvProvider(kv)).value ?? '';
    return SettingInputTile(
      title: title,
      leading: leading,
      value: value,
      subtitle: value.isEmpty
          // ? (subtitleWhenEmpty ?? context.l10n.common.notConfigured)
          ? context.l10n.common.notConfigured
          : context.l10n.common.configured,
      onValue: (v) async {
        try {
          await kv.set(v);
        } catch (e, s) {
          logger.e('保存 $kv 失败', error: e, stackTrace: s);
          toast.error(message: l10n.app.servicesSaveFailed);
          return;
        }
        if (!context.mounted) return;
        ref.invalidate(secretKvProvider(kv));
        toast.success(message: l10n.app.servicesSaved);
      },
    );
  }
}
