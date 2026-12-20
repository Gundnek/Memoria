import 'dart:async';
import 'dart:io';

import 'package:fast_image/fast_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_migration/moodiary_migration.dart';
import 'package:moodiary_mobile/app/background/scene_background_service.dart';
import 'package:moodiary_mobile/app/di/bootstrap.dart';
import 'package:moodiary_mobile/app/locale.dart';
import 'package:moodiary_mobile/app/router/router.dart';
import 'package:moodiary_platform/moodiary_platform.dart';
import 'package:moodiary_preferences/moodiary_preferences.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_sync/moodiary_sync.dart';
import 'package:moodiary_theme/moodiary_theme.dart';
import 'package:moodiary_utils/moodiary_utils.dart';
import 'package:path/path.dart' as path;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_startup.g.dart';

@Riverpod(keepAlive: true)
Future<void> appStartup(Ref ref) async {
  try {
    _configureSystemUi();

    // Phase 1: pure native/platform initializers (zero business state).
    await Future.wait<void>([
      MGlassApp.initialize(),
      FastImageRuntime.init(),
      bootstrapPlatform(ref),
    ]);

    // Phase 2: local storage and basic prefs — strictly before DB open.
    final secureKv = await FlutterSecureStorageKVStorage.create();
    SecureKVStore.install(secureKv);
    final kv = await MmkvKVStorage.create(
      rootDir: path.join(PlatformService.get().applicationSupportPath, 'mmkv'),
      secureKv: secureKv,
    );
    KVStore.install(kv);
    await _prepareSceneBackground();
    await AppLockPin.load();
    await _initLocaleSafely();

    // Phase 3: database, sync logger, legacy gate, theme, router, data startup.
    await Future.wait<void>([
      ref.read(moodiaryDatabaseAsyncProvider.future),
      ref.read(syncLoggerAsyncProvider.future),
    ]);
    final coordinator = ref.read(startupMigrationCoordinatorProvider);
    if (await coordinator.probeLegacy() == LegacyDatabaseState.abandoning) {
      try {
        await coordinator.abandonLegacy(
          diaries: ref.read(diaryRepositoryProvider),
          fonts: ref.read(fontRepositoryProvider),
        );
      } catch (error, stack) {
        logger.e(
          'legacy quarantine interrupted',
          error: error,
          stackTrace: stack,
        );
      }
    }
    await _initTheme(ref);
    ref.read(appRouterProvider);
    if (ref.read(migrationGateProvider).canStartData) {
      await coordinator.startData(() => resumeDataStartup(ref));
    }
  } catch (error, stack) {
    logger.f('bootstrap failed', error: error, stackTrace: stack);
    rethrow;
  }
}

Future<void> _initLocaleSafely() async {
  try {
    await setupPluralResolvers();
    await applyStoredLanguage();
  } catch (error, stack) {
    logger.e(
      'locale init failed, staying on base',
      error: error,
      stackTrace: stack,
    );
  }
}

/// 场景背景启动准备：文件失效/坏图时清理 KV 回到原主题；有效图预载入图片缓存，
/// 让首帧直接出图不闪深色底（超时只表示不阻塞启动，加载完会自行重绘）。
Future<void> _prepareSceneBackground() async {
  final name = MoodiaryKVs.backgroundImage.get()?.trim() ?? '';
  if (name.isEmpty) return;
  final file = File(AppFiles.getRealPath('background', name));
  if (!await file.exists()) {
    logger.d('scene background missing, falling back to theme');
    MoodiaryKVs.backgroundImage.set('');
    MoodiaryKVs.backgroundTone.set('');
    return;
  }

  // 取色缓存缺失或版本过期（规则调整）时，用存盘图重新采样，避免继续沿用旧配色。
  if (SceneTone.tryDecode(MoodiaryKVs.backgroundTone.get() ?? '') == null) {
    try {
      final tone = await const SceneBackgroundService().sampleTone(
        await file.readAsBytes(),
      );
      MoodiaryKVs.backgroundTone.set(tone.encode());
    } catch (error, stack) {
      logger.e(
        'scene background tone resample failed',
        error: error,
        stackTrace: stack,
      );
    }
  }

  var failed = false;
  final done = Completer<void>();
  final stream = FileImage(file).resolve(ImageConfiguration.empty);
  void finish() {
    if (!done.isCompleted) done.complete();
  }

  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (_, _) => finish(),
    onError: (_, _) {
      failed = true;
      finish();
    },
  );
  stream.addListener(listener);
  try {
    await done.future.timeout(const Duration(milliseconds: 1500));
  } on TimeoutException {
    // 首次解码较慢时不阻塞启动，解码完成后背景层会自行重绘。
  } finally {
    stream.removeListener(listener);
  }
  if (failed) {
    logger.d('scene background decode failed, falling back to theme');
    MoodiaryKVs.backgroundImage.set('');
    MoodiaryKVs.backgroundTone.set('');
  }
}

Future<void> _initTheme(Ref ref) async {
  final settings = ref.read(appSettingsControllerProvider.notifier);
  final mode = ThemeMode.values[MoodiaryKVs.themeMode.get()!];
  final builder = ref.read(themeBuilderProvider);
  try {
    final font = await ref.read(fontRepositoryProvider).getActiveFont();
    settings.initFromBuilt(
      await builder.buildTheme(customFont: font?.themeDescriptor),
      themeMode: mode,
    );
  } catch (error, stack) {
    logger.e(
      'theme init failed, using default',
      error: error,
      stackTrace: stack,
    );
    try {
      settings.initFromBuilt(await builder.buildTheme(), themeMode: mode);
    } catch (error, stack) {
      logger.e('default theme build failed', error: error, stackTrace: stack);
    }
  }
}

void _configureSystemUi() {
  if (Platform.isAndroid) {
    unawaited(_enableHighRefreshRate());
  }
  unawaited(SystemChrome.setEnabledSystemUIMode(.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  applyDeviceOrientationLock();
}

Future<void> _enableHighRefreshRate() async {
  try {
    await FlutterDisplayMode.setHighRefreshRate();
  } catch (error, stack) {
    logger.e('high refresh rate unavailable', error: error, stackTrace: stack);
  }
}
