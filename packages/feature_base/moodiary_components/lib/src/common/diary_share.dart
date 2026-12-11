import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'diary_share.g.dart';

/// 分享一篇或多篇日记。传多个 id 时四种格式都按篇处理
/// （图片每篇单独一张，不合并成长图）。
typedef DiaryShareHandler = Future<void> Function(
  BuildContext context,
  Set<String> diaryIds,
);

@Riverpod(keepAlive: true)
DiaryShareHandler diaryShareHandler(Ref ref) =>
    throw UnimplementedError('diaryShareHandlerProvider must be overridden');
