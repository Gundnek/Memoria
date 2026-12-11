import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

class ViewModeSheet extends StatefulWidget {
  const ViewModeSheet({super.key});

  static Future<void> show(BuildContext context) {
    return MSheet.show<void>(context, builder: (_) => const ViewModeSheet());
  }

  static bool get _showModes => ViewModeType.values.length > 1;

  @override
  State<ViewModeSheet> createState() => _ViewModeSheetState();
}

class _ViewModeSheetState extends State<ViewModeSheet> {
  late int _mode =
      MoodiaryKVs.homeViewMode.get() ?? ViewModeType.timeline.number;
  late int _sort = MoodiaryKVs.homeSortMode.get() ?? DiarySort.timeDesc.number;
  late final _fields = <MoodiaryKVs<bool>, bool>{
    MoodiaryKVs.homeCardMood: MoodiaryKVs.homeCardMood.get() ?? true,
    MoodiaryKVs.homeCardWeather: MoodiaryKVs.homeCardWeather.get() ?? true,
    MoodiaryKVs.homeCardPlace: MoodiaryKVs.homeCardPlace.get() ?? true,
    MoodiaryKVs.homeCardCategory: MoodiaryKVs.homeCardCategory.get() ?? true,
    MoodiaryKVs.homeCardTag: MoodiaryKVs.homeCardTag.get() ?? true,
    MoodiaryKVs.homeCardSyncBadge:
        MoodiaryKVs.homeCardSyncBadge.get() ?? true,
    MoodiaryKVs.homeCardImage: MoodiaryKVs.homeCardImage.get() ?? true,
  };

  static const List<DiarySort> _timelineSorts = [.timeDesc, .timeAsc];

  List<DiarySort> get _availableSorts =>
      ViewModeType.getType(_mode) == .timeline
      ? _timelineSorts
      : DiarySort.values;

  String _label(BuildContext context, ViewModeType type) => switch (type) {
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

  void _coerceSort() {
    if (!_availableSorts.any((sort) => sort.number == _sort)) {
      _sort = DiarySort.timeDesc.number;
    }
  }

  @override
  void initState() {
    super.initState();
    _coerceSort();
  }

  void _pickMode(ViewModeType type) {
    setState(() {
      _mode = type.number;
      _coerceSort();
    });
  }

  void _apply() {
    MoodiaryKVs.homeViewMode.set(_mode);
    MoodiaryKVs.homeSortMode.set(_sort);
    for (final entry in _fields.entries) {
      entry.key.set(entry.value);
    }
    if (mounted) Navigator.of(context).pop();
  }

  String _fieldLabel(BuildContext context, MoodiaryKVs<bool> key) =>
      switch (key) {
        MoodiaryKVs.homeCardMood => context.l10n.diary.cardFieldMood,
        MoodiaryKVs.homeCardWeather => context.l10n.diary.cardFieldWeather,
        MoodiaryKVs.homeCardPlace => context.l10n.diary.cardFieldPlace,
        MoodiaryKVs.homeCardCategory => context.l10n.diary.cardFieldCategory,
        MoodiaryKVs.homeCardTag => context.l10n.diary.cardFieldTag,
        MoodiaryKVs.homeCardSyncBadge => context.l10n.diary.cardFieldSyncBadge,
        _ => context.l10n.diary.cardFieldImage,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final showModes = ViewModeSheet._showModes;
    return MSheetScaffold<void>(
      title: showModes ? l10n.diary.pageViewModeButton : l10n.diary.sortTitle,
      icon: LucideIcons.arrowDownUp,
      actions: [
        MAction(label: l10n.common.cancel),
        MAction(label: l10n.common.ok, isPrimary: true, onPressed: _apply),
      ],
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          if (showModes) ...[
            SegmentedButton<ViewModeType>(
              showSelectedIcon: false,
              selected: {.getType(_mode)},
              segments: [
                for (final type in ViewModeType.values)
                  ButtonSegment(
                    value: type,
                    label: Text(_label(context, type)),
                  ),
              ],
              onSelectionChanged: (value) => _pickMode(value.first),
            ),
            const SizedBox(height: 20),
            MFormSection(l10n.diary.sortTitle),
            const SizedBox(height: 10),
          ],
          for (final sort in _availableSorts)
            MSheetOptionTile<int>(
              option: MSheetOption(
                value: sort.number,
                label: _sortLabel(context, sort),
                icon: _sortIcon(sort),
              ),
              selected: _sort == sort.number,
              onTap: () => setState(() => _sort = sort.number),
            ),
          const SizedBox(height: 20),
          MFormSection(l10n.diary.cardFieldsTitle),
          const SizedBox(height: 4),
          for (final key in _fields.keys)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                _fieldLabel(context, key),
                style: context.theme.typography.bodyMedium.onSurface,
              ),
              value: _fields[key] ?? true,
              onChanged: (value) => setState(() => _fields[key] = value),
            ),
        ],
      ),
    );
  }
}
