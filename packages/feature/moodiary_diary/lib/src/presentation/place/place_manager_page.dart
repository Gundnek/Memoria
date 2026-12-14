import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_router/moodiary_router.dart';

import '../widget/manager_search_field.dart';
import 'place_diaries_sheet.dart';
import 'place_editor.dart';
import 'place_merge_sheet.dart';

class PlaceManagerPage extends ConsumerStatefulWidget {
  const PlaceManagerPage({super.key});

  @override
  ConsumerState<PlaceManagerPage> createState() => _PlaceManagerPageState();
}

class _PlaceManagerPageState extends ConsumerState<PlaceManagerPage> {
  String _query = '';
  final Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(orderedPlacesProvider);
    final footprints = ref.watch(placeFootprintsProvider);
    final l10n = context.l10n;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitSelection();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _selecting
                ? l10n.diary.placeSelectedTitle(count: _selected.length)
                : l10n.diary.placeManagerTitle,
          ),
          actions: [
            // 聚合入口：常用地点管理页直通足迹地图（原回顾网格的足迹入口移到这里）。
            if (!_selecting)
              IconButton(
                tooltip: l10n.diary.mapTitle,
                onPressed: () => const MapRoute().push(context),
                icon: const Icon(LucideIcons.map),
              ),
            if (_selecting) ...[
              TextButton(
                onPressed: _selected.length >= 2 ? _onMerge : null,
                child: Text(l10n.diary.placeMerge),
              ),
              TextButton(
                onPressed: _exitSelection,
                child: Text(l10n.common.cancel),
              ),
            ],
          ],
        ),
        floatingActionButton: (async.value?.isNotEmpty ?? false) && !_selecting
            ? FloatingActionButton(
                heroTag: 'placeManagerFab',
                onPressed: _onAddPlace,
                child: const Icon(LucideIcons.plus),
              )
            : null,
        body: async.buildLoading(
          data: (places) {
            if (places.isEmpty) return _Empty(onAdd: _onAddPlace);
            final loaded = footprints.value;
            // 计数还没到位就整页等待，避免先闪一下「暂无日记」再跳成数字。
            if (loaded == null && !footprints.hasError) return const MLoading();
            final counts = {
              for (final MapEntry(:key, :value)
                  in (loaded ?? const <String, PlaceFootprint>{}).entries)
                key: value.count,
            };
            final q = _query.trim().toLowerCase();
            final filtered = q.isEmpty
                ? places
                : places
                      .where((p) => p.name.toLowerCase().contains(q))
                      .toList();
            if (_selecting) {
              return _buildList(filtered, counts);
            }
            return Column(
              children: [
                ManagerSearchField(
                  hint: context.l10n.diary.placeSearchHint,
                  onChanged: (v) => setState(() => _query = v),
                ),
                Expanded(child: _buildList(filtered, counts)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildList(List<Place> places, Map<String, int> counts) {
    if (places.isEmpty) return const _NoMatch();
    return ListView.builder(
      padding: const .fromLTRB(12, 4, 12, 88),
      itemCount: places.length,
      itemBuilder: (context, index) {
        final p = places[index];
        return _PlaceTile(
          place: p,
          count: counts[p.id] ?? 0,
          selecting: _selecting,
          selected: _selected.contains(p.id),
          onToggle: () => _toggleSelect(p.id),
          onLongPress: () => _enterSelection(p.id),
          onOpen: () => _openPlace(p),
          onEdit: () => _onEditPlace(p),
          onDelete: () => _onDelete(p),
        );
      },
    );
  }

  /// 点卡片：弹出该地点下的日记列表。
  Future<void> _openPlace(Place place) =>
      showPlaceDiariesSheet(context, placeId: place.id);

  Future<void> _onAddPlace() async {
    final saved = await showPlaceEditor(context, ref);
    if (saved == null || !mounted) return;
    toast.success(message: l10n.diary.placeCreated(name: saved.name));
  }

  Future<void> _onEditPlace(Place place) async {
    final saved = await showPlaceEditor(context, ref, existing: place);
    if (saved == null || !mounted) return;
    toast.success(message: l10n.diary.placeSaved);
  }

  Future<void> _onDelete(Place place) async {
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.diary.placeDeleteTitle(name: place.name),
      message: l10n.diary.placeDeleteMessage(name: place.name),
      confirmLabel: l10n.common.delete,
      isDestructive: true,
    );
    if (!confirmed) return;
    final ok = await ref
        .read(placeControllerProvider.notifier)
        .deletePlace(place.id);
    if (!mounted) return;
    if (ok) {
      toast.success(message: l10n.diary.placeDeleted);
    } else {
      toast.error(message: l10n.diary.placeDeleteBlocked);
    }
  }

  void _enterSelection(String id) {
    HapticFeedback.mediumImpact();
    // 隐藏搜索框时清除过滤，避免漏掉候选地点。
    setState(() {
      _query = '';
      _selected.add(id);
    });
  }

  void _toggleSelect(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  void _exitSelection() => setState(_selected.clear);

  Future<void> _onMerge() async {
    final places = ref.read(orderedPlacesProvider).value ?? const <Place>[];
    final selected = [
      for (final p in places)
        if (_selected.contains(p.id)) p,
    ];
    if (selected.length < 2) return;
    final choice = await showPlaceMergeSheet(context, candidates: selected);
    if (choice == null || !mounted) return;
    final controller = ref.read(placeControllerProvider.notifier);
    final record = await controller.mergePlaces(
      keptId: choice.keptId,
      finalName: choice.name,
      removedIds: [
        for (final place in selected)
          if (place.id != choice.keptId) place.id,
      ],
    );
    if (!mounted) return;
    if (record == null) {
      toast.error(message: l10n.diary.placeSaveFailed);
      return;
    }
    _exitSelection();
    MSnackbar.show(
      context,
      message: context.l10n.diary.placeMerged(name: choice.name),
      icon: LucideIcons.mapPinCheck,
      action: MSnackbarAction(
        label: context.l10n.diary.placeUndo,
        onPressed: () async {
          final ok = await controller.undoMerge(record);
          if (ok) {
            toast.success(message: l10n.diary.placeUndone);
          } else {
            toast.error(message: l10n.diary.placeUndoFailed);
          }
        },
      ),
    );
  }
}

class _NoMatch extends StatelessWidget {
  const _NoMatch();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        context.l10n.diary.placeNoMatch,
        style: context.theme.typography.bodyMedium.onSurfaceVariant,
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final VoidCallback onAdd;
  const _Empty({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: .min,
        children: [
          Icon(
            LucideIcons.mapPinned,
            size: 48,
            color: context.theme.colors.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            context.l10n.diary.placeEmpty,
            style: context.theme.typography.titleMedium.onSurface,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(LucideIcons.plus),
            label: Text(context.l10n.diary.placeNew),
          ),
        ],
      ),
    );
  }
}

class _PlaceTile extends StatelessWidget {
  final Place place;
  final int count;
  final bool selecting;
  final bool selected;
  final VoidCallback? onToggle;
  final VoidCallback? onLongPress;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _PlaceTile({
    required this.place,
    required this.count,
    this.selecting = false,
    this.selected = false,
    this.onToggle,
    this.onLongPress,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return MetaTile<String>(
      selected: selected,
      onTap: selecting ? onToggle : onOpen,
      onLongPress: selecting ? null : onLongPress,
      leading: PlaceBadge(place: place),
      title: place.name,
      subtitle: placeCountLabel(context, count),
      entries: [
        MMenuEntry(
          value: 'edit',
          label: context.l10n.diary.edit,
          icon: LucideIcons.squarePen,
        ),
        MMenuEntry(
          value: 'delete',
          label: context.l10n.common.delete,
          icon: LucideIcons.trash2,
          isDestructive: true,
        ),
      ],
      onSelected: (key) => key == 'edit' ? onEdit() : onDelete(),
      trailing: selecting
          ? SizedBox.square(
              dimension: 48,
              child: Center(
                child: SizedBox.square(
                  dimension: 22,
                  child: ExcludeSemantics(
                    child: MSelectMark(selected: selected),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
