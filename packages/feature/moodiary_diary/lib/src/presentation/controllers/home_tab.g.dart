// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'home_tab.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 首页 tab 栈的当前 tab 下标（0 日记 / 1 助手 / 2 我的）。

@ProviderFor(HomeTab)
final homeTabProvider = HomeTabProvider._();

/// 首页 tab 栈的当前 tab 下标（0 日记 / 1 助手 / 2 我的）。
final class HomeTabProvider extends $NotifierProvider<HomeTab, int> {
  /// 首页 tab 栈的当前 tab 下标（0 日记 / 1 助手 / 2 我的）。
  HomeTabProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'homeTabProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$homeTabHash();

  @$internal
  @override
  HomeTab create() => HomeTab();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$homeTabHash() => r'a0f08e60d8a242c9f67abbd8292024e90092b75b';

/// 首页 tab 栈的当前 tab 下标（0 日记 / 1 助手 / 2 我的）。

abstract class _$HomeTab extends $Notifier<int> {
  int build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
