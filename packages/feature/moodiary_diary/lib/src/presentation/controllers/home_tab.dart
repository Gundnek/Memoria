import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'home_tab.g.dart';

/// 首页 tab 栈的当前 tab 下标（0 日记 / 1 助手 / 2 我的）。
@Riverpod(keepAlive: true)
class HomeTab extends _$HomeTab {
  @override
  int build() => 0;

  void select(int index) => state = index;
}
