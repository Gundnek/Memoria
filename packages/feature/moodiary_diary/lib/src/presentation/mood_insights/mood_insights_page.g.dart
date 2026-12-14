// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'mood_insights_page.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 洞察数据缓存：记住最近一次计算结果（含期间键）。有意的 keepAlive 例外：
/// 进页先用缓存直接显示、后台静默刷新（_load 每次算完都会 put）；
/// 启动预热见 mobile 的 runStartupMaintenance，常驻代价是一份期间摘要。

@ProviderFor(MoodInsightsCache)
final moodInsightsCacheProvider = MoodInsightsCacheProvider._();

/// 洞察数据缓存：记住最近一次计算结果（含期间键）。有意的 keepAlive 例外：
/// 进页先用缓存直接显示、后台静默刷新（_load 每次算完都会 put）；
/// 启动预热见 mobile 的 runStartupMaintenance，常驻代价是一份期间摘要。
final class MoodInsightsCacheProvider
    extends $AsyncNotifierProvider<MoodInsightsCache, MoodInsightsData?> {
  /// 洞察数据缓存：记住最近一次计算结果（含期间键）。有意的 keepAlive 例外：
  /// 进页先用缓存直接显示、后台静默刷新（_load 每次算完都会 put）；
  /// 启动预热见 mobile 的 runStartupMaintenance，常驻代价是一份期间摘要。
  MoodInsightsCacheProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'moodInsightsCacheProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$moodInsightsCacheHash();

  @$internal
  @override
  MoodInsightsCache create() => MoodInsightsCache();
}

String _$moodInsightsCacheHash() => r'dfab66b88a26fc9a9640125b87c135a677619e07';

/// 洞察数据缓存：记住最近一次计算结果（含期间键）。有意的 keepAlive 例外：
/// 进页先用缓存直接显示、后台静默刷新（_load 每次算完都会 put）；
/// 启动预热见 mobile 的 runStartupMaintenance，常驻代价是一份期间摘要。

abstract class _$MoodInsightsCache extends $AsyncNotifier<MoodInsightsData?> {
  FutureOr<MoodInsightsData?> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<MoodInsightsData?>, MoodInsightsData?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<MoodInsightsData?>, MoodInsightsData?>,
              AsyncValue<MoodInsightsData?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
