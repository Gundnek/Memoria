import 'package:flutter/physics.dart';
import 'package:mui/mui.dart';

/// 玻璃圆角方形动作按钮：按压回弹，材质与透明度沿用 [MGlassContainer]。
class MGlassActionButton extends StatefulWidget {
  final Widget icon;
  final String? tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double borderRadius;

  const MGlassActionButton({
    super.key,
    required this.icon,
    this.tooltip,
    this.onPressed,
    this.size = 60,
    this.borderRadius = 16,
  });

  @override
  State<MGlassActionButton> createState() => _MGlassActionButtonState();
}

class _MGlassActionButtonState extends State<MGlassActionButton>
    with SingleTickerProviderStateMixin {
  static const _pressedScale = 0.96;
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 550,
    ratio: 0.8,
  );

  late final _scale = AnimationController.unbounded(vsync: this, value: 1);

  void _press(TapDownDetails details) {
    _scale.animateTo(
      _pressedScale,
      duration: const Duration(milliseconds: 75),
      curve: Curves.easeOutCubic,
    );
  }

  void _release() {
    _scale.animateWith(
      SpringSimulation(
        _spring,
        _scale.value,
        1,
        0,
        snapToEnd: true,
        tolerance: const Tolerance(distance: 0.0001, velocity: 0.001),
      ),
    );
  }

  void _tap() {
    if (_scale.value >= 1) _scale.value = (1 + _pressedScale) / 2;
    _release();
    widget.onPressed?.call();
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final onPressed = widget.onPressed;
    final tooltip = widget.tooltip;
    final animate =
        onPressed != null && !MediaQuery.disableAnimationsOf(context);
    Widget button = GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.opaque,
      onTapDown: animate ? _press : null,
      onTap: animate ? _tap : onPressed,
      onTapCancel: animate ? _release : null,
      child: ScaleTransition(
        scale: animate ? _scale : const AlwaysStoppedAnimation(1.0),
        child: SizedBox.square(
          dimension: widget.size,
          child: MGlassContainer(
            borderRadius: widget.borderRadius,
            sceneBlur: MuiGlassTokens.navBlur,
            sceneSaturation: 1,
            child: IconTheme.merge(
              data: IconThemeData(size: 24, color: scheme.onSurface),
              child: Center(child: widget.icon),
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) {
      button = Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: button,
      );
    }
    return Semantics(
      container: true,
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      onTap: onPressed,
      child: button,
    );
  }
}
