import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_mobile/app/background/scene_background.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/accent_sheet.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/mood_palette_sheet.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/theme_mode_dialog.dart';
import 'package:moodiary_preferences/moodiary_preferences.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_theme/moodiary_theme.dart';

/// 主题与配色设置页：主题模式 / 强调色 / 心情配色（原界面组的三条）。
class ThemeColorPage extends ConsumerWidget {
  const ThemeColorPage({super.key});

  static List<String> _themeModeLabels(Translations l10n) => [
    l10n.app.themeModeSystem,
    l10n.app.themeModeLight,
    l10n.app.themeModeDark,
  ];

  Widget _lead(BuildContext context, IconData icon) =>
      Icon(icon, color: context.theme.colors.onSurfaceVariant);

  Widget _value(BuildContext context, String text) =>
      Text(text, style: context.theme.typography.bodySmall.primary);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appSettingsControllerProvider).themeMode.index;
    final index = ref.watch(kvValueProvider(MoodiaryKVs.themeAccentMode));
    final accent = index >= 0 && index < ThemeAccentMode.values.length
        ? ThemeAccentMode.values[index]
        : ThemeAccentMode.neutral;
    final palette = ref.watch(kvValueProvider(MoodiaryKVs.moodPalette));
    final sceneActive = ref.watch(sceneBackgroundActiveProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.themeColorTitle)),
      body: Padding(
        padding: const .symmetric(horizontal: 8.0),
        child: CustomScrollView(
          slivers: [
            MSliverSettingGroup(
              children: [
                SettingListTile(
                  title: context.l10n.app.themeMode,
                  leading: _lead(context, LucideIcons.contrast),
                  trailing: _value(
                    context,
                    _themeModeLabels(context.l10n)[mode.clamp(0, 2)],
                  ),
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => const ThemeModeDialog(),
                  ),
                ),
                SettingListTile(
                  title: context.l10n.app.accentTitle,
                  leading: _lead(context, LucideIcons.palette),
                  trailing: _value(context, switch (accent) {
                    .neutral => context.l10n.app.accentNeutral,
                    .system => context.l10n.app.accentSystem,
                    .custom => context.l10n.common.custom,
                  }),
                  onTap: () => AccentSheet.show(context),
                ),
                SettingListTile(
                  title: context.l10n.app.moodColors,
                  leading: _lead(context, LucideIcons.smile),
                  trailing: _value(
                    context,
                    MoodPalette.fromName(palette).label(context),
                  ),
                  onTap: () => MoodPaletteSheet.show(context),
                ),
              ],
            ),
            if (sceneActive)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 12, 28, 0),
                  child: Text(
                    context.l10n.app.backgroundForcedDarkHint,
                    style: context.theme.typography.bodySmall.onSurfaceVariant,
                  ),
                ),
              ),
            SliverGap(context.safeBottom),
          ],
        ),
      ),
    );
  }
}
