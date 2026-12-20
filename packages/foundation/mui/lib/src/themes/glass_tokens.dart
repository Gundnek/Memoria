import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mui/src/themes/value.dart';

/// 场景模式（自定义背景）下的玻璃材质令牌。
///
/// 非场景模式 [enabled] 为 false，所有消费组件走原有样式；`moodiary_theme`
/// 读取 KV 与背景取色（`SceneTone`）后构建本令牌交给 `ThemeData.extensions`。
/// 数值与参考项目 `--glass-tint` / `--glass-alpha` / `--card-blur` /
/// `getCardStyleFromImage` 保持一致。
@immutable
class MuiGlassTokens extends ThemeExtension<MuiGlassTokens> with MuiValue {
  const MuiGlassTokens({
    this.enabled = false,
    this.backgroundBlur = 0,
    this.cardBlur = 0,
    this.cardFill = const Color.fromRGBO(217, 217, 217, 0.07),
    this.cardBorder = const Color.fromRGBO(255, 255, 255, 0.08),
    this.cardShadow = const Color.fromRGBO(0, 0, 0, 0.25),
    this.cardRadius = 19,
    this.glassTint = const Color.fromRGBO(41, 88, 94, 1),
    this.glassAlpha = 0.18,
  });

  /// 未启用场景模式时的空令牌。
  static const MuiGlassTokens disabled = MuiGlassTokens();

  /// 底部导航栏模糊（参考手机底栏 `blur(24px)`，不随卡片滑块）。
  static const double navBlur = 24;

  /// 侧边抽屉/面板模糊（参考抽屉与胶囊导航 `blur(40px) saturate(1.5)`）。
  static const double panelBlur = 40;

  /// 侧边抽屉/面板饱和度提升。
  static const double panelSaturation = 1.5;

  /// 卡片细边宽度（参考 1px）。
  static const double cardBorderWidth = 1;

  /// 例外页面（阅读正文/编辑器/锁屏/导出预览/附件详情）的实色深底。
  static const Color opaquePageSurface = Color.fromRGBO(20, 22, 25, 1);

  /// 浮层细边（参考 `rgba(255,255,255,0.10)`）。
  static const Color overlayBorder = Color.fromRGBO(255, 255, 255, 0.10);

  /// 侧边栏内输入框底色（参考玻璃面板上的半透明白）。
  static const Color panelFieldFill = Color.fromRGBO(255, 255, 255, 0.10);

  /// 侧边栏遮罩（参考 `bg-black/35`）。
  static const Color drawerScrim = Color.fromRGBO(0, 0, 0, 0.35);

  /// 底栏顶部 1px 内高光（参考 `inset 0 1px 0 rgba(255,255,255,0.07)`）。
  static const Color navTopHighlight = Color.fromRGBO(255, 255, 255, 0.07);

  /// 底栏向上投影（参考 `0 -2px 12px rgba(0,0,0,0.18)`）。
  static const Color navShadow = Color.fromRGBO(0, 0, 0, 0.18);

  /// 底栏选中指示器（参考白色 12% + 20% 细边）。
  static const Color navIndicatorFill = Color.fromRGBO(255, 255, 255, 0.12);
  static const Color navIndicatorBorder = Color.fromRGBO(255, 255, 255, 0.20);

  /// 底栏场景模式前景层次：选中白 0.9–1.0，未选中白 0.35–0.40。
  static const Color navSelectedIcon = Color.fromRGBO(255, 255, 255, 1);
  static const Color navUnselectedIcon = Color.fromRGBO(255, 255, 255, 0.40);
  static const Color navSelectedLabel = Color.fromRGBO(255, 255, 255, 0.90);
  static const Color navUnselectedLabel = Color.fromRGBO(255, 255, 255, 0.35);

  final bool enabled;

  /// 背景图自身模糊 0–20px。
  final double backgroundBlur;

  /// 全局卡片毛玻璃 0–20px。
  final double cardBlur;

  final Color cardFill;
  final Color cardBorder;
  final Color cardShadow;
  final double cardRadius;

  /// 玻璃底基色（RGB 不透明，alpha 由 [glassAlpha] 给出）。
  final Color glassTint;

  /// 玻璃底 alpha（0.12–0.40 或兜底 0.18）。
  final double glassAlpha;

  /// 浮层/底栏/抽屉/弹窗统一的玻璃填充色。
  Color get glassColor => glassTint.withValues(alpha: glassAlpha);

  /// 卡片阴影：参考 `4px 4px 4px`。
  List<BoxShadow> get cardShadows => [
    BoxShadow(color: cardShadow, offset: const Offset(4, 4), blurRadius: 4),
  ];

  BoxBorder get cardBorderSide =>
      Border.all(color: cardBorder, width: cardBorderWidth);

  @override
  List<Object?> get props => [
    enabled,
    backgroundBlur,
    cardBlur,
    cardFill,
    cardBorder,
    cardShadow,
    cardRadius,
    glassTint,
    glassAlpha,
  ];

  @override
  MuiGlassTokens copyWith({
    bool? enabled,
    double? backgroundBlur,
    double? cardBlur,
    Color? cardFill,
    Color? cardBorder,
    Color? cardShadow,
    double? cardRadius,
    Color? glassTint,
    double? glassAlpha,
  }) => MuiGlassTokens(
    enabled: enabled ?? this.enabled,
    backgroundBlur: backgroundBlur ?? this.backgroundBlur,
    cardBlur: cardBlur ?? this.cardBlur,
    cardFill: cardFill ?? this.cardFill,
    cardBorder: cardBorder ?? this.cardBorder,
    cardShadow: cardShadow ?? this.cardShadow,
    cardRadius: cardRadius ?? this.cardRadius,
    glassTint: glassTint ?? this.glassTint,
    glassAlpha: glassAlpha ?? this.glassAlpha,
  );

  @override
  MuiGlassTokens lerp(
    covariant ThemeExtension<MuiGlassTokens>? other,
    double t,
  ) {
    if (other is! MuiGlassTokens) return this;
    final second = t < 0.5 ? this : other;
    if (enabled != other.enabled) return second;
    return MuiGlassTokens(
      enabled: second.enabled,
      backgroundBlur: lerpDouble(backgroundBlur, other.backgroundBlur, t)!,
      cardBlur: lerpDouble(cardBlur, other.cardBlur, t)!,
      cardFill: Color.lerp(cardFill, other.cardFill, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassAlpha: lerpDouble(glassAlpha, other.glassAlpha, t)!,
    );
  }
}
