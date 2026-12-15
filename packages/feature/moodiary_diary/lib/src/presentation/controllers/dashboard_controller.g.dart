// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'dashboard_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 仪表盘统计（我的页 + 日历页共用）。有意的 keepAlive 例外：跨打开缓存
/// 让日历/我的直接显示（启动预热见 mobile 的 runStartupMaintenance）；
/// 增删改由下方事件监听置 stale，me 页 / 日历页激活时 `refreshIfStale` 拉平。

@ProviderFor(DashboardController)
final dashboardControllerProvider = DashboardControllerProvider._();

/// 仪表盘统计（我的页 + 日历页共用）。有意的 keepAlive 例外：跨打开缓存
/// 让日历/我的直接显示（启动预热见 mobile 的 runStartupMaintenance）；
/// 增删改由下方事件监听置 stale，me 页 / 日历页激活时 `refreshIfStale` 拉平。
final class DashboardControllerProvider
    extends $AsyncNotifierProvider<DashboardController, DashboardStats> {
  /// 仪表盘统计（我的页 + 日历页共用）。有意的 keepAlive 例外：跨打开缓存
  /// 让日历/我的直接显示（启动预热见 mobile 的 runStartupMaintenance）；
  /// 增删改由下方事件监听置 stale，me 页 / 日历页激活时 `refreshIfStale` 拉平。
  DashboardControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dashboardControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dashboardControllerHash();

  @$internal
  @override
  DashboardController create() => DashboardController();
}

String _$dashboardControllerHash() =>
    r'c353762b25a2b28f76f4615da946e44dc1fe6cab';

/// 仪表盘统计（我的页 + 日历页共用）。有意的 keepAlive 例外：跨打开缓存
/// 让日历/我的直接显示（启动预热见 mobile 的 runStartupMaintenance）；
/// 增删改由下方事件监听置 stale，me 页 / 日历页激活时 `refreshIfStale` 拉平。

abstract class _$DashboardController extends $AsyncNotifier<DashboardStats> {
  FutureOr<DashboardStats> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<DashboardStats>, DashboardStats>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<DashboardStats>, DashboardStats>,
              AsyncValue<DashboardStats>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
