import 'package:intl/intl.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';

// 语言切换功能已注释掉，App 固定简体中文一种语言（恢复点见 doc/实施记录.md 第六轮 · 10）。
// import 'package:intl/find_locale.dart';
// import 'package:moodiary_preferences/moodiary_preferences.dart';
// import 'package:moodiary_storage/moodiary_storage.dart';

/// 语言切换已停用：固定简体中文。原「记住选择 / 跟随系统」逻辑整段保留注释，恢复即可用。
Future<void> applyStoredLanguage() async {
  await LocaleSettings.setLocale(AppLocale.zh);
  Intl.defaultLocale = 'zh';
  // final stored = MoodiaryKVs.language.get() ?? Language.system.languageCode;
  // var language = Language.values.firstWhere(
  //   (e) => e.languageCode == stored,
  //   orElse: () => Language.system,
  // );
  // if (language == .system) {
  //   final systemLocale = await findSystemLocale();
  //   final systemLanguageCode = systemLocale.contains('_')
  //       ? systemLocale.split('_').first
  //       : systemLocale;
  //   language = Language.values.firstWhere(
  //     (e) => e.languageCode == systemLanguageCode,
  //     orElse: () => Language.english,
  //   );
  // }
  // Intl.defaultLocale = language.languageCode;
  // await LocaleSettings.setLocale(switch (language) {
  //   .chinese => AppLocale.zh,
  //   .english || .system => AppLocale.en,
  // });
}
