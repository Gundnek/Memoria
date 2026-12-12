import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_platform/moodiary_platform.dart';

const _legalese =
    'Moodiary is free software licensed under the GNU Affero General Public '
    'License v3.0. The licenses below cover the Dart, Rust and JavaScript '
    'packages it is built on.';

class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key});

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage> {
  PackageInfo? _packageInfo;
  String _systemVersion = '...';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final pkg = await AppInfo.getPackageInfo();
    final device = await AppInfo.getInfo();
    if (!mounted) return;
    setState(() {
      _packageInfo = pkg;
      _systemVersion = _formatSystemVersion(device);
    });
  }

  String _formatSystemVersion(BaseDeviceInfo info) {
    if (info is AndroidDeviceInfo) return 'Android ${info.version.release}';
    if (info is IosDeviceInfo) return 'iOS ${info.systemVersion}';
    if (info is MacOsDeviceInfo) return 'macOS ${info.osRelease}';
    if (info is WindowsDeviceInfo) {
      return 'Windows ${info.displayVersion}';
    }
    if (info is LinuxDeviceInfo) {
      return info.prettyName;
    }
    return Platform.operatingSystem;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final appVersion = _packageInfo == null
        ? '...'
        : '${_packageInfo!.version}+${_packageInfo!.buildNumber}';
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.about)),
      body: SingleChildScrollView(
        padding: const .all(16),
        child: Column(
          spacing: 32,
          children: [
            _LogoTitle(appVersion: appVersion, systemVersion: _systemVersion),
            Card.filled(
              color: scheme.surfaceContainerLow,
              margin: .zero,
              child: Column(
                children: [
                  SettingListTile(
                    isFirst: true,
                    isLast: true,
                    leading: Icon(
                      LucideIcons.scale,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: context.l10n.app.aboutLicenses,
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      color: scheme.onSurfaceVariant,
                    ),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'Moodiary',
                      applicationVersion: appVersion,
                      applicationLegalese: _legalese,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogoTitle extends StatelessWidget {
  final String appVersion;
  final String systemVersion;

  const _LogoTitle({required this.appVersion, required this.systemVersion});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      mainAxisSize: .min,
      spacing: 16,
      children: [
        const MoodiaryLogo(size: 160),
        Row(
          mainAxisAlignment: .center,
          children: [
            Text(appVersion, style: theme.typography.labelSmall.primary),
            const SizedBox(height: 10, child: VerticalDivider(thickness: 2)),
            Text(systemVersion, style: theme.typography.labelSmall.onSurface),
          ],
        ),
      ],
    );
  }
}
