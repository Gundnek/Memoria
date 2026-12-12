// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'diary_graph_page.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 知识图谱数据。有意的 keepAlive 例外：跨打开缓存让进页直接显示、不转圈
/// （启动后台预热见 mobile 的 runStartupMaintenance），常驻代价只是节点预览文本；
/// 日记变更仍按下方监听失效重算，刷新期间 UI 显示旧图。

@ProviderFor(diaryGraph)
final diaryGraphProvider = DiaryGraphProvider._();

/// 知识图谱数据。有意的 keepAlive 例外：跨打开缓存让进页直接显示、不转圈
/// （启动后台预热见 mobile 的 runStartupMaintenance），常驻代价只是节点预览文本；
/// 日记变更仍按下方监听失效重算，刷新期间 UI 显示旧图。

final class DiaryGraphProvider
    extends
        $FunctionalProvider<
          AsyncValue<DiaryGraphData>,
          DiaryGraphData,
          FutureOr<DiaryGraphData>
        >
    with $FutureModifier<DiaryGraphData>, $FutureProvider<DiaryGraphData> {
  /// 知识图谱数据。有意的 keepAlive 例外：跨打开缓存让进页直接显示、不转圈
  /// （启动后台预热见 mobile 的 runStartupMaintenance），常驻代价只是节点预览文本；
  /// 日记变更仍按下方监听失效重算，刷新期间 UI 显示旧图。
  DiaryGraphProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'diaryGraphProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$diaryGraphHash();

  @$internal
  @override
  $FutureProviderElement<DiaryGraphData> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<DiaryGraphData> create(Ref ref) {
    return diaryGraph(ref);
  }
}

String _$diaryGraphHash() => r'683c94351f3ff37dc0316ea2f46eed6bcbe54966';
