import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
// 语言切换已注释掉（App 固定中文，见 doc/实施记录.md 第六轮 · 10）
// import 'package:moodiary_mobile/app/settings/presentation/widget/language_dialog.dart';
import 'package:moodiary_mobile/app/settings/setting_routes.dart';
// import 'package:moodiary_preferences/moodiary_preferences.dart';
import 'package:moodiary_router/moodiary_router.dart';

// import 'package:moodiary_storage/moodiary_storage.dart';

void _openSetting(BuildContext context, MoodiaryRouteBase route) {
  route.push(context);
}

Widget _lead(BuildContext context, IconData icon) =>
    Icon(icon, color: context.theme.colors.onSurfaceVariant);

Widget _chevron(BuildContext context) => Icon(
  LucideIcons.chevronRight,
  color: context.theme.colors.onSurfaceVariant,
);

// 语言行已注释掉，随之只剩它的调用方，先一并注释（恢复语言入口时取消注释）
// Widget _value(BuildContext context, String text) =>
//     Text(text, style: context.theme.typography.bodySmall.primary);

class SettingPage extends StatelessWidget {
  const SettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.settingsTitle)),
      body: Padding(
        padding: const .symmetric(horizontal: 12.0),
        child: CustomScrollView(
          slivers: [
            const _DiarySection(),
            const _AiSection(),
            const _AppearanceSection(),
            const _DataSection(),
            const _GeneralSection(),
            SliverGap(context.safeBottom),
          ],
        ),
      ),
    );
  }
}

class _DiarySection extends StatelessWidget {
  const _DiarySection();

  @override
  Widget build(BuildContext context) {
    return MSliverSettingGroup(
      title: context.l10n.app.sectionDiary,
      children: [
        SettingListTile(
          title: context.l10n.app.diaryPrefsEditor,
          // 沿用最初「日记设置」的图标（d5b7d8b）
          leading: _lead(context, LucideIcons.fileText),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const EditorSettingRoute()),
        ),
        SettingListTile(
          title: context.l10n.app.diaryPrefsWeather,
          leading: _lead(context, LucideIcons.mapPinned),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const WeatherLocationRoute()),
        ),
        SettingListTile(
          title: context.l10n.reminder.title,
          leading: _lead(context, LucideIcons.bell),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const ReminderRoute()),
        ),
        SettingListTile(
          title: context.l10n.app.sectionPrivacy,
          leading: _lead(context, LucideIcons.shieldCheck),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const PrivacyRoute()),
        ),
      ],
    );
  }
}

class _AiSection extends StatelessWidget {
  const _AiSection();

  @override
  Widget build(BuildContext context) {
    return MSliverSettingGroup(
      title: context.l10n.app.sectionAi,
      children: [
        SettingListTile(
          title: context.l10n.app.assistantEntry,
          leading: _lead(context, LucideIcons.bot),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const AssistantSettingRoute()),
        ),
        if (Platform.isAndroid)
          SettingListTile(
            title: context.l10n.app.mcpPageTitle,
            leading: _lead(context, LucideIcons.server),
            trailing: _chevron(context),
            onTap: () => _openSetting(context, const McpRoute()),
          ),
        SettingListTile(
          title: context.l10n.app.semanticTitle,
          leading: _lead(context, LucideIcons.sparkles),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const SemanticSearchRoute()),
        ),
        SettingListTile(
          title: context.l10n.app.speechTitle,
          leading: _lead(context, LucideIcons.audioLines),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const SpeechModelRoute()),
        ),
      ],
    );
  }
}

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 语言切换已注释掉（App 固定中文，见 doc/实施记录.md 第六轮 · 10）
    // final langCode = ref.watch(kvValueProvider(MoodiaryKVs.language));
    // final lang = Language.values.firstWhere(
    //   (e) => e.languageCode == langCode,
    //   orElse: () => Language.system,
    // );
    return MSliverSettingGroup(
      title: context.l10n.app.sectionAppearance,
      children: [
        SettingListTile(
          title: context.l10n.app.themeColorTitle,
          leading: _lead(context, LucideIcons.palette),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const ThemeColorRoute()),
        ),
        SettingListTile(
          title: context.l10n.app.backgroundTitle,
          leading: _lead(context, LucideIcons.image),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const BackgroundSettingRoute()),
        ),
        SettingListTile(
          title: context.l10n.diary.pageViewModeButton,
          leading: _lead(context, LucideIcons.layoutList),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const ViewModeRoute()),
        ),
        SettingListTile(
          title: context.l10n.app.fontStyle,
          leading: _lead(context, LucideIcons.type),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const FontRoute()),
        ),
        // 语言行：固定中文后不再提供切换入口（恢复语言功能时取消注释）
        // SettingListTile(
        //   title: context.l10n.app.language,
        //   leading: _lead(context, LucideIcons.languages),
        //   trailing: _value(context, lang.label(context)),
        //   onTap: () => showDialog(
        //     context: context,
        //     builder: (_) => const LanguageDialog(),
        //   ),
        // ),
      ],
    );
  }
}

class _DataSection extends StatelessWidget {
  const _DataSection();

  @override
  Widget build(BuildContext context) {
    return MSliverSettingGroup(
      title: context.l10n.app.sectionData,
      children: [
        SettingListTile(
          title: context.l10n.app.syncBackup,
          leading: _lead(context, LucideIcons.refreshCw),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const BackupSyncRoute()),
        ),
        SettingListTile(
          title: context.l10n.export.pageTitle,
          leading: _lead(context, LucideIcons.fileOutput),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const ExportRoute()),
        ),
        SettingListTile(
          title: context.l10n.storage.title,
          leading: _lead(context, LucideIcons.hardDrive),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const StorageRoute()),
        ),
      ],
    );
  }
}

class _GeneralSection extends StatelessWidget {
  const _GeneralSection();

  @override
  Widget build(BuildContext context) {
    return MSliverSettingGroup(
      title: context.l10n.app.sectionGeneral,
      children: [
        SettingListTile(
          title: context.l10n.app.about,
          leading: _lead(context, LucideIcons.info),
          trailing: _chevron(context),
          onTap: () => _openSetting(context, const AboutRoute()),
        ),
      ],
    );
  }
}
