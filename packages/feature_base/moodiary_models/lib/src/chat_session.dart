import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:moodiary_utils/moodiary_utils.dart';

part 'chat_session.freezed.dart';
part 'chat_session.g.dart';

@freezed
abstract class ChatSession with _$ChatSession {
  const factory ChatSession({
    required String id,

    @Default('') String title,

    required String providerId,

    required String model,

    required DateTime createdAt,

    required DateTime updatedAt,

    @Default('') String reasoningEffort,

    String? compactedSummary,

    String? compactedUpToMessageId,

    DateTime? compactedAt,

    int? compactedInputTokensAtTrigger,

    /// 用户为本次对话常驻引用的日记 id（有序、去重），模型每轮按 id 读取。
    @Default(<String>[]) List<String> attachedDiaryIds,
  }) = _ChatSession;

  factory ChatSession.create({
    required String providerId,
    required String model,
    String reasoningEffort = '',
    List<String> attachedDiaryIds = const [],
  }) {
    final now = DateTime.timestamp();
    return ChatSession(
      id: uuidV7(),
      providerId: providerId,
      model: model,
      createdAt: now,
      updatedAt: now,
      reasoningEffort: reasoningEffort,
      attachedDiaryIds: attachedDiaryIds,
    );
  }

  factory ChatSession.fromJson(Map<String, dynamic> json) =>
      _$ChatSessionFromJson(json);
}
