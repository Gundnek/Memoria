import 'package:gap/gap.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/kv_switch_tiles.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:mui/mui.dart';

/// 编辑器设置页：正文显示开关 + 工具栏设置入口（原日记设置页的「编辑器」组）。
class EditorSettingPage extends StatelessWidget {
  const EditorSettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.diaryPrefsEditor)),
      body: Padding(
        padding: const .symmetric(horizontal: 8.0),
        child: CustomScrollView(
          slivers: [
            MSliverSettingGroup(
              children: [
                KvSwitchTile(
                  kv: .firstLineIndent,
                  title: context.l10n.app.firstLineIndent,
                  icon: LucideIcons.indent,
                ),
                KvSwitchTile(
                  kv: .showWritingTime,
                  title: context.l10n.app.showWritingTime,
                  icon: LucideIcons.clock,
                ),
                KvSwitchTile(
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
            SliverGap(context.safeBottom),
          ],
        ),
      ),
    );
  }
}
