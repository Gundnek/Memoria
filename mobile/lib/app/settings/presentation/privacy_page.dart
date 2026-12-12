import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_lock/moodiary_lock.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

/// 隐私与安全设置页：访问密码 + 后台隐私保护（原设置页「隐私与安全」组）。
class PrivacyPage extends ConsumerWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.sectionPrivacy)),
      body: Padding(
        padding: const .symmetric(horizontal: 8.0),
        child: CustomScrollView(
          slivers: [
            MSliverSettingGroup(
              children: [
                const AppLockTile(),
                SettingSwitchListTile(
                  title: context.l10n.app.backgroundPrivacy,
                  subtitle: context.l10n.app.backgroundPrivacySubtitle,
                  secondary: Icon(
                    LucideIcons.eyeOff,
                    color: context.theme.colors.onSurfaceVariant,
                  ),
                  value: ref.watch(kvValueProvider(MoodiaryKVs.backendPrivacy)),
                  onChanged: (v) => MoodiaryKVs.backendPrivacy.set(v),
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
