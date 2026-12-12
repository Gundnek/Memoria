// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'diary_selection.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 多选模式是否激活。与 [diarySelection] 的选中集分开：把选择清空
/// （「取消全选」、逐个反选到 0 个）只是取消多选，不退出多选模式；
/// 退出是显式动作（X / 返回 / 切换筛选与排序等上下文）。

@ProviderFor(DiarySelectionActive)
final diarySelectionActiveProvider = DiarySelectionActiveProvider._();

/// 多选模式是否激活。与 [diarySelection] 的选中集分开：把选择清空
/// （「取消全选」、逐个反选到 0 个）只是取消多选，不退出多选模式；
/// 退出是显式动作（X / 返回 / 切换筛选与排序等上下文）。
final class DiarySelectionActiveProvider
    extends $NotifierProvider<DiarySelectionActive, bool> {
  /// 多选模式是否激活。与 [diarySelection] 的选中集分开：把选择清空
  /// （「取消全选」、逐个反选到 0 个）只是取消多选，不退出多选模式；
  /// 退出是显式动作（X / 返回 / 切换筛选与排序等上下文）。
  DiarySelectionActiveProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'diarySelectionActiveProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$diarySelectionActiveHash();

  @$internal
  @override
  DiarySelectionActive create() => DiarySelectionActive();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$diarySelectionActiveHash() =>
    r'd943aaa49b8e5703c0aa254fe080d992c7856464';

/// 多选模式是否激活。与 [diarySelection] 的选中集分开：把选择清空
/// （「取消全选」、逐个反选到 0 个）只是取消多选，不退出多选模式；
/// 退出是显式动作（X / 返回 / 切换筛选与排序等上下文）。

abstract class _$DiarySelectionActive extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(DiarySelection)
final diarySelectionProvider = DiarySelectionProvider._();

final class DiarySelectionProvider
    extends $NotifierProvider<DiarySelection, Set<String>> {
  DiarySelectionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'diarySelectionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$diarySelectionHash();

  @$internal
  @override
  DiarySelection create() => DiarySelection();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$diarySelectionHash() => r'18a4d81a713f3b47dd7571171d51363e4f6fcb29';

abstract class _$DiarySelection extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
