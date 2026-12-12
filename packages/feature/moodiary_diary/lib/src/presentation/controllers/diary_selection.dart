import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'diary_selection.g.dart';

/// 多选模式是否激活。与 [diarySelection] 的选中集分开：把选择清空
/// （「取消全选」、逐个反选到 0 个）只是取消多选，不退出多选模式；
/// 退出是显式动作（X / 返回 / 切换筛选与排序等上下文）。
@Riverpod(keepAlive: true)
class DiarySelectionActive extends _$DiarySelectionActive {
  @override
  bool build() => false;

  void enter() => state = true;

  void exit() => state = false;
}

@Riverpod(keepAlive: true)
class DiarySelection extends _$DiarySelection {
  @override
  Set<String> build() => const {};

  void enter(String id) {
    ref.read(diarySelectionActiveProvider.notifier).enter();
    state = {id};
  }

  void toggle(String id) {
    final next = {...state};
    if (!next.remove(id)) next.add(id);
    state = next;
  }

  /// 全选：直接换成给定的全部 id（含尚未加载的日记）。
  void selectAll(Iterable<String> ids) => state = {...ids};

  /// 取消全选：只清空选中集，留在多选模式里。
  void deselectAll() => state = const {};

  /// 清空选中集并退出多选模式。
  void clear() {
    ref.read(diarySelectionActiveProvider.notifier).exit();
    state = const {};
  }
}
