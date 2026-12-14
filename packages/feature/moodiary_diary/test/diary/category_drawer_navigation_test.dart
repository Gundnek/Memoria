import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_diary/moodiary_diary.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:mui/mui.dart';

import '../support/pump.dart';

void main() {
  testWidgets('drawer entries open their routes with the drawer still open', (
    tester,
  ) async {
    final key = GlobalKey<ScaffoldState>();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(key: key, drawer: const CategoryDrawer()),
        ),
        for (final route in const [CategoryManagerRoute(), TagManagerRoute()])
          GoRoute(
            path: route.location,
            builder: (_, _) => Text(route.location),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      muiTestApp(
        Router.withConfig(config: router),
        overrides: [
          orderedCategoriesProvider.overrideWithValue(const .data([])),
          categoryDiaryCountsProvider.overrideWithValue(
            const .data((byCategory: <String, int>{}, total: 9)),
          ),
          tagCatalogProvider.overrideWithValue(
            .data((
              byId: <String, Tag>{},
              usage: [
                for (var index = 0; index < 9; index++)
                  (name: 'Tag $index', count: 1, lastUsed: null),
              ],
            )),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    for (final (entry, route) in [
      (find.byTooltip('管理分类'), const CategoryManagerRoute()),
      (find.byTooltip('管理标签'), const TagManagerRoute()),
    ]) {
      key.currentState!.openDrawer();
      await tester.pumpAndSettle();
      expect(find.byIcon(LucideIcons.settings), findsNothing);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text(route.location), findsOneWidget);
      // 侧边栏不收起，直接压在面板路由下面
      expect(key.currentState!.isDrawerOpen, isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(key.currentState!.isDrawerOpen, isTrue);
    }
  });

  testWidgets('back from the manager leaves the drawer open', (tester) async {
    final key = GlobalKey<ScaffoldState>();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(key: key, drawer: const CategoryDrawer()),
        ),
        for (final route in const [CategoryManagerRoute(), TagManagerRoute()])
          GoRoute(
            path: route.location,
            builder: (_, _) => Text(route.location),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      muiTestApp(
        Router.withConfig(config: router),
        overrides: [
          orderedCategoriesProvider.overrideWithValue(const .data([])),
          categoryDiaryCountsProvider.overrideWithValue(
            const .data((byCategory: <String, int>{}, total: 9)),
          ),
          tagCatalogProvider.overrideWithValue(
            .data((
              byId: <String, Tag>{},
              usage: [
                for (var index = 0; index < 9; index++)
                  (name: 'Tag $index', count: 1, lastUsed: null),
              ],
            )),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    for (final (entry, route) in [
      (find.byTooltip('管理分类'), const CategoryManagerRoute()),
      (find.byTooltip('管理标签'), const TagManagerRoute()),
    ]) {
      key.currentState!.openDrawer();
      await tester.pumpAndSettle();
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      // 面板压在侧边栏上面，侧边栏全程保持展开
      expect(key.currentState!.isDrawerOpen, isTrue);

      // 返回：不用再展开一次，落地就是已经打开侧边栏的首页
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text(route.location), findsNothing);
      expect(key.currentState!.isDrawerOpen, isTrue);
    }
  });
}
