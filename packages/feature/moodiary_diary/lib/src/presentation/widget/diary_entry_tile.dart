import 'package:fast_image/fast_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_diary/src/presentation/controllers/dashboard_controller.dart';
import 'package:moodiary_diary/src/presentation/widget/diary_card_parts.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_utils/moodiary_utils.dart';

class DiaryEntryTile extends ConsumerWidget {
  final DiaryEntry entry;
  final bool showDate;

  const DiaryEntryTile({super.key, required this.entry, this.showDate = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final category = ref.watch(categoryByIdProvider(entry.categoryId));
    final cover = entry.coverName;
    final heading = entry.heading;
    final body = entry.body;
    final hasText = heading.isNotEmpty || body.isNotEmpty;
    final attachments = entry.attachments;

    return Padding(
      padding: const .only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: .circular(14),
        ),
        child: MInkWell(
          borderRadius: .circular(14),
          onTap: () => DiaryRoute(diaryId: entry.id).push(context),
          child: Padding(
            padding: const .all(10),
            child: Row(
              crossAxisAlignment: .start,
              children: [
                if (cover != null) ...[
                  ClipRRect(
                    borderRadius: .circular(9),
                    child: Image(
                      image: FastImage(
                        AppFiles.getRealPath('image', cover),
                        tier: .s,
                        decodeWidth:
                            (44 * MediaQuery.devicePixelRatioOf(context))
                                .round(),
                      ),
                      width: 44,
                      height: 44,
                      fit: .cover,
                      errorBuilder: (context, _, _) => SizedBox.square(
                        dimension: 44,
                        child: ColoredBox(color: colors.surfaceContainerHigh),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      if (hasText) ...[
                        DiaryPreviewText(
                          heading: heading,
                          body: body,
                          maxLines: 2,
                        ),
                        const SizedBox(height: 3),
                      ],
                      Row(
                        children: [
                          if (!hasText && cover == null && attachments > 0) ...[
                            Icon(
                              LucideIcons.paperclip,
                              size: 12,
                              color: colors.outline,
                            ),
                            Text(
                              '$attachments',
                              style: theme.typography.labelSmall.outline,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (category != null) ...[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: .circle,
                                color: categoryColorOf(
                                  colorValue: category.color,
                                  id: category.id,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                category.categoryName,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: theme
                                    .typography
                                    .labelSmall
                                    .onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            showDate
                                ? TimeFormat.compactDateTime(entry.time)
                                : TimeFormat.clock(entry.time),
                            style: theme.typography.labelSmall.outline,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
