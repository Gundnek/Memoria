import 'package:moodiary_mobile/app/settings/presentation/about_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/accent_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/diary_setting_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/font_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/semantic_search_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/setting_page.dart';
import 'package:moodiary_mobile/app/settings/storage/storage_page.dart';
import 'package:moodiary_router/moodiary_router.dart';

class StorageRoute extends MoodiaryRouteBase {
  static const String path = '/setting/storage';
  const StorageRoute() : super(path);
}

class FontRoute extends MoodiaryRouteBase {
  static const String path = '/setting/font';

  const FontRoute() : super(path);
}

class AccentRoute extends MoodiaryRouteBase {
  static const String path = '/setting/accent';

  const AccentRoute() : super(path);
}

class AboutRoute extends MoodiaryRouteBase {
  static const String path = '/setting/about';

  const AboutRoute() : super(path);
}

class DiarySettingRoute extends MoodiaryRouteBase {
  static const String path = '/setting/diary_setting';

  const DiarySettingRoute() : super(path);
}

class SemanticSearchRoute extends MoodiaryRouteBase {
  static const String path = '/setting/semantic_search';

  const SemanticSearchRoute() : super(path);
}

List<RouteBase> settingRoutes() => [
  GoRoute(path: StorageRoute.path, builder: (_, _) => const StoragePage()),
  GoRoute(path: SettingRoute.path, builder: (_, _) => const SettingPage()),
  GoRoute(
    path: DiarySettingRoute.path,
    builder: (_, _) => const DiarySettingPage(),
  ),
  GoRoute(
    path: SemanticSearchRoute.path,
    builder: (_, _) => const SemanticSearchPage(),
  ),
  GoRoute(path: FontRoute.path, builder: (_, _) => const FontPage()),
  GoRoute(path: AccentRoute.path, builder: (_, _) => const AccentPage()),
  GoRoute(path: AboutRoute.path, builder: (_, _) => const AboutPage()),
];
