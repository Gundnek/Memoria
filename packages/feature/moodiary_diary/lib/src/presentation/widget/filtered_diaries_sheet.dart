import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_utils/moodiary_utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart'
    show ProviderListenable;

import '../controllers/dashboard_controller.dart';
import 'diary_entry_tile.dart';

/// 点分类管理里的分类：弹出该分类下的日记列表。
Future<void> showCategoryDiariesSheet(
  BuildContext context, {
  required Category category,
}) async {
  final color = categoryColorOf(colorValue: category.color, id: category.id);
  await MSheet.show<void>(
    context,
    builder: (_) => _FilteredDiariesSheet(
      title: category.categoryName,
      badge: MetaBadge(
        icon: LucideIcons.folder,
        background: color,
        foreground: onCategoryColor(color),
        size: 40,
      ),
      load: (ref) => ref
          .read(diaryRepositoryProvider)
          .getDiaryByCategory(categoryId: category.id),
      reloadListenable: categoryDiaryCountsProvider,
    ),
  );
}

/// 点标签管理里的标签：弹出该标签下的日记列表。
Future<void> showTagDiariesSheet(
  BuildContext context, {
  required String tagName,
}) async {
  await MSheet.show<void>(
    context,
    builder: (_) => _FilteredDiariesSheet(
      title: tagName,
      badge: MetaBadge(
        icon: LucideIcons.hash,
        background: context.theme.colors.secondaryContainer,
        foreground: context.theme.colors.onSecondaryContainer,
        size: 40,
      ),
      load: (ref) => ref
          .read(diaryRepositoryProvider)
          .getDiaryByCategory(tagName: tagName),
      reloadListenable: tagCatalogProvider,
    ),
  );
}

String _range(DateTime first, DateTime last) {
  final a = TimeFormat.yearMonth(first);
  final b = TimeFormat.yearMonth(last);
  return a == b ? a : '$a – $b';
}

/// 分类 / 标签下的日记列表弹窗，两者的点击交互与地点弹窗（PlaceDiariesSheet）一致。
class _FilteredDiariesSheet extends ConsumerStatefulWidget {
  const _FilteredDiariesSheet({
    required this.title,
    required this.badge,
    required this.load,
    required this.reloadListenable,
  });

  final String title;
  final Widget badge;
  final Future<List<Diary>> Function(WidgetRef ref) load;
  final ProviderListenable<Object?> reloadListenable;

  @override
  ConsumerState<_FilteredDiariesSheet> createState() =>
      _FilteredDiariesSheetState();
}

class _FilteredDiariesSheetState extends ConsumerState<_FilteredDiariesSheet> {
  late Future<List<Diary>> _diaries = widget.load(ref);

  @override
  Widget build(BuildContext context) {
    // 日记增删后（含从弹窗进详情删除）刷新列表。
    ref.listen(widget.reloadListenable, (_, _) {
      setState(() => _diaries = widget.load(ref));
    });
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
                widget.badge,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: theme.typography.titleLarge.emphasized.onSurface,
                      ),
                      FutureBuilder<List<Diary>>(
                        future: _diaries,
                        builder: (context, snapshot) {
                          final list = snapshot.data;
                          if (list == null) return const SizedBox.shrink();
                          return Text(
                            list.isEmpty
                                ? context.l10n.diary.categoryNoDiary
                                : '${context.l10n.diary.timelineMonthCount(count: list.length)} · ${_range(list.last.time, list.first.time)}',
                            style:
                                theme.typography.labelMedium.onSurfaceVariant,
                          );
                        },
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
