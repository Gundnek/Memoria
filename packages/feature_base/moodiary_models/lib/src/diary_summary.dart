import 'package:freezed_annotation/freezed_annotation.dart';

import 'diary_mood.dart';

part 'diary_summary.freezed.dart';

@freezed
abstract class DiaryVisualMedia with _$DiaryVisualMedia {
  const factory DiaryVisualMedia({
    required String name,
    required bool isVideo,
  }) = _DiaryVisualMedia;
}

@freezed
class DiarySummary with _$DiarySummary {
  DiarySummary({
    required this.id,
    required this.heading,
    required this.contentPreview,
    required this.time,
    required this.lastModified,
    this.mood,
    this.weatherIcon,
    this.weatherTemp,
    this.placeId,
    this.aspect,
    this.categoryId,
    this.firstTagName,
    required List<DiaryVisualMedia> visualMedia,
    required this.moreVisualCount,
    required this.audioCount,
    required this.fileCount,
  }) : visualMedia = List.unmodifiable(visualMedia);

  final String id;
  final String heading;
  final String contentPreview;
  final DateTime time;
  final DateTime lastModified;
  final DiaryMood? mood;
  final String? weatherIcon;
  final String? weatherTemp;
  final String? placeId;
  final double? aspect;
  final String? categoryId;

  /// 第一个未删除标签的名字（卡片只显示一个）。两条生成路径都要填：
  /// 列表查询走 SQL 子查询；日记被编辑后的内存重投影走标签目录解析。
  final String? firstTagName;
  final List<DiaryVisualMedia> visualMedia;
  final int moreVisualCount;
  final int audioCount;
  final int fileCount;
}
