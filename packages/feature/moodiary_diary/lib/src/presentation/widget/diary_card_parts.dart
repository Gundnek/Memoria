import 'package:fast_image/fast_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_diary/src/presentation/widget/diary_tile_frame.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_utils/moodiary_utils.dart';

/// 首页卡片的字段开关。视图层通过 [watchCardFields] 读一次后传下来，
/// 卡片自己不再读 KV——加字段只改 [watchCardFields] 一处，不会再漏 watch。
class CardFields {
  const CardFields({
    required this.mood,
    required this.weather,
    required this.place,
    required this.category,
    required this.tag,
    required this.syncBadge,
    required this.image,
  });

  static const CardFields all = CardFields(
    mood: true,
    weather: true,
    place: true,
    category: true,
    tag: true,
    syncBadge: true,
    image: true,
  );

  final bool mood;
  final bool weather;
  final bool place;
  final bool category;
  final bool tag;
  final bool syncBadge;
  final bool image;
}

/// 卡片字段开关的唯一 watch 点：视图的 `build` 里调用一次，
/// 开关一变整列表重建（卡片不是 ConsumerWidget）。
CardFields watchCardFields(WidgetRef ref) => CardFields(
  mood: ref.watch(kvValueProvider(MoodiaryKVs.homeCardMood)),
  weather: ref.watch(kvValueProvider(MoodiaryKVs.homeCardWeather)),
  place: ref.watch(kvValueProvider(MoodiaryKVs.homeCardPlace)),
  category: ref.watch(kvValueProvider(MoodiaryKVs.homeCardCategory)),
  tag: ref.watch(kvValueProvider(MoodiaryKVs.homeCardTag)),
  syncBadge: ref.watch(kvValueProvider(MoodiaryKVs.homeCardSyncBadge)),
  image: ref.watch(kvValueProvider(MoodiaryKVs.homeCardImage)),
);

class DiaryMediaCell extends StatelessWidget {
  final DiaryVisualMedia media;
  final double width;
  final bool pending;
  final int moreCount;

  const DiaryMediaCell(
    this.media, {
    super.key,
    required this.width,
    required this.pending,
    this.moreCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final isVideo = media.isVideo;
    final path = AppFiles.getRealPath(
      isVideo ? 'thumbnail' : 'image',
      media.name,
    );
    final decodeWidth = (width * dpr).round();
    return ClipRRect(
      borderRadius: AppBorderRadius.mediumBorderRadius,
      child: Stack(
        fit: .expand,
        children: [
          ColoredBox(color: colors.surfaceContainerHighest),
          Image(
            key: ValueKey('$path#$pending'),
            image: FastImage(
              path,
              tier: isVideo ? null : FastImageTier.fit(decodeWidth),
              decodeWidth: isVideo ? decodeWidth : null,
            ),
            fit: .cover,
            gaplessPlayback: true,
            errorBuilder: (context, _, _) => pending
                ? const SizedBox.shrink()
                : Icon(LucideIcons.imageOff, color: colors.onSurfaceVariant),
          ),
          if (isVideo)
            Positioned(
              left: 6,
              bottom: 6,
              // 只标出类型：不加底板，靠阴影压住浅色封面
              child: Icon(
                LucideIcons.video,
                size: 16,
                color: context.theme.onMedia,
                shadows: [
                  Shadow(
                    color: colors.scrim.withValues(alpha: 0.5),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
          if (moreCount > 0)
            ColoredBox(
              color: colors.scrim.withValues(alpha: 0.44),
              child: Center(
                child: Text(
                  '+$moreCount',
                  style: context.theme.typography.labelLarge.emphasized.onMedia,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class DiaryCardMeta extends StatelessWidget {
  final DiarySummary diary;
  final String stamp;
  final Place? place;
  final DiaryCardSyncState syncState;
  final CardFields fields;
  final Category? category;

  const DiaryCardMeta({
    super.key,
    required this.diary,
    required this.stamp,
    required this.place,
    required this.syncState,
    required this.fields,
    this.category,
  });

  @override
  Widget build(BuildContext context) {
    final color = context.theme.colors.onSurfaceVariant;
    final style = context.theme.typography.labelSmall.onSurfaceVariant;
    final icon = diary.weatherIcon;
    // 天气文案是写入时的快照（语言、长短都不定），卡片只给图标 + 温度
    final temp = diary.weatherTemp?.trim() ?? '';
    final placeName = place?.name.trim() ?? '';
    const separator = ' · ';
    final showIcon = fields.weather && icon != null;
    final showTemp = showIcon && temp.isNotEmpty;
    final tail = fields.place && placeName.isNotEmpty
        ? '$separator$placeName'
        : '';
    final categoryName = category?.categoryName.trim() ?? '';
    final tagName = diary.firstTagName?.trim() ?? '';

    Widget text(String value) =>
        Text(value, style: style, maxLines: 1, overflow: .ellipsis);

    Widget attachment(IconData icon, int count) => Row(
      mainAxisSize: .min,
      children: [
        const SizedBox(width: 5),
        Icon(icon, size: 12, color: color),
        if (count > 1) text('$count'),
      ],
    );

    return Row(
      children: [
        if (fields.mood) ...[
          MoodGlyph(mood: diary.mood, size: 16),
          const SizedBox(width: 6),
        ],
        // 一段文字从尾部省略，正好是地点 → 天气 → 时间的让位顺序，尾部图标始终留住
        Expanded(
          child: !showIcon && tail.isEmpty
              ? text(stamp)
              : Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: stamp),
                      if (showIcon) ...[
                        const TextSpan(text: separator),
                        WidgetSpan(
                          alignment: .middle,
                          child: Padding(
                            padding: const .only(right: 2),
                            child: Icon(
                              qweatherIcon(icon) ?? LucideIcons.cloud,
                              size: 12,
                              color: color,
                            ),
                          ),
                        ),
                        if (showTemp) TextSpan(text: '$temp°'),
                      ],
                      if (tail.isNotEmpty) TextSpan(text: tail),
                    ],
                  ),
                  style: style,
                  maxLines: 1,
                  overflow: .ellipsis,
                ),
        ),
        // 录音小标挂在分类左侧、紧邻分类
        if (diary.audioCount > 0) attachment(LucideIcons.mic, diary.audioCount),
        if (fields.category && categoryName.isNotEmpty) ...[
          const SizedBox(width: 5),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: .circle,
              color: categoryColorOf(
                id: category!.id,
                colorValue: category!.color,
              ),
            ),
          ),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 72),
            child: text(categoryName),
          ),
        ],
        // 标签只显示第一个（计划约定），与分类一样限宽，超长省略
        if (fields.tag && tagName.isNotEmpty) ...[
          const SizedBox(width: 5),
          Icon(LucideIcons.hash, size: 12, color: color),
          const SizedBox(width: 2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 72),
            child: text(tagName),
          ),
        ],
        if (diary.fileCount > 0)
          attachment(LucideIcons.paperclip, diary.fileCount),
        if (fields.syncBadge && syncState != .none) ...[
          const SizedBox(width: 5),
          DiarySyncBadge(state: syncState),
        ],
      ],
    );
  }
}

double diaryScaledLineHeight(BuildContext context, TextStyle style) =>
    MediaQuery.textScalerOf(context).scale(style.fontSize!) *
    (style.height ?? 1);

class DiaryPreviewText extends StatelessWidget {
  final String heading;
  final String body;
  final int maxLines;

  const DiaryPreviewText({
    super.key,
    required this.heading,
    required this.body,
    required this.maxLines,
  }) : assert(maxLines > 0);

  static TextStyle headingStyleOf(BuildContext context) =>
      context.theme.typography.titleSmall.emphasized.onSurface;

  static TextStyle bodyStyleOf(BuildContext context, {bool dimmed = false}) =>
      dimmed
      ? context.theme.typography.bodyMedium.onSurfaceVariant
      : context.theme.typography.bodyMedium.onSurface;

  @override
  Widget build(BuildContext context) {
    final hasHeading = heading.isNotEmpty;
    final hasBody = body.isNotEmpty;
    if (!hasHeading && !hasBody) return const SizedBox.shrink();
    if (!hasHeading) {
      return Text(
        body,
        maxLines: maxLines,
        overflow: .ellipsis,
        style: bodyStyleOf(context),
      );
    }
    if (!hasBody || maxLines == 1) {
      return Text(
        heading,
        maxLines: maxLines.clamp(1, 2),
        overflow: .ellipsis,
        style: headingStyleOf(context),
      );
    }
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      spacing: 2,
      children: [
        Text(
          heading,
          maxLines: 1,
          overflow: .ellipsis,
          style: headingStyleOf(context),
        ),
        Text(
          body,
          maxLines: maxLines - 1,
          overflow: .ellipsis,
          style: bodyStyleOf(context, dimmed: true),
        ),
      ],
    );
  }
}
