import 'dart:math' as math;

import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_diary/src/application/diary_stamp.dart';
import 'package:moodiary_diary/src/presentation/widget/diary_card_parts.dart';
import 'package:moodiary_diary/src/presentation/widget/diary_tile_frame.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_utils/moodiary_utils.dart';

const double _kGridCellMaxHeight = 88.0;

class DiaryFeedTile extends StatelessWidget {
  final DiarySummary diary;
  final DiarySort sort;
  final Place? place;
  final Category? category;
  final DiaryCardSyncState syncState;
  final CardFields fields;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selecting;
  final bool selected;

  const DiaryFeedTile({
    super.key,
    required this.diary,
    required this.fields,
    this.sort = .timeDesc,
    this.place,
    this.category,
    this.syncState = .none,
    this.onTap,
    this.onLongPress,
    this.selecting = false,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    // 图片开关关掉时整块媒体区不渲染，预览行数随之按纯文本算
    final media = fields.image ? diary.visualMedia : const <DiaryVisualMedia>[];
    final hasMedia = media.isNotEmpty;
    final hasText = diary.heading.isNotEmpty || diary.contentPreview.isNotEmpty;
    final pending = syncState == .syncing;

    final preview = hasText
        ? DiaryPreviewText(
            heading: diary.heading,
            body: diary.contentPreview,
            maxLines: hasMedia ? 4 : 5,
          )
        : null;
    // 有文字时选中标记压在首行文字上，纯图卡才压在媒体区上
    final markOnMedia = hasMedia && !hasText;

    final rows = <Widget>[
      ?preview,
      if (hasMedia)
        _FeedMedia(
          media: media,
          moreCount: diary.moreVisualCount,
          pending: pending,
        ),
      DiaryCardMeta(
        diary: diary,
        stamp: TimeFormat.compactDateTime(diaryStampOf(diary, sort)),
        place: place,
        category: category,
        syncState: syncState,
        fields: fields,
      ),
    ];
    if (selecting && !markOnMedia) {
      rows[0] = Padding(padding: const .only(right: 26), child: rows[0]);
    }

    return DiaryTileFrame(
      selecting: selecting,
      selected: selected,
      onTap: onTap,
      onLongPress: onLongPress,
      card: true,
      borderRadius: AppBorderRadius.largeBorderRadius,
      margin: const .symmetric(horizontal: 13),
      padding: const .symmetric(horizontal: 13, vertical: 12),
      markInset: markOnMedia ? 17 : 12,
      child: Column(crossAxisAlignment: .start, spacing: 6, children: rows),
    );
  }
}

class _FeedMedia extends StatelessWidget {
  final List<DiaryVisualMedia> media;
  final int moreCount;
  final bool pending;

  const _FeedMedia({
    required this.media,
    required this.moreCount,
    required this.pending,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      if (width <= 0) return const SizedBox.shrink();
      // 单张、两张、纯图卡与三张一致：固定三列紧凑格子，不再铺满或挂右侧
      const gap = 4.0;
      final colWidth = (width - gap * 2) / 3;
      if (colWidth <= 0) return const SizedBox.shrink();
      final cellHeight = math.min(colWidth, _kGridCellMaxHeight);
      return Row(
        spacing: gap,
        children: [
          for (final (index, item) in media.indexed)
            SizedBox(
              width: colWidth,
              height: cellHeight,
              child: DiaryMediaCell(
                item,
                width: colWidth,
                pending: pending,
                moreCount: index == 2 ? moreCount : 0,
              ),
            ),
        ],
      );
    },
  );
}
