import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_content/moodiary_content.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_utils/moodiary_utils.dart';
import 'package:mui/mui.dart';

const int _kPageSize = 50;

const Duration _kDebounce = Duration(milliseconds: 250);

class _NoteItem {
  final String id;
  final String heading;
  final String preview;
  final DateTime time;

  const _NoteItem({
    required this.id,
    required this.heading,
    required this.preview,
    required this.time,
  });
}

/// 导入笔记：半屏多选面板。返回最终选中的完整 id 列表（含初始已选），
/// 取消时返回 null。
Future<List<String>?> showNoteAttachSheet(
  BuildContext context, {
  required List<String> selected,
  int maxSelection = 10,
}) => MSheet.show<List<String>>(
  context,
  builder: (_) =>
      _NoteAttachSheet(initialSelected: selected, maxSelection: maxSelection),
);

class _NoteAttachSheet extends ConsumerStatefulWidget {
  final List<String> initialSelected;
  final int maxSelection;

  const _NoteAttachSheet({
    required this.initialSelected,
    required this.maxSelection,
  });

  @override
  ConsumerState<_NoteAttachSheet> createState() => _NoteAttachSheetState();
}

class _NoteAttachSheetState extends ConsumerState<_NoteAttachSheet> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final Set<String> _selected = {
    ...widget.initialSelected.take(widget.maxSelection),
  };

  Timer? _debounce;
  String _query = '';
  List<_NoteItem> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _error = false;
  int _generation = 0;
  // 已向后端取回的条数（分页 offset）：与去重后的 _items.length 分开记，
  // 否则跨页出现重复 id 时 offset 不前进，会反复拉到同一页。
  int _fetched = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      unawaited(_loadMore());
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(_kDebounce, () {
      if (!mounted) return;
      _query = value.trim();
      unawaited(_reload());
    });
  }

  static String _plain(String marked) =>
      [for (final (text, _) in splitSearchHighlight(marked)) text]
          .join()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  Future<List<_NoteItem>> _fetch(int offset) async {
    final repo = ref.read(diaryRepositoryProvider);
    if (_query.isEmpty) {
      final list = await repo.getDiarySummariesByCategory(
        limit: _kPageSize,
        offset: offset,
      );
      return [
        for (final s in list)
          _NoteItem(
            id: s.id,
            heading: s.heading,
            preview: s.contentPreview.replaceAll(RegExp(r'\s+'), ' ').trim(),
            time: s.time,
          ),
      ];
    }
    final hits = await repo.searchDiaries(
      query: _query,
      sort: .timeDesc,
      limit: _kPageSize,
      offset: offset,
    );
    return [
      for (final h in hits)
        _NoteItem(
          id: h.diary.id,
          heading: TiptapContent.extractLeadHeading(h.diary.content),
          preview: _plain(h.excerpt),
          time: h.diary.time,
        ),
    ];
  }

  Future<void> _reload() async {
    final gen = ++_generation;
    // 换了查询条件，新结果从顶部开始看。
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasMore = true;
      _error = false;
    });
    try {
      final items = await _fetch(0);
      if (!mounted || gen != _generation) return;
      setState(() {
        _items = items;
        _fetched = items.length;
        _loading = false;
        _hasMore = items.length == _kPageSize;
      });
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _items = const [];
        _loading = false;
        _hasMore = false;
        _error = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final gen = _generation;
    setState(() => _loadingMore = true);
    try {
      final more = await _fetch(_fetched);
      if (!mounted || gen != _generation) return;
      setState(() {
        // 分页之间若有新日记插入，按 id 去重，避免同一篇出现两行。
        final known = {for (final item in _items) item.id};
        _items = [..._items, ...more.where((item) => known.add(item.id))];
        _fetched += more.length;
        _loadingMore = false;
        _hasMore = more.length == _kPageSize;
      });
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingMore = false;
        _hasMore = false;
      });
    }
  }

  void _toggle(String id) {
    if (_selected.contains(id)) {
      setState(() => _selected.remove(id));
      return;
    }
    if (_selected.length >= widget.maxSelection) {
      toast.info(
        message: context.l10n.assistant.notePickerLimitReached(
          count: widget.maxSelection,
        ),
      );
      return;
    }
    setState(() => _selected.add(id));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = context.l10n;
    final scheme = theme.colors;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: scheme.secondaryContainer,
                  ),
                  child: Icon(
                    LucideIcons.notebookPen,
                    size: 20,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      Text(
                        l10n.assistant.importNotes,
                        style: theme.typography.titleLarge.emphasized.onSurface,
                      ),
                      Text(
                        l10n.assistant.notePickerSelected(
                          count: _selected.length,
                          max: widget.maxSelection,
                        ),
                        style: theme.typography.bodySmall.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const .symmetric(horizontal: 20),
            child: MField(
              controller: _search,
              hintText: l10n.assistant.notePickerSearchHint,
              textInputAction: .search,
              onChanged: _onQueryChanged,
            ),
          ),
          const SizedBox(height: 8),
          Flexible(child: _buildBody(l10n, theme, scheme)),
          Container(
            padding: const .fromLTRB(20, 12, 20, 16),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.common.cancel),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () =>
                        Navigator.of(context).pop(_selected.toList()),
                    child: Text(
                      l10n.assistant.notePickerDone(count: _selected.length),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(Translations l10n, MuiThemeData theme, ColorScheme scheme) {
    if (_loading) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error) {
      return SizedBox(
        height: 160,
        child: Center(
          child: Column(
            mainAxisSize: .min,
            children: [
              Text(
                l10n.common.loadFailed,
                style: theme.typography.bodyMedium.onSurfaceVariant,
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => unawaited(_reload()),
                child: Text(l10n.common.retry),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return SizedBox(
        height: 160,
        child: Center(
          child: Text(
            _query.isEmpty
                ? l10n.assistant.notePickerEmpty
                : l10n.assistant.notePickerNoMatch,
            style: theme.typography.bodyMedium.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.separated(
      controller: _scroll,
      shrinkWrap: true,
      padding: const .fromLTRB(12, 0, 12, 8),
      itemCount: _items.length + (_loadingMore || !_hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index >= _items.length) {
          return Padding(
            padding: const .symmetric(vertical: 12),
            child: Center(
              child: _loadingMore
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const SizedBox.shrink(),
            ),
          );
        }
        final item = _items[index];
        final picked = _selected.contains(item.id);
        final date = TimeFormat.listDateTime(item.time);
        final title = item.heading.isNotEmpty
            ? item.heading
            : item.preview.isNotEmpty
            ? item.preview
            : date;
        final subtitle = title == date ? null : date;
        return Material(
          color: Colors.transparent,
          child: MInkWell(
            onTap: () => _toggle(item.id),
            child: Padding(
              padding: const .symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    picked ? LucideIcons.circleCheck : LucideIcons.circle,
                    size: 22,
                    color: picked ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      mainAxisSize: .min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: theme.typography.bodyMedium.onSurface,
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
                            style: theme.typography.labelSmall.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
