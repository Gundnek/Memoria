import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

import '../map/map_tile_source.dart';
import '../map/map_tiles.dart';
import '../widget/manager_search_field.dart';
import 'place_diaries_sheet.dart';
import 'place_editor.dart';
import 'place_merge_sheet.dart';

const double _kCardHeight = 280;
const double _kCardInset = 16;
const double _kFitMaxZoom = 13;
const double _kFocusZoom = 14;

typedef _Camera = ({LatLng center, double zoom});

LatLng _latLng(Place p) => LatLng(p.latitude, p.longitude);

CameraFit _fitOf(List<Place> places, EdgeInsets padding) =>
    CameraFit.coordinates(
      coordinates: [for (final p in places) _latLng(p)],
      padding: padding,
      maxZoom: _kFitMaxZoom,
    );

/// 常用地点（地点中枢页）：原「常用地点管理」与「足迹地图」深度聚合为一页。
///
/// 结构 = 悬浮地图卡（保留展开/收起动效）+ 下方全量地点列表（搜索 / 长按多选合并 /
/// 行菜单编辑删除 / FAB 新建）。地图 pin 覆盖全部地点，有日记的带计数角标。
class PlaceManagerPage extends ConsumerStatefulWidget {
  const PlaceManagerPage({super.key});

  @override
  ConsumerState<PlaceManagerPage> createState() => _PlaceManagerPageState();
}

class _PlaceManagerPageState extends ConsumerState<PlaceManagerPage>
    with TickerProviderStateMixin {
  // ===== 列表侧（原常用地点管理） =====
  String _query = '';
  final Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

  // ===== 地图卡（原足迹地图页） =====
  late final _expand = AnimationController(
    vsync: this,
    duration: Durations.medium3,
    reverseDuration: Durations.medium2,
  )..addStatusListener(_onExpandStatus);
  late final _progress = CurvedAnimation(
    parent: _expand,
    curve: Easing.emphasizedDecelerate,
    reverseCurve: Easing.emphasizedDecelerate.flipped,
  );
  late final _camera = AnimationController(vsync: this)
    ..addListener(_tweenCamera);
  final _source = MoodiaryKVs.mapTileSource.getNotifier();

  MapController _map = MapController();
  CameraFit? _initialFit;
  bool _mapReady = false;
  bool _errorShown = false;
  bool _cardMoved = false;
  String? _selectedPlaceId;
  ({_Camera from, _Camera to})? _cameraTween;
  Size? _bodySize;

  static const _programmaticSources = {
    MapEventSource.mapController,
    MapEventSource.fitCamera,
    MapEventSource.nonRotatedSizeChange,
    MapEventSource.interactiveFlagsChanged,
    MapEventSource.custom,
  };

  List<Place> get _places => ref.read(orderedPlacesProvider).value ?? const [];

  Size get _body => _bodySize ?? MediaQuery.sizeOf(context);

  Size get _cardSize =>
      Size(MediaQuery.sizeOf(context).width - _kCardInset * 2, _kCardHeight);

  _Camera get _current => (center: _map.camera.center, zoom: _map.camera.zoom);

  bool get _mapAvailable {
    final source = MapTileSource.of(_source.value);
    final key =
        ref.read(secretKvProvider(MoodiarySecureKVs.tiandituKey)).value ?? '';
    return source != null && (source != .tianditu || key.isNotEmpty);
  }

  @override
  void initState() {
    super.initState();
    _source.addListener(_onSourceChanged);
  }

  @override
  void dispose() {
    _source.removeListener(_onSourceChanged);
    _progress.dispose();
    _expand.dispose();
    _camera.dispose();
    _map.dispose();
    super.dispose();
  }

  // ===== 地图事件与镜头（原足迹地图页迁移） =====

  void _onSourceChanged() {
    setState(() => _errorShown = false);
    _collapseIfUnavailable();
  }

  void _onMapReady() => _mapReady = true;

  void _onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (_errorShown) return;
    _errorShown = true;
    toast.error(message: l10n.diary.mapLoadFailed);
  }

  void _onMapEvent(MapEvent event) {
    if (!_expand.isDismissed || _cardMoved || event is! MapEventMove) return;
    if (_programmaticSources.contains(event.source)) return;
    setState(() => _cardMoved = true);
  }

  void _onExpandStatus(AnimationStatus status) {
    if (status.isDismissed) _cardMoved = false;
    setState(() {});
  }

  void _tweenCamera() {
    final tween = _cameraTween;
    if (tween == null) return;
    final t = Easing.emphasizedDecelerate.transform(_camera.value);
    _map.move(
      LatLng(
        lerpDouble(tween.from.center.latitude, tween.to.center.latitude, t)!,
        lerpDouble(tween.from.center.longitude, tween.to.center.longitude, t)!,
      ),
      lerpDouble(tween.from.zoom, tween.to.zoom, t)!,
    );
  }

  void _animateCamera(_Camera to, Duration duration) {
    if (!_mapReady) return;
    _cameraTween = (from: _current, to: to);
    _camera
      ..duration = duration
      ..forward(from: 0);
  }

  _Camera _fitCamera(EdgeInsets padding, Size size) {
    final camera = _fitOf(
      _places,
      padding,
    ).fit(_map.camera.withNonRotatedSize(size));
    return (center: camera.center, zoom: camera.zoom);
  }

  _Camera _cardOverview() => _fitCamera(const .all(36), _cardSize);

  _Camera _fullOverview() => _fitCamera(
    // 正文坐标系：AppBar 在 body 之外，顶部留出展开态控件的高度。
    .fromLTRB(48, 60, 48, MediaQuery.paddingOf(context).bottom + 56),
    _body,
  );

  void _expandMap() {
    if (!_mapReady || !_expand.isDismissed) return;
    _animateCamera(_fullOverview(), Durations.medium3);
    _expand.forward();
  }

  void _collapse() {
    if (_expand.isDismissed || _expand.status == .reverse) return;
    if (!_mapReady || _places.isEmpty) {
      _expand.value = 0;
      return;
    }
    _animateCamera(_cardOverview(), Durations.medium2);
    _expand.reverse();
  }

  void _collapseIfUnavailable() {
    if (!_mapAvailable) _collapse();
  }

  void _resetCard() {
    _animateCamera(_cardOverview(), Durations.medium3);
    setState(() => _cardMoved = false);
  }

  void _resetMap() {
    final old = _map;
    _map = MapController();
    _mapReady = false;
    _initialFit = null;
    _cameraTween = null;
    _camera.stop();
    _expand.value = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  // ===== 打开地点 =====

  /// 点列表卡片：只弹该地点下的日记列表。
  Future<void> _openPlace(Place place) =>
      showPlaceDiariesSheet(context, placeId: place.id);

  /// 点地图 pin：镜头聚焦 + 高亮 + 弹日记列表。
  Future<void> _onPinTap(Place place) async {
    if (_mapAvailable && !_expand.isAnimating) {
      _animateCamera((
        center: _latLng(place),
        zoom: math.max(_map.camera.zoom, _kFocusZoom),
      ), Durations.medium3);
      if (_expand.isDismissed) setState(() => _cardMoved = true);
    }
    setState(() => _selectedPlaceId = place.id);
    await showPlaceDiariesSheet(context, placeId: place.id);
    if (mounted) setState(() => _selectedPlaceId = null);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(orderedPlacesProvider, (prev, next) {
      final hadPlaces = prev?.value?.isNotEmpty ?? false;
      if (hadPlaces && (next.value?.isEmpty ?? false)) _resetMap();
    });
    ref.listen(secretKvProvider(MoodiarySecureKVs.tiandituKey), (_, _) {
      _errorShown = false;
      _collapseIfUnavailable();
    });
    final placesAsync = ref.watch(orderedPlacesProvider);
    final footprintsAsync = ref.watch(placeFootprintsProvider);
    final keyAsync = ref.watch(secretKvProvider(MoodiarySecureKVs.tiandituKey));
    return PopScope(
      canPop: !_selecting && _expand.isDismissed,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // 优先收起地图卡，其次退出多选，最后才离开页面。
        if (!_expand.isDismissed) {
          _collapse();
        } else {
          _exitSelection();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _selecting
                ? context.l10n.diary.placeSelectedTitle(count: _selected.length)
                : context.l10n.diary.placeManagerTitle,
          ),
          actions: [
            if (_selecting) ...[
              TextButton(
                onPressed: _selected.length >= 2 ? _onMerge : null,
                child: Text(context.l10n.diary.placeMerge),
              ),
              TextButton(
                onPressed: _exitSelection,
                child: Text(context.l10n.common.cancel),
              ),
            ],
          ],
        ),
        body: placesAsync.buildLoading(
          data: (places) {
            if (places.isEmpty) return _Empty(onAdd: _onAddPlace);
            final loaded = footprintsAsync.value;
            // 计数还没到位就整页等待，避免先闪一下「暂无日记」再跳成数字。
            if (loaded == null && !footprintsAsync.hasError) {
              return const MLoading();
            }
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
            final source = MapTileSource.of(_source.value);
            final tiandituKey = keyAsync.value ?? '';
            final hasMap = mapAvailable(source, tiandituKey);
            final cover = switch (source) {
              null => _MapCover(
                message: context.l10n.diary.mapChooseSource,
                actions: [
                  for (final s in MapTileSource.values)
                    FilledButton.tonal(
                      onPressed: () => MoodiaryKVs.mapTileSource.set(s.name),
                      child: Text(s.label),
                    ),
                ],
              ),
              _ when !hasMap && keyAsync.hasValue => _MapCover(
                message: context.l10n.diary.mapTiandituNoKey,
                actions: [
                  FilledButton.tonal(
                    onPressed: () => showMapSourcePicker(context),
                    child: Text(context.l10n.diary.mapSource),
                  ),
                ],
              ),
              _ => null,
            };
            return LayoutBuilder(
              builder: (context, constraints) {
                _bodySize = constraints.biggest;
                return Stack(
                  children: [
                    Column(
                      children: [
                        // 给悬浮地图卡留位（卡顶距 4，卡高 280）。
                        const SizedBox(height: 4 + _kCardHeight),
                        if (!_selecting)
                          ManagerSearchField(
                            hint: context.l10n.diary.placeSearchHint,
                            onChanged: (v) => setState(() => _query = v),
                          ),
                        Expanded(child: _buildList(filtered, counts)),
                      ],
                    ),
                    _buildMapLayer(
                      context,
                      places,
                      counts,
                      source: hasMap ? source : null,
                      tiandituKey: tiandituKey,
                      cover: cover,
                      bodySize: constraints.biggest,
                    ),
                  ],
                );
              },
            );
          },
        ),
        floatingActionButton:
            (placesAsync.value?.isNotEmpty ?? false) &&
                !_selecting &&
                _expand.isDismissed
            ? FloatingActionButton(
                heroTag: 'placeManagerFab',
                onPressed: _onAddPlace,
                child: const Icon(LucideIcons.plus),
              )
            : null,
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

  // ===== 地图层（原足迹地图页迁移，坐标系改为 AppBar 之下的 body） =====

  Widget _buildMapLayer(
    BuildContext context,
    List<Place> places,
    Map<String, int> counts, {
    required MapTileSource? source,
    required String tiandituKey,
    required Widget? cover,
    required Size bodySize,
  }) {
    final theme = context.theme;
    final insets = MediaQuery.paddingOf(context);
    final interactive = !_expand.isAnimating && !_selecting;
    final map = AnnotatedRegion(
      value: systemOverlayStyleOf(Brightness.light),
      child: FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCameraFit: _initialFit ??= _fitOf(places, const .all(36)),
          minZoom: 3,
          maxZoom: 18,
          backgroundColor: theme.colors.surfaceContainer,
          interactionOptions: InteractionOptions(
            flags: interactive
                ? InteractiveFlag.all & ~InteractiveFlag.rotate
                : InteractiveFlag.none,
          ),
          onMapReady: _onMapReady,
          onMapEvent: _onMapEvent,
        ),
        children: [
          if (source != null)
            ...mapTileLayers(
              source,
              tiandituKey: tiandituKey,
              retina: MediaQuery.devicePixelRatioOf(context) > 1,
              onError: _onTileError,
            ),
          MarkerLayer(
            markers: [
              for (final p in places)
                Marker(
                  point: _latLng(p),
                  width: 52,
                  height: 52,
                  child: _FootprintPin(
                    count: counts[p.id] ?? 0,
                    color: placeIconColor(context, p.icon),
                    selected: p.id == _selectedPlaceId,
                    onTap: interactive ? () => _onPinTap(p) : null,
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return AnimatedBuilder(
      animation: _progress,
      child: map,
      builder: (context, map) {
        final t = _progress.value;
        final card = const Offset(_kCardInset, 4) & _cardSize;
        return Positioned.fromRect(
          rect: Rect.lerp(card, Offset.zero & bodySize, t)!,
          child: ClipRRect(
            borderRadius: .circular(lerpDouble(theme.radii.lg, 0, t)!),
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(ignoring: !interactive, child: map),
                ),
                if (cover != null) Positioned.fill(child: cover),
                if (source != null) ...[
                  Positioned(
                    left: 8,
                    bottom: 8 + insets.bottom * t,
                    child: MapAttribution(source: source),
                  ),
                  if (t < 1)
                    _CardControls(
                      opacity: 1 - const Interval(0, 0.3).transform(t),
                      moved: _cardMoved,
                      onReset: _resetCard,
                      onExpand: _expandMap,
                    ),
                ],
                if (t > 0)
                  _ExpandedControls(
                    opacity: const Interval(0.55, 1).transform(t),
                    enabled: _expand.isCompleted,
                    onFitAll: () =>
                        _animateCamera(_fullOverview(), Durations.medium3),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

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

class _CardControls extends StatelessWidget {
  final double opacity;
  final bool moved;
  final VoidCallback onReset;
  final VoidCallback onExpand;

  const _CardControls({
    required this.opacity,
    required this.moved,
    required this.onReset,
    required this.onExpand,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n.diary;
    return Positioned(
      top: 10,
      right: 10,
      child: Opacity(
        opacity: opacity,
        child: Row(
          mainAxisSize: .min,
          children: [
            AnimatedSwitcher(
              duration: Durations.short4,
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: animation,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: moved
                  ? Padding(
                      padding: const .only(right: 8),
                      child: MCircleButton(
                        tone: .overlay,
                        elevated: true,
                        size: 36,
                        tooltip: l10n.mapFitAll,
                        icon: const Icon(LucideIcons.scan),
                        onPressed: onReset,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            MCircleButton(
              tone: .overlay,
              elevated: true,
              size: 36,
              tooltip: l10n.mapExpand,
              icon: const Icon(LucideIcons.maximize2),
              onPressed: onExpand,
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpandedControls extends StatelessWidget {
  final double opacity;
  final bool enabled;
  final VoidCallback onFitAll;

  const _ExpandedControls({
    required this.opacity,
    required this.enabled,
    required this.onFitAll,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n.diary;
    // 返回交给常驻 AppBar（PopScope 先收图再退页），这里只留地图操作。
    return Positioned(
      top: 8,
      left: 16,
      right: 16,
      child: IgnorePointer(
        ignoring: !enabled,
        child: Opacity(
          opacity: opacity,
          child: Row(
            children: [
              const Spacer(),
              MCircleButtonGroup(
                items: [
                  MCircleButtonItem(
                    icon: const Icon(LucideIcons.scan),
                    tooltip: l10n.mapFitAll,
                    onPressed: onFitAll,
                  ),
                  MCircleButtonItem(
                    icon: const Icon(LucideIcons.layers),
                    tooltip: l10n.mapSource,
                    onPressed: () => showMapSourcePicker(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FootprintPin extends StatelessWidget {
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;

  const _FootprintPin({
    required this.count,
    required this.color,
    required this.selected,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // 0 篇日记的地点也上图：收成小圆点，不带数字。
    final single = count <= 1 && !selected;
    final size = selected ? 38.0 : (single ? 14.0 : (count < 10 ? 26.0 : 30.0));
    return GestureDetector(
      behavior: .opaque,
      onTap: onTap,
      child: Center(
        child: AnimatedContainer(
          duration: Durations.short4,
          curve: Easing.emphasizedDecelerate,
          padding: .all(selected ? 7 : 0),
          decoration: BoxDecoration(
            shape: .circle,
            color: color.withValues(alpha: selected ? 0.24 : 0),
          ),
          child: AnimatedContainer(
            duration: Durations.short4,
            curve: Easing.emphasizedDecelerate,
            width: size,
            height: size,
            alignment: .center,
            decoration: BoxDecoration(
              color: color,
              shape: .circle,
              border: .all(color: theme.onMedia, width: selected ? 3 : 2),
              boxShadow: theme.elevations.high,
            ),
            child: single || count == 0
                ? null
                : Text(
                    count > 99 ? '99+' : '$count',
                    maxLines: 1,
                    style: theme.typography.labelSmall.emphasized.onMedia
                        .copyWith(fontFeatures: const [.tabularFigures()]),
                  ),
          ),
        ),
      ),
    );
  }
}

class _MapCover extends StatelessWidget {
  final String message;
  final List<Widget> actions;

  const _MapCover({required this.message, required this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ColoredBox(
      color: theme.colors.surfaceContainer,
      child: Column(
        mainAxisAlignment: .center,
        children: [
          Icon(LucideIcons.map, size: 32, color: theme.colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(message, style: theme.typography.titleSmall.onSurface),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: .center,
            children: actions,
          ),
        ],
      ),
    );
  }
}
