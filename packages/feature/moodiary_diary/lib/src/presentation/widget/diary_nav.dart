import 'package:flutter/widgets.dart';
import 'package:moodiary_router/moodiary_router.dart';

void openDiaryDetail(BuildContext context, String diaryId) {
  DiaryRoute(diaryId: diaryId).push(context);
}

/// 管理页（分类 / 标签）里点条目：跳回首页，让首页按该条目的筛选显示。
///
/// pop 带上结果，[CategoryDrawer] 据此把「点条目跳走」与「纯返回」区分开：
/// 只有纯返回才恢复进入面板前的侧边栏展开状态。
void popHomeFromManagerPanel(BuildContext context) {
  Navigator.of(context)
      .popUntilWithResult<bool>((route) => route.isFirst, true);
}
