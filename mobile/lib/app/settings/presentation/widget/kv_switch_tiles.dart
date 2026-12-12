import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

/// 一个 KV bool 开关条目。
class KvSwitchTile extends ConsumerWidget {
  final MoodiaryKVs<bool> kv;
  final String title;
  final String? subtitle;
  final IconData icon;

  const KvSwitchTile({
    super.key,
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

/// 依赖和风天气凭据的开关：没配好时显示为禁用，凭据就在同页的下面两条。
class GatedKvSwitchTile extends ConsumerWidget {
  final MoodiaryKVs<bool> kv;
  final String title;
  final String subtitle;
  final IconData icon;

  const GatedKvSwitchTile({
    super.key,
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
      return KvSwitchTile(kv: kv, title: title, subtitle: subtitle, icon: icon);
    }
    return SettingListTile(
      leading: Icon(icon, color: context.theme.colors.onSurfaceVariant),
      title: title,
      subtitle: context.l10n.app.qweatherRequired,
      trailing: const Switch(value: false, onChanged: null),
    );
  }
}
