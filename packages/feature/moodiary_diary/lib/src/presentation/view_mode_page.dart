import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

/// 首页视图模式页：模式 / 排序 / 卡片字段。
///
/// 原先是一个底部弹窗（改完点确定才落盘），现改为设置页风格：改动即生效。
class ViewModePage extends ConsumerStatefulWidget {
  const ViewModePage({super.key});

  static bool get _showModes => ViewModeType.values.length > 1;

  @override
  ConsumerState<ViewModePage> createState() => _ViewModePageState();
}

class _ViewModePageState extends ConsumerState<ViewModePage> {
  /// 卡片字段与文案一一对应：加字段只改这一处，不会再出现「兜底成图片缩略图」的错标。
  static final _fieldLabels =
      <MoodiaryKVs<bool>, String Function(Translations)>{
        MoodiaryKVs.homeCardMood: (l10n) => l10n.diary.cardFieldMood,
        MoodiaryKVs.homeCardWeather: (l10n) => l10n.diary.cardFieldWeather,
        MoodiaryKVs.homeCardPlace: (l10n) => l10n.diary.cardFieldPlace,
        MoodiaryKVs.homeCardCategory: (l10n) => l10n.diary.cardFieldCategory,
        MoodiaryKVs.homeCardTag: (l10n) => l10n.diary.cardFieldTag,
        MoodiaryKVs.homeCardSyncBadge: (l10n) => l10n.diary.cardFieldSyncBadge,
        MoodiaryKVs.homeCardImage: (l10n) => l10n.diary.cardFieldImage,
      };

  static const List<DiarySort> _timelineSorts = [.timeDesc, .timeAsc];

  List<DiarySort> _availableSorts(int mode) =>
      ViewModeType.getType(mode) == .timeline
      ? _timelineSorts
      : DiarySort.values;

  @override
  void initState() {
    super.initState();
    // 归一旧组合：存的排序在当前模式下不存在时退到「最新在前」并落盘
    final mode = MoodiaryKVs.homeViewMode.get() ?? ViewModeType.timeline.number;
    final sort = MoodiaryKVs.homeSortMode.get() ?? DiarySort.timeDesc.number;
    if (!_availableSorts(mode).any((s) => s.number == sort)) {
      MoodiaryKVs.homeSortMode.set(DiarySort.timeDesc.number);
    }
  }

  String _modeLabel(BuildContext context, ViewModeType type) => switch (type) {
    .timeline => context.l10n.diary.viewModeTimeline,
    .feed => context.l10n.diary.viewModeFeed,
  };

  String _sortLabel(BuildContext context, DiarySort sort) => switch (sort) {
    .timeDesc => context.l10n.diary.sortNewestFirst,
    .timeAsc => context.l10n.diary.sortOldestFirst,
    .lastModifiedDesc => context.l10n.diary.sortModifiedFirst,
  };

  IconData _sortIcon(DiarySort sort) => switch (sort) {
    .timeDesc => LucideIcons.arrowDown,
    .timeAsc => LucideIcons.arrowUp,
    .lastModifiedDesc => LucideIcons.calendarClock,
  };

  void _pickMode(ViewModeType type) {
    MoodiaryKVs.homeViewMode.set(type.number);
    // 切模式后排序可能失效，同步归一
    final sort = MoodiaryKVs.homeSortMode.get() ?? DiarySort.timeDesc.number;
    if (!_availableSorts(type.number).any((s) => s.number == sort)) {
      MoodiaryKVs.homeSortMode.set(DiarySort.timeDesc.number);
    }
  }

  Widget _choiceTile({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    final colors = context.theme.colors;
    return SettingListTile(
      title: label,
      leading: icon == null ? null : Icon(icon, color: colors.onSurfaceVariant),
      trailing: selected
          ? Icon(LucideIcons.check, color: colors.primary)
          : null,
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final showModes = ViewModePage._showModes;
    final mode = ref.watch(kvValueProvider(MoodiaryKVs.homeViewMode));
    final sort = ref.watch(kvValueProvider(MoodiaryKVs.homeSortMode));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          showModes ? l10n.diary.pageViewModeButton : l10n.diary.sortTitle,
        ),
      ),
      body: Padding(
        padding: const .symmetric(horizontal: 8.0),
        child: CustomScrollView(
          slivers: [
            if (showModes)
              MSliverSettingGroup(
                children: [
                  for (final type in ViewModeType.values)
                    _choiceTile(
                      label: _modeLabel(context, type),
                      selected: ViewModeType.getType(mode) == type,
                      onTap: () => _pickMode(type),
                    ),
                ],
              ),
            MSliverSettingGroup(
              title: l10n.diary.sortTitle,
              children: [
                for (final item in _availableSorts(mode))
                  _choiceTile(
                    label: _sortLabel(context, item),
                    icon: _sortIcon(item),
                    selected: sort == item.number,
                    onTap: () => MoodiaryKVs.homeSortMode.set(item.number),
                  ),
              ],
            ),
            MSliverSettingGroup(
              title: l10n.diary.cardFieldsTitle,
              children: [
                for (final key in _fieldLabels.keys)
                  SettingSwitchListTile(
                    title: _fieldLabels[key]!(l10n),
                    value: ref.watch(kvValueProvider(key)),
                    onChanged: (v) => key.set(v),
                  ),
              ],
            ),
            SliverToBoxAdapter(child: SizedBox(height: context.safeBottom)),
          ],
        ),
      ),
    );
  }
}
