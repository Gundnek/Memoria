import 'package:flutter_test/flutter_test.dart';
import 'package:mui/mui.dart';

Future<void> _pumpNav(
  WidgetTester tester, {
  required int selectedIndex,
  ValueChanged<int>? onSelected,
  int tabCount = 3,
  double bottomInset = 24,
}) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(
    MaterialApp(
      theme: buildMuiTheme(brightness: .light),
      home: MediaQuery(
        data: MediaQueryData(
          viewPadding: EdgeInsets.only(bottom: bottomInset),
          padding: EdgeInsets.only(bottom: bottomInset),
        ),
        child: Scaffold(
          extendBody: true,
          body: const SizedBox.expand(),
          bottomNavigationBar: MGlassNavBar(
            selectedIndex: selectedIndex,
            onDestinationSelected: onSelected ?? (_) {},
            destinations: [
              for (final (icon, i) in const [
                (LucideIcons.bookText, 0),
                (LucideIcons.astroid, 1),
                (LucideIcons.circleUser, 2),
              ].take(tabCount))
                MGlassNavDestination(icon: Icon(icon), label: '标签$i'),
            ],
          ),
        ),
      ),
    ),
  );
}

Finder _indicator() => find.descendant(
  of: find.byType(MGlassNavBar),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is DecoratedBox &&
        widget.decoration is ShapeDecoration &&
        (widget.decoration as ShapeDecoration).shape is RoundedRectangleBorder,
  ),
);

void main() {
  testWidgets('贴底边栏占满宽度并把标签放在安全区上方', (tester) async {
    await _pumpNav(tester, selectedIndex: 0);

    final nav = find.byType(MGlassNavBar);
    expect(tester.getSize(nav), const Size(390, 68 + 24));
    expect(tester.getTopLeft(nav).dy, 844 - 92);
    expect(
      tester.getRect(find.text('标签0')).bottom,
      lessThanOrEqualTo(844 - 24),
    );
    expect(tester.getSize(_indicator()), const Size(96, 52));
    final shape =
        (tester.widget<DecoratedBox>(_indicator()).decoration
                    as ShapeDecoration)
                .shape
            as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(22));
  });

  testWidgets('点按标签回调对应下标，选中态写入语义', (tester) async {
    final handle = tester.ensureSemantics();
    int? picked;
    await _pumpNav(tester, selectedIndex: 1, onSelected: (i) => picked = i);

    await tester.tap(find.text('标签2'));
    expect(picked, 2);
    expect(
      tester.getSemantics(find.bySemanticsLabel('标签1')),
      matchesSemantics(
        label: '标签1',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('两个标签时仍均分整条边栏', (tester) async {
    await _pumpNav(tester, selectedIndex: 0, tabCount: 2, bottomInset: 0);

    expect(tester.getSize(find.byType(MGlassNavBar)), const Size(390, 68));
    final first = tester.getCenter(find.text('标签0'));
    final second = tester.getCenter(find.text('标签1'));
    expect((first.dx + second.dx) / 2, closeTo(195, 0.5));
    expect(tester.getSize(_indicator()), const Size(96, 52));
  });

  testWidgets('圆角方形动作按钮尺寸为 60 且可点按', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMuiTheme(brightness: .light),
        home: Scaffold(
          body: Center(
            child: MGlassActionButton(
              icon: const Icon(LucideIcons.plus),
              tooltip: '新建',
              onPressed: () => tapped = true,
            ),
          ),
        ),
      ),
    );

    expect(
      tester.getSize(find.byType(MGlassActionButton)),
      const Size.square(60),
    );
    await tester.tap(find.byType(MGlassActionButton));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
  });
}
