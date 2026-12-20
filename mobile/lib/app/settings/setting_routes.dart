import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_mobile/app/settings/presentation/about_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/accent_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/background_setting_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/editor_setting_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/font_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/privacy_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/semantic_search_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/setting_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/speech_model_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/theme_color_page.dart';
import 'package:moodiary_mobile/app/settings/presentation/weather_location_page.dart';
import 'package:moodiary_mobile/app/settings/storage/storage_detail_page.dart';
import 'package:moodiary_mobile/app/settings/storage/storage_page.dart';
import 'package:moodiary_router/moodiary_router.dart';

class StorageRoute extends MoodiaryRouteBase {
  static const String path = '/setting/storage';
  const StorageRoute() : super(path);
}

class ModelStorageRoute extends MoodiaryRouteBase {
  static const String path = '/setting/storage/models';
  const ModelStorageRoute() : super(path);
}

class FileStorageRoute extends MoodiaryRouteBase {
  static const String path = '/setting/storage/files';
  const FileStorageRoute() : super(path);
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

class EditorSettingRoute extends MoodiaryRouteBase {
  static const String path = '/setting/editor';

  const EditorSettingRoute() : super(path);
}

class WeatherLocationRoute extends MoodiaryRouteBase {
  static const String path = '/setting/weather_location';

  const WeatherLocationRoute() : super(path);
}

class PrivacyRoute extends MoodiaryRouteBase {
  static const String path = '/setting/privacy';

  const PrivacyRoute() : super(path);
}

class ThemeColorRoute extends MoodiaryRouteBase {
  static const String path = '/setting/theme_color';

  const ThemeColorRoute() : super(path);
}

class BackgroundSettingRoute extends MoodiaryRouteBase {
  static const String path = '/setting/background';

  const BackgroundSettingRoute() : super(path);
}

class SemanticSearchRoute extends MoodiaryRouteBase {
  static const String path = '/setting/semantic_search';

  const SemanticSearchRoute() : super(path);
}

class SpeechModelRoute extends MoodiaryRouteBase {
  static const String path = '/setting/speech_model';

  const SpeechModelRoute() : super(path);
}

List<RouteBase> settingRoutes() => [
  GoRoute(path: StorageRoute.path, builder: (_, _) => const StoragePage()),
  GoRoute(
    path: ModelStorageRoute.path,
    builder: (_, _) => const StorageDetailPage(area: StorageArea.model),
  ),
  GoRoute(
    path: FileStorageRoute.path,
    builder: (_, _) => const StorageDetailPage(area: StorageArea.file),
  ),
  GoRoute(path: SettingRoute.path, builder: (_, _) => const SettingPage()),
  GoRoute(
    path: EditorSettingRoute.path,
    builder: (_, _) => const EditorSettingPage(),
  ),
  GoRoute(
    path: WeatherLocationRoute.path,
    builder: (_, _) => const WeatherLocationPage(),
  ),
  GoRoute(path: PrivacyRoute.path, builder: (_, _) => const PrivacyPage()),
  GoRoute(
    path: ThemeColorRoute.path,
    builder: (_, _) => const ThemeColorPage(),
  ),
  GoRoute(
    path: BackgroundSettingRoute.path,
    builder: (_, _) => const BackgroundSettingPage(),
  ),
  GoRoute(
    path: SemanticSearchRoute.path,
    builder: (_, _) => const SemanticSearchPage(),
  ),
  GoRoute(
    path: SpeechModelRoute.path,
    builder: (_, _) => const SpeechModelPage(),
  ),
  GoRoute(path: FontRoute.path, builder: (_, _) => const FontPage()),
  GoRoute(path: AccentRoute.path, builder: (_, _) => const AccentPage()),
  GoRoute(path: AboutRoute.path, builder: (_, _) => const AboutPage()),
];
