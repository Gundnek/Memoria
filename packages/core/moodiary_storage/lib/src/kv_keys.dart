import 'package:moodiary_storage/moodiary_storage.dart';

enum MoodiaryKVs<T extends Object> {
  appVersion<String>(),
  firstStart<bool>(defaultValue: true),

  searchIndexBackfilled<bool>(defaultValue: false),

  dbEngineMigrated<bool>(defaultValue: false),
  legacyAbandonJournal<String>(),

  contentSchemaV2<bool>(defaultValue: false),

  autoSync<bool>(defaultValue: false),

  mcpEnabled<bool>(defaultValue: false),

  reminders<String>(defaultValue: '[]'),
  reminderEnabled<bool>(defaultValue: false),
  reminderTapAction<String>(defaultValue: 'openApp'),

  mcpPort<int>(defaultValue: 8765),

  mcpAllowLan<bool>(defaultValue: false),

  syncPollInterval<int>(defaultValue: 30),

  syncProvider<String>(defaultValue: 'webdav'),

  syncConcurrency<int>(defaultValue: 8),

  /// 同步 push 阶段先只读 id + lastModified 决定要传哪几篇，默认开启。
  /// 关掉即回退到「全量读完整正文」的旧行为（出问题时的兜底开关）。
  syncLightweightScan<bool>(defaultValue: true),

  lastSyncTime<int>(defaultValue: 0),

  syncManifestStat<String>(defaultValue: ''),

  syncPendingLocal<bool>(defaultValue: true),

  syncKeyfileCache<String>(defaultValue: ''),

  syncKeyfilePendingBackends<List<String>>(),

  syncKeyConflictBackends<List<String>>(),

  syncForceMediaReuploadBackends<List<String>>(),

  syncDeviceId<String>(defaultValue: ''),

  lanSendTarget<String>(defaultValue: ''),

  themeAccentMode<int>(defaultValue: 0),

  themeAccentColor<int>(defaultValue: 0xFF2E59A7),

  moodPalette<String>(defaultValue: 'classic'),

  pendingMoodNotice<bool>(defaultValue: false),

  themeMode<int>(defaultValue: 0),

  /// 自定义背景（beauty 分支）：`background/` 目录下的文件名；空串 = 未设置，非场景模式。
  backgroundImage<String>(defaultValue: ''),

  /// 背景黑色遮罩 alpha，语义同参考项目 `maskOpacity`：0.1–1.0，越大图越暗。
  backgroundMaskOpacity<double>(defaultValue: 0.42),

  /// 背景图自身模糊 0–20px。
  backgroundBlur<double>(defaultValue: 0),

  /// 全局卡片毛玻璃模糊 0–20px；仅设置背景后生效。
  cardBlur<double>(defaultValue: 12),

  /// 背景图取色缓存（`SceneTone` JSON），首帧直接用，避免卡片底色闪变。
  backgroundTone<String>(defaultValue: ''),

  fontTheme<int>(defaultValue: 0),

  customFont<String>(defaultValue: ''),

  homeViewMode<int>(defaultValue: 3 /* ViewModeType.timeline.number */),
  homeSortMode<int>(defaultValue: 0 /* DiarySort.timeDesc.number */),

  /// 悬浮动作按钮位置（可用区域内 0~1 归一化坐标，x,y）。
  homeActionPosition<String>(defaultValue: ''),
  assistantActionPosition<String>(defaultValue: ''),

  // 首页卡片字段开关：默认全开，升级后与现状一致。
  // 日期时间始终显示，不在此列。
  homeCardMood<bool>(defaultValue: true),
  homeCardWeather<bool>(defaultValue: true),
  homeCardPlace<bool>(defaultValue: true),
  homeCardCategory<bool>(defaultValue: true),
  homeCardTag<bool>(defaultValue: true),
  homeCardSyncBadge<bool>(defaultValue: true),
  homeCardImage<bool>(defaultValue: true),

  categoryOrder<List<String>>(),

  exportSettings<String>(defaultValue: ''),

  searchHistory<List<String>>(),
  firstLineIndent<bool>(defaultValue: false),
  showWritingTime<bool>(defaultValue: true),
  showWordCount<bool>(defaultValue: true),

  editorImeHeightPortrait<double>(defaultValue: 0),
  editorImeHeightLandscape<double>(defaultValue: 0),
  editorToolbarOrder<List<String>>(),
  editorToolbarHidden<List<String>>(),

  lockNow<bool>(defaultValue: false),

  appLockHint<bool>(),
  appLockFailCount<int>(defaultValue: 0),
  appLockLockedUntil<int>(defaultValue: 0),
  supportBiometrics<bool>(defaultValue: false),
  backendPrivacy<bool>(defaultValue: false),

  qweatherApiHost<String>(),

  assistantEnabled<bool>(defaultValue: true),
  assistantActiveProviderId<String>(defaultValue: ''),

  assistantDisclaimerAccepted<bool>(defaultValue: false),

  assistantReasoningEffort<String>(),

  assistantLastProviderId<String>(defaultValue: ''),

  assistantLastModelId<String>(defaultValue: ''),

  assistantPermissionMode<String>(defaultValue: 'confirm'),

  assistantUserNotes<String>(defaultValue: ''),

  assistantMemoryEnabled<bool>(defaultValue: true),

  /// 智能助手联网总开关：关闭时不向模型提供 web_search / read_url。
  assistantWebEnabled<bool>(defaultValue: false),

  llmPresetCache<String>(defaultValue: ''),

  llmPresetCacheAt<int>(defaultValue: 0),

  embeddingModelId<String>(defaultValue: ''),

  embeddingDim<int>(defaultValue: 0),

  embeddingIndexStale<bool>(defaultValue: false),

  /// 模型下载源基址；空串是旧版「官方」的存法，仍按官方处理。
  /// 默认国内镜像，与 moodiary_ml 的 `HfHub.mirrorEndpoint` 一致（本层不能引用它）。
  modelDownloadEndpoint<String>(defaultValue: 'https://hf-mirror.com'),

  getWeather<bool>(defaultValue: false),

  autoWeather<bool>(defaultValue: false),

  autoPosition<bool>(defaultValue: false),

  autoNearestPlace<bool>(defaultValue: false),

  placeOrder<List<String>>(),

  mapTileSource<String>(defaultValue: 'esri'),

  weather<List<String>>(),

  supportPath<String>(),
  cachePath<String>(),
  uuid<String>(),
  local<bool>(defaultValue: false),
  language<String>(defaultValue: 'system');

  final T? defaultValue;

  const MoodiaryKVs({this.defaultValue});

  T? get() => KVStore.instance.get<T>(name) ?? defaultValue;

  void set(T value) => KVStore.instance.set<T>(name, value);

  void remove() => KVStore.instance.remove(name);

  void copyFrom(IKVSource source, {required IKVStorage into}) {
    final value = source.get<T>(name);
    if (value != null) into.set<T>(name, value);
  }

  KVNotifier<T> getNotifier() {
    if (defaultValue == null) {
      throw StateError(
        'MoodiaryKVs.$name has no defaultValue; getNotifier() requires one.',
      );
    }
    return KVStore.instance.getNotifier<T>(name, defaultValue as T);
  }

  KVNotifier<T> getNotifierOr(T fallback) {
    return KVStore.instance.getNotifier<T>(name, defaultValue ?? fallback);
  }
}

enum MoodiarySecureKVs {
  syncDek,

  webDavOption,

  s3Option,

  // 别直接读写这个键，走 AppLockPin —— 直接 set(pin) 会静默存进明文
  password,

  qweatherKey,

  tiandituKey,

  mcpToken;

  Future<String?> get() => SecureKVStore.instance.get(name);

  Future<void> set(String value) => SecureKVStore.instance.set(name, value);

  Future<void> remove() => SecureKVStore.instance.remove(name);
}
