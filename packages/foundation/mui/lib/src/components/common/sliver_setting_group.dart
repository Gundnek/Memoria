import 'package:mui/mui.dart';

class MSliverSettingGroup extends StatelessWidget {
  final String? title;

  final List<Widget> children;

  final Color? color;

  const MSliverSettingGroup({
    super.key,
    this.title,
    required this.children,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final glass = theme.glass;
    final scene = glass.enabled;
    final radius = Radius.circular(scene ? glass.cardRadius : theme.radii.lg);
    final last = children.length - 1;

    Widget item(int i) {
      final isFirst = i == 0;
      final isLast = i == last;
      if (!isFirst && !isLast) return children[i];
      return ClipRRect(
        borderRadius: .vertical(
          top: isFirst ? radius : Radius.zero,
          bottom: isLast ? radius : Radius.zero,
        ),
        child: children[i],
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        if (title != null)
          SliverToBoxAdapter(child: SettingTitleTile(title: title)),
        DecoratedSliver(
          decoration: ShapeDecoration(
            color:
                color ??
                (scene ? glass.cardFill : theme.colors.surfaceContainerLow),
            shadows: scene ? glass.cardShadows : null,
            shape: RoundedRectangleBorder(
              borderRadius: .all(radius),
              side: scene
                  ? BorderSide(
                      color: glass.cardBorder,
                      width: MuiGlassTokens.cardBorderWidth,
                    )
                  : BorderSide.none,
            ),
          ),
          sliver: SliverList.separated(
            itemCount: children.length,
            itemBuilder: (_, i) => item(i),
            separatorBuilder: (_, _) => const MSettingDivider(),
          ),
        ),
      ],
    );
  }
}
