import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_assistant/moodiary_assistant.dart'
    show AssistantSessionListPage;
import 'package:moodiary_diary/moodiary_diary.dart'
    show
        CategoryDrawer,
        diarySelectionActiveProvider,
        homeDiaryFilterProvider,
        homeTabProvider;
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_mobile/app/home/diary_home_page.dart'
    show DiaryHomePage;
import 'package:moodiary_mobile/app/me/me_page.dart' show MePage;
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

import 'draggable_shell_action.dart';
import 'mood_upgrade_notice.dart';

enum _ShellTab { diary, assistant, me }

MGlassNavDestination _navDestination(BuildContext context, _ShellTab tab) {
  final l10n = context.l10n;
  return switch (tab) {
    .diary => MGlassNavDestination(
      icon: const Icon(LucideIcons.bookText),
      label: l10n.app.homeNavigatorDiary,
    ),
    .assistant => MGlassNavDestination(
      icon: const Icon(LucideIcons.astroid),
      label: l10n.app.homeNavigatorAssistant,
    ),
    .me => MGlassNavDestination(
      icon: const Icon(LucideIcons.circleUser),
      label: l10n.app.homeNavigatorMe,
    ),
  };
}

class MobileRootShell extends ConsumerStatefulWidget {
  const MobileRootShell({super.key});

  @override
  ConsumerState<MobileRootShell> createState() => _MobileRootShellState();
}

class _MobileRootShellState extends ConsumerState<MobileRootShell> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showPendingMoodNotice(context);
    });
  }

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  late final List<Widget> _pages = [
    DiaryHomePage(
      isActiveTab: () => _currentTab == .diary,
      onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
    ),
    const AssistantSessionListPage(),
    const MePage(),
  ];

  _ShellTab get _currentTab => _resolveTab(
    ref.read(homeTabProvider),
    ref.read(kvValueProvider(MoodiaryKVs.assistantEnabled)),
  );

  /// 助手被禁用时，停在助手 tab 也按日记 tab 渲染，不改 provider 状态。
  static _ShellTab _resolveTab(int index, bool assistantEnabled) {
    final tab = _ShellTab.values[index];
    return !assistantEnabled && tab == .assistant ? .diary : tab;
  }

  Future<void> _newDiary() async {
    final categoryId = _currentTab == .diary
        ? ref.read(homeDiaryFilterProvider).categoryId
        : null;
    await NewDiaryRoute(categoryId: categoryId).push(context);
  }

  Widget? _shellAction(BuildContext context, _ShellTab tab) {
    final l10n = context.l10n;
    return switch (tab) {
      .diary => DraggableShellAction(
        key: const ValueKey('shell-action-diary'),
        positionKey: MoodiaryKVs.homeActionPosition,
        icon: const Icon(LucideIcons.pencilLine),
        tooltip: l10n.app.homePageAddDiaryButton,
        onPressed: _newDiary,
      ),
      .assistant => DraggableShellAction(
        key: const ValueKey('shell-action-assistant'),
        positionKey: MoodiaryKVs.assistantActionPosition,
        icon: const Icon(LucideIcons.messageCirclePlus),
        tooltip: l10n.assistant.newChat,
        onPressed: () => const AssistantConversationRoute().push(context),
      ),
      .me => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final selecting = ref.watch(diarySelectionActiveProvider);
    final enabled = ref.watch(kvValueProvider(MoodiaryKVs.assistantEnabled));
    final tab = _resolveTab(ref.watch(homeTabProvider), enabled);
    final tabs = enabled
        ? _ShellTab.values
        : const [_ShellTab.diary, _ShellTab.me];
    final drawerUsable = tab == .diary && !selecting;
    return Scaffold(
      key: _scaffoldKey,
      resizeToAvoidBottomInset: tab == .assistant,
      extendBody: true,
      drawer: drawerUsable ? const CategoryDrawer() : null,
      drawerEnableOpenDragGesture: drawerUsable,
      // 首页是根路由，侧边栏的 local history 展开不会触发框架上报 canHandlePop；
      // manifest 开了 enableOnBackInvokedCallback，无人接管返回时系统会直接把
      // Activity 退到后台。展开期间显式接管返回，收起后归还给系统。
      onDrawerChanged: (isOpen) =>
          SystemNavigator.setFrameworkHandlesBack(isOpen),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MLazyIndexedStack(index: tab.index, children: _pages),
          ?_shellAction(context, tab),
        ],
      ),
      bottomNavigationBar: MGlassNavBar(
        selectedIndex: tabs.indexOf(tab),
        onDestinationSelected: (index) =>
            ref.read(homeTabProvider.notifier).select(tabs[index].index),
        destinations: [for (final tab in tabs) _navDestination(context, tab)],
      ),
    );
  }
}
