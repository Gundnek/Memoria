import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:mui/mui.dart';

class MGlassNavDestination {
  final Widget icon;
  final String label;

  const MGlassNavDestination({required this.icon, required this.label});
}

/// 贴底边栏：全宽、贴屏幕底边并延伸到安全区，玻璃材质与透明度保持原样。
class MGlassNavBar extends StatefulWidget {
  /// 标签区高度（不含底部安全区）。
  static const double height = 68;

  final List<MGlassNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const MGlassNavBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  @override
  State<MGlassNavBar> createState() => _MGlassNavBarState();
}

class _MGlassNavBarState extends State<MGlassNavBar>
    with SingleTickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 560,
    ratio: 0.8,
  );
  static const _indicatorId = 'indicator';

  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.selectedIndex.toDouble(),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = widget.selectedIndex.toDouble();
    }
  }

  @override
  void didUpdateWidget(covariant MGlassNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.selectedIndex.toDouble();
    if (oldWidget.destinations.length != widget.destinations.length ||
        MediaQuery.disableAnimationsOf(context)) {
      _position.value = target;
    } else if (oldWidget.selectedIndex != widget.selectedIndex) {
      _position.animateWith(
        SpringSimulation(
          _spring,
          _position.value,
          target,
          _position.velocity,
          snapToEnd: true,
          tolerance: const Tolerance(distance: 0.001, velocity: 0.02),
        ),
      );
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  /// 场景模式底栏：背景取色玻璃底（alpha 自适应）+ 固定 blur 24 + 顶部 1px 内高光 + 向上投影。
  Widget _buildSceneBackground(MuiGlassTokens glass) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: MuiGlassTokens.navShadow,
            offset: Offset(0, -2),
            blurRadius: 12,
          ),
        ],
      ),
      child: ClipRect(
        child: BackdropFilter(
          filter: mGlassBackdropFilter(blur: MuiGlassTokens.navBlur),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: glass.glassColor),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: MuiGlassTokens.navTopHighlight),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final tabCount = widget.destinations.length;
    final theme = context.theme;
    final scheme = theme.colors;
    final glass = theme.glass;
    final scene = glass.enabled;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        height: MGlassNavBar.height + bottomInset,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            if (scene)
              _buildSceneBackground(glass)
            else
              const MGlassContainer(borderRadius: 0, child: SizedBox.expand()),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: MGlassNavBar.height,
              child: CustomMultiChildLayout(
                delegate: _NavBarLayout(
                  position: _position,
                  tabCount: tabCount,
                  textDirection: Directionality.of(context),
                ),
                children: [
                  if (tabCount > 0)
                    LayoutId(
                      id: _indicatorId,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: scene
                              ? MuiGlassTokens.navIndicatorFill
                              : scheme.primary.withValues(alpha: 0.16),
                          shape: RoundedRectangleBorder(
                            borderRadius: const BorderRadius.all(
                              Radius.circular(_indicatorRadius),
                            ),
                            side: scene
                                ? const BorderSide(
                                    color: MuiGlassTokens.navIndicatorBorder,
                                  )
                                : BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  for (var index = 0; index < tabCount; index++)
                    LayoutId(
                      id: index,
                      child: _Tab(
                        destination: widget.destinations[index],
                        selected: index == widget.selectedIndex,
                        onTap: () => widget.onDestinationSelected(index),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _indicatorRadius = 22.0;
const _indicatorHeight = 52.0;
const _indicatorMaxWidth = 96.0;
const _indicatorHorizontalMargin = 8.0;

class _NavBarLayout extends MultiChildLayoutDelegate {
  _NavBarLayout({
    required this.position,
    required this.tabCount,
    required this.textDirection,
  }) : super(relayout: position);

  static const _insetX = 8.0;
  static const _insetY = 4.0;

  final AnimationController position;
  final int tabCount;
  final TextDirection textDirection;

  @override
  void performLayout(Size size) {
    final rtl = textDirection == .rtl;
    final contentWidth = math.max(0.0, size.width - _insetX * 2);
    final tabHeight = math.max(0.0, size.height - _insetY * 2);
    final tabWidth = tabCount == 0 ? 0.0 : contentWidth / tabCount;
    final tabConstraints = BoxConstraints.tightFor(
      width: tabWidth,
      height: tabHeight,
    );
    for (var index = 0; index < tabCount; index++) {
      final column = rtl ? tabCount - 1 - index : index;
      layoutChild(index, tabConstraints);
      positionChild(index, Offset(_insetX + column * tabWidth, _insetY));
    }

    if (tabCount == 0) return;
    final baseWidth = math.max(
      0.0,
      math.min(tabWidth - _indicatorHorizontalMargin * 2, _indicatorMaxWidth),
    );
    final baseHeight = math.min(_indicatorHeight, tabHeight);
    final stretch = math.min(position.velocity.abs() * 0.02, 0.14);
    final width = baseWidth * (1 + stretch);
    final height = baseHeight / (1 + stretch);
    final column = rtl ? tabCount - 1 - position.value : position.value;
    final left = (column * tabWidth + (tabWidth - width) / 2).clamp(
      0.0,
      math.max(0.0, contentWidth - width),
    );
    layoutChild(
      _MGlassNavBarState._indicatorId,
      BoxConstraints.tightFor(width: width, height: height),
    );
    positionChild(
      _MGlassNavBarState._indicatorId,
      Offset(_insetX + left, (size.height - height) / 2),
    );
  }

  @override
  bool shouldRelayout(_NavBarLayout oldDelegate) =>
      position != oldDelegate.position ||
      tabCount != oldDelegate.tabCount ||
      textDirection != oldDelegate.textDirection;
}

class _Tab extends StatelessWidget {
  final MGlassNavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _Tab({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final glass = theme.glass;
    final scene = glass.enabled;
    final label = theme.typography.labelSmall;
    final inheritedStyle = DefaultTextStyle.of(context).style;
    final Color? sceneIcon = scene
        ? (selected
              ? MuiGlassTokens.navSelectedIcon
              : MuiGlassTokens.navUnselectedIcon)
        : null;
    final Color? sceneLabel = scene
        ? (selected
              ? MuiGlassTokens.navSelectedLabel
              : MuiGlassTokens.navUnselectedLabel)
        : null;
    final labelStyle = (selected ? label.emphasized : label).onSurface.copyWith(
      height: inheritedStyle.height,
      letterSpacing: inheritedStyle.letterSpacing,
      color: sceneLabel,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        child: ExcludeSemantics(
          child: SizedBox.expand(
            child: FittedBox(
              fit: .scaleDown,
              child: Column(
                mainAxisSize: .min,
                spacing: 2.0,
                children: [
                  IconTheme.merge(
                    data: IconThemeData(
                      size: 25,
                      color:
                          sceneIcon ??
                          (selected
                              ? theme.colors.primary
                              : theme.colors.onSurface),
                    ),
                    child: destination.icon,
                  ),
                  Text(
                    destination.label,
                    maxLines: 1,
                    overflow: .ellipsis,
                    textAlign: .center,
                    style: labelStyle,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
