import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mui/src/themes/theme_data.dart';

/// [MuiThemeContext.safeBottom] 的下限。
///
/// 手势导航设备把 `MediaQuery.padding.bottom` 上报为 0（HyperOS 实测），只按
/// 系统 inset 留白的页面会把最后一块内容贴死屏幕底边、看着像被切掉，
/// 所以底部安全留白至少给 16。
const _kMinSafeBottom = 16.0;

final Expando<MuiThemeData> _views = Expando<MuiThemeData>('mui theme view');

class MuiTheme extends StatelessWidget {
  const MuiTheme({super.key, required this.data, required this.child});

  final ThemeData data;
  final Widget child;

  static MuiThemeData of(BuildContext context) => viewOf(Theme.of(context));

  static MuiThemeData viewOf(ThemeData raw) =>
      _views[raw] ??= MuiThemeData(raw);

  @override
  Widget build(BuildContext context) => Theme(data: data, child: child);
}

extension MuiThemeContext on BuildContext {
  MuiThemeData get theme => MuiTheme.of(this);

  /// 底部安全留白：系统手势条 inset，但不小于 [_kMinSafeBottom]。
  double get safeBottom =>
      math.max(MediaQuery.paddingOf(this).bottom, _kMinSafeBottom);
}
