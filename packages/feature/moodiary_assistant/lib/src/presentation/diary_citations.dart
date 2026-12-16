import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_content/moodiary_content.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_router/moodiary_router.dart';

const double _kRailCardWidth = 148;

class DiaryCitations extends ConsumerStatefulWidget {
  final List<String> ids;
  final bool raised;
  final ValueChanged<String>? onRemove;

  const DiaryCitations({
    super.key,
    required this.ids,
    this.raised = false,
    this.onRemove,
  });

  @override
  ConsumerState<DiaryCitations> createState() => _DiaryCitationsState();
}

class _DiaryCitationsState extends ConsumerState<DiaryCitations> {
  final Map<String, Diary?> _diaries = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DiaryCitations oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 移除的 id 不再缓存：既能重新读取（防止删改后残留旧卡片），也不让 map 只增不减。
    final ids = widget.ids.toSet();
    _diaries.removeWhere((id, _) => !ids.contains(id));
    if (widget.ids.any((id) => !_diaries.containsKey(id))) _load();
  }

  Future<void> _load() async {
    final repo = ref.read(diaryRepositoryProvider);
    final missing = [
      for (final id in widget.ids)
        if (!_diaries.containsKey(id)) id,
    ];
    final found = await Future.wait(missing.map(repo.getDiaryByBusinessId));
    if (!mounted) return;
    setState(() {
      for (final (i, id) in missing.indexed) {
        _diaries[id] = found[i];
      }
    });
  }

  Widget _card(String id, {double? width}) {
    final diary = _diaries[id];
    final state = !_diaries.containsKey(id)
        ? DiaryCitationState.loading
        : diary == null
        ? DiaryCitationState.missing
        : diary.show
        ? DiaryCitationState.ready
        : DiaryCitationState.recycled;
    return DiaryCitationCard(
      state: state,
      time: diary?.time,
      preview: diary == null
          ? ''
          : diarySnippet(diary.contentText, maxChars: 48),
      mood: diary?.mood,
      weatherIcon: diary?.weather?.icon,
      width: width,
      color: widget.raised
          ? context.theme.colors.surfaceContainerHighest
          : null,
      onRemove: widget.onRemove == null ? null : () => widget.onRemove!(id),
      onTap: () => DiaryRoute(diaryId: id).push(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.ids;
    if (ids.isEmpty) return const SizedBox.shrink();
    if (ids.length == 1) return _card(ids.single);

    return SingleChildScrollView(
      scrollDirection: .horizontal,
      clipBehavior: .none,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            for (final (i, id) in ids.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              _card(id, width: _kRailCardWidth),
            ],
          ],
        ),
      ),
    );
  }
}
