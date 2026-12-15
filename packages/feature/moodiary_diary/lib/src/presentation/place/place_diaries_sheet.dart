import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_utils/moodiary_utils.dart';

import '../controllers/dashboard_controller.dart';
import '../widget/diary_entry_tile.dart';
import 'place_editor.dart';

Future<void> showPlaceDiariesSheet(
  BuildContext context, {
  required String placeId,
}) async {
  await MSheet.show<void>(
    context,
    builder: (_) => PlaceDiariesSheet(placeId: placeId),
  );
}

String _range(DateTime first, DateTime last) {
  final a = TimeFormat.yearMonth(first);
  final b = TimeFormat.yearMonth(last);
  return a == b ? a : '$a – $b';
}

/// 某个地点下的日记列表，地图页与地点管理页共用。
class PlaceDiariesSheet extends ConsumerStatefulWidget {
  const PlaceDiariesSheet({super.key, required this.placeId});

  final String placeId;

  @override
  ConsumerState<PlaceDiariesSheet> createState() => _PlaceDiariesSheetState();
}

class _PlaceDiariesSheetState extends ConsumerState<PlaceDiariesSheet> {
  late Future<List<Diary>> _diaries = _load();

  Future<List<Diary>> _load() =>
      ref.read(diaryRepositoryProvider).getDiariesAtPlace(widget.placeId);

  @override
  Widget build(BuildContext context) {
    // 地点被删除后收起弹层。
    ref.listen(placeControllerProvider, (_, next) {
      if (next is! AsyncData<List<Place>>) return;
      if (next.value.any((p) => p.id == widget.placeId)) return;
      if (ModalRoute.of(context) case final route?) {
        Navigator.of(context).removeRoute(route);
      }
    });
    ref.listen(placeFootprintsProvider, (_, next) {
      if (next is! AsyncData<Map<String, PlaceFootprint>>) return;
      setState(() => _diaries = _load());
    });
    final place = ref
        .watch(placeControllerProvider)
        .value
        ?.firstWhereOrNull((p) => p.id == widget.placeId);
    if (place == null) return const SizedBox.shrink();
    final stat = ref.watch(placeFootprintsProvider).value?[widget.placeId];
    final theme = context.theme;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                PlaceBadge(place: place, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        place.name,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: theme.typography.titleLarge.emphasized.onSurface,
                      ),
                      Text(
                        stat == null
                            ? context.l10n.diary.placeNoDiary
                            : '${context.l10n.diary.timelineMonthCount(count: stat.count)} · ${_range(stat.first, stat.last)}',
                        style: theme.typography.labelMedium.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: FutureBuilder<List<Diary>>(
              future: _diaries,
              builder: (context, snapshot) {
                final list = snapshot.data;
                if (list == null) {
                  return const SizedBox(
                    height: 120,
                    child: Center(child: MLoading()),
                  );
                }
                return ListView.builder(
                  shrinkWrap: true,
                  padding: const .fromLTRB(16, 0, 16, 16),
                  itemCount: list.length,
                  itemBuilder: (context, i) => DiaryEntryTile(
                    entry: DiaryEntry.fromDiary(list[i]),
                    showDate: true,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
