import 'package:mui/mui.dart';

/// 内容卡片容器：场景模式下按参考卡片造型渲染（圆角 19、细边、4px 暗影），
/// 非场景模式回落为现有 `Card.filled(surfaceContainerLow)`，布局零变化。
///
/// 场景模式下卡片填色 alpha 很低（0.08–0.10），`cardBlur > 0` 时在卡片内部挂一层
/// `BackdropFilter(blur(cardBlur))`（参考 `backdrop-filter: blur(var(--card-blur))`）；
/// `cardBlur == 0` 不挂滤镜，直接透出未模糊背景。
class MGlassCard extends StatelessWidget {
  const MGlassCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.margin = const EdgeInsets.all(4),
    this.color,
    this.borderRadius,
    this.overlayColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  /// 非场景模式回落底色（默认 `surfaceContainerLow`）；场景模式忽略。
  final Color? color;

  /// 非场景模式圆角；场景模式固定用玻璃令牌的 19。
  final double? borderRadius;

  /// 叠加色（如选中态）：与底色做 alpha 合成，场景/非场景语义一致。
  final Color? overlayColor;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final glass = theme.glass;
    final radius = glass.enabled
        ? glass.cardRadius
        : (borderRadius ?? theme.radii.lg);
    final shape = BorderRadius.circular(radius);
    final content = Padding(padding: padding, child: child);

    if (!glass.enabled) {
      final base = color ?? theme.colors.surfaceContainerLow;
      return Card.filled(
        margin: margin,
        color: overlayColor == null
            ? base
            : Color.alphaBlend(overlayColor!, base),
        shape: RoundedRectangleBorder(borderRadius: shape),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    final fill = overlayColor == null
        ? glass.cardFill
        : Color.alphaBlend(overlayColor!, glass.cardFill);
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: shape,
        border: glass.cardBorderSide,
      ),
      child: content,
    );
    if (glass.cardBlur > 0) {
      body = BackdropFilter(
        filter: mGlassBackdropFilter(blur: glass.cardBlur),
        child: body,
      );
    }
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: glass.cardShadows,
        ),
        child: ClipRRect(borderRadius: shape, child: body),
      ),
    );
  }
}
