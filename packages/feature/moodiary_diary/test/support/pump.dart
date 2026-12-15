import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:mui/mui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

final _mui = buildMuiTheme(brightness: Brightness.light);

Future<void> pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

/// [routerConfig] 为 null 时走 `MaterialApp(home: child)`（双 Navigator）；
/// 给 [routerConfig] 则走 `MaterialApp.router`（单 Navigator，与生产一致，
/// 此时 [child] 不参与构建）——模态弹层 useRootNavigator 落在路由的
/// Navigator 上，sheet 内的 `context.push` 才能解析到 GoRouter。
Widget muiTestApp(
  Widget child, {
  List<Override> overrides = const [],
  Locale locale = const Locale('zh'),
  bool wrapScaffold = true,
  Widget? drawer,
  Key? scaffoldKey,
  TransitionBuilder? builder,
  RouterConfig<Object>? routerConfig,
}) {
  const delegates = <LocalizationsDelegate<dynamic>>[
    // 必须用 material_ui 的 GlobalMaterialLocalizations，flutter_localizations 同名类中文下日期选择器会抛错
    ...GlobalMaterialLocalizations.delegates,
    GlobalMuiLocalizations.delegate,
  ];
  return ProviderScope(
    retry: (_, _) => null,
    overrides: overrides,
    child: TranslationProvider(
      child: MuiTheme(
        data: _mui,
        child: routerConfig == null
            ? MaterialApp(
                localizationsDelegates: delegates,
                supportedLocales: AppLocaleUtils.supportedLocales,
                locale: locale,
                builder: builder,
                home: wrapScaffold
                    ? Scaffold(key: scaffoldKey, drawer: drawer, body: child)
                    : child,
              )
            : MaterialApp.router(
                localizationsDelegates: delegates,
                supportedLocales: AppLocaleUtils.supportedLocales,
                locale: locale,
                builder: builder,
                routerConfig: routerConfig,
              ),
      ),
    ),
  );
}
