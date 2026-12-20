import 'package:glassmorphism/glassmorphism.dart' as frosted;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as liquid;
import 'package:mui/mui.dart';

import 'glass_platform.dart';

class MGlassContainer extends StatelessWidget {
  const MGlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 16,
    this.padding = EdgeInsets.zero,
    this.sceneBlur,
    this.sceneSaturation = MuiGlassTokens.panelSaturation,
  }) : _shape = BoxShape.rectangle;

  const MGlassContainer.card({
    super.key,
    required this.child,
    this.borderRadius = 12,
    this.padding = const EdgeInsets.all(16),
    this.sceneBlur,
    this.sceneSaturation = MuiGlassTokens.panelSaturation,
  }) : _shape = BoxShape.rectangle;

  const MGlassContainer.circle({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.sceneBlur,
    this.sceneSaturation = MuiGlassTokens.panelSaturation,
  }) : borderRadius = 0,
       _shape = BoxShape.circle;

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  /// 场景模式模糊半径；null 用面板默认 40px（底栏/悬浮按钮传 24px）。
  final double? sceneBlur;

  /// 场景模式饱和度提升；底栏/悬浮按钮按参考手机底栏传 1.0。
  final double sceneSaturation;

  final BoxShape _shape;

  Widget _buildScene(BuildContext context, MuiGlassTokens glass) {
    final isCircle = _shape == BoxShape.circle;
    final radius = BorderRadius.circular(borderRadius);
    final fill = DecoratedBox(
      decoration: BoxDecoration(
        color: glass.glassColor,
        shape: _shape,
        borderRadius: isCircle ? null : radius,
      ),
      child: Padding(padding: padding, child: child),
    );
    final filtered = BackdropFilter(
      filter: mGlassBackdropFilter(
        blur: sceneBlur ?? MuiGlassTokens.panelBlur,
        saturation: sceneSaturation,
      ),
      child: fill,
    );
    final clipped = isCircle
        ? ClipOval(child: filtered)
        : ClipRRect(borderRadius: radius, child: filtered);
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: _shape,
        borderRadius: isCircle ? null : radius,
        border: Border.all(color: MuiGlassTokens.overlayBorder, width: 1),
      ),
      child: clipped,
    );
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.theme.glass;
    if (glass.enabled) return _buildScene(context, glass);

    if (usesLiquidGlass) {
      return liquid.GlassContainer(
        shape: _shape == BoxShape.circle
            ? const liquid.LiquidOval()
            : liquid.LiquidRoundedRectangle(borderRadius: borderRadius),
        useOwnLayer: true,
        padding: padding,
        child: child,
      );
    }

    final theme = context.theme;
    final colors = theme.colors;
    final tint = theme.isDark
        ? colors.surfaceContainerHigh
        : colors.surfaceContainer;
    return frosted.GlassmorphicContainer(
      shape: _shape,
      borderRadius: borderRadius,
      padding: padding,
      clipBehavior: Clip.none,
      blur: 10,
      border: theme.borders.hairline,
      linearGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [tint.withValues(alpha: 0.66), tint.withValues(alpha: 0.52)],
      ),
      borderGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          colors.outlineVariant,
          colors.outlineVariant.withValues(alpha: 0.45),
        ],
      ),
      child: child,
    );
  }
}
