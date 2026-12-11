import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'diary_selection.g.dart';

@Riverpod(keepAlive: true)
class DiarySelection extends _$DiarySelection {
  @override
  Set<String> build() => const {};

  void enter(String id) => state = {id};

  void toggle(String id) {
    final next = {...state};
    if (!next.remove(id)) next.add(id);
    state = next;
  }

  /// 全选：直接换成给定的全部 id（含尚未加载的日记）。
  void selectAll(Iterable<String> ids) => state = {...ids};

  void clear() => state = const {};
}
