import 'package:flutter_test/flutter_test.dart';
import 'package:mui/mui.dart';

const _sceneGlass = MuiGlassTokens(
  enabled: true,
  backgroundBlur: 6,
  cardBlur: 12,
  cardFill: Color.fromRGBO(48, 96, 96, 0.10),
  cardBorder: Color.fromRGBO(120, 150, 150, 0.12),
  cardShadow: Color.fromRGBO(19, 38, 38, 0.35),
  glassTint: Color.fromRGBO(40, 86, 92, 1),
  glassAlpha: 0.3,
);

void main() {
  test('非场景模式：glass 令牌关闭，主题保持原样', () {
    final theme = buildMuiTheme(brightness: .dark);
    final view = MuiTheme.viewOf(theme);
    expect(view.glass.enabled, isFalse);
    expect(theme.scaffoldBackgroundColor, isNot(Colors.transparent));
    expect(theme.appBarTheme.backgroundColor, theme.colorScheme.surface);
  });

  test('场景模式：透明 Scaffold/AppBar、卡片 19 圆角与细边、玻璃色由令牌给出', () {
    final theme = buildMuiTheme(brightness: .dark, glass: _sceneGlass);
    final view = MuiTheme.viewOf(theme);
    expect(view.glass, same(_sceneGlass));
    expect(theme.scaffoldBackgroundColor, Colors.transparent);
    expect(theme.appBarTheme.backgroundColor, Colors.transparent);

    final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(19));
    expect(shape.side.color, _sceneGlass.cardBorder);
    expect(shape.side.width, MuiGlassTokens.cardBorderWidth);
    expect(theme.cardTheme.color, _sceneGlass.cardFill);
    expect(
      view.glass.glassColor,
      _sceneGlass.glassTint.withValues(alpha: _sceneGlass.glassAlpha),
    );
    expect(view.glass.cardShadows.single.offset, const Offset(4, 4));
    expect(view.glass.cardShadows.single.blurRadius, 4);
  });

  testWidgets('MGlassCard：非场景回落 Card.filled；场景画玻璃卡与卡片模糊', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMuiTheme(brightness: .light),
        home: const Scaffold(body: MGlassCard(child: Text('卡片'))),
      ),
    );
    expect(find.byType(Card), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMuiTheme(brightness: .dark, glass: _sceneGlass),
        home: const Scaffold(body: MGlassCard(child: Text('卡片'))),
      ),
    );
    // MaterialApp 的主题切换走 AnimatedTheme，等过渡结束再断言场景模式。
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNothing);
    expect(find.byType(BackdropFilter), findsOneWidget);
    final glassCard = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((w) => w.decoration)
        .whereType<BoxDecoration>()
        .firstWhere(
          (d) =>
              d.borderRadius == BorderRadius.circular(19) && d.color != null,
        );
    expect(glassCard.color, _sceneGlass.cardFill);
    expect(glassCard.border, _sceneGlass.cardBorderSide);
    expect(glassCard.boxShadow, isNull);
    final shadowed = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((w) => w.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.boxShadow != null);
    expect(shadowed.boxShadow, _sceneGlass.cardShadows);

    // cardBlur = 0：玻璃卡也不挂 BackdropFilter。
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMuiTheme(
          brightness: .dark,
          glass: _sceneGlass.copyWith(cardBlur: 0),
        ),
        home: const Scaffold(body: MGlassCard(child: Text('卡片'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('底栏场景模式：背景换为 24px 模糊玻璃、指示器白 12% 带细边', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMuiTheme(brightness: .dark, glass: _sceneGlass),
        home: Scaffold(
          extendBody: true,
          body: const SizedBox.expand(),
          bottomNavigationBar: MGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: [
              for (var i = 0; i < 3; i++)
                MGlassNavDestination(
                  icon: const Icon(LucideIcons.bookText),
                  label: '标签$i',
                ),
            ],
          ),
        ),
      ),
    );
    final nav = find.byType(MGlassNavBar);
    expect(
      find.descendant(of: nav, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    final indicator = find.descendant(
      of: nav,
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is ShapeDecoration &&
            (w.decoration as ShapeDecoration).shape is RoundedRectangleBorder,
      ),
    );
    final decoration =
        tester.widget<DecoratedBox>(indicator).decoration as ShapeDecoration;
    final shape = decoration.shape as RoundedRectangleBorder;
    expect(decoration.color, Colors.white.withValues(alpha: 0.12));
    expect(shape.side.color, Colors.white.withValues(alpha: 0.20));
  });
}
