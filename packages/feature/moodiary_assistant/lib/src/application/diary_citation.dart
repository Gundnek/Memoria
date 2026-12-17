import 'package:moodiary_assistant/src/data/assistant_defs.dart';
import 'package:moodiary_assistant/src/data/tool_call_data.dart';
import 'package:moodiary_models/moodiary_models.dart';

const String _citePrefix = '[diary:';

enum DiaryCitationKind { read, created, updated, deleted }

typedef DiaryCitation = ({String id, DiaryCitationKind kind});

final Map<String, DiaryCitationKind> _kindByTool = {
  AssistantTool.searchDiaries.id: .read,
  AssistantTool.getDiary.id: .read,
  AssistantTool.getDiaryLinks.id: .read,
  AssistantTool.createDiary.id: .created,
  AssistantTool.updateDiary.id: .updated,
  AssistantTool.deleteDiary.id: .deleted,
};

DiaryCitationKind? diaryCitationKindOf(String toolName) =>
    _kindByTool[toolName];

bool citesDiaries(AssistantToolCall call) =>
    call.done &&
    _kindByTool.containsKey(call.name) &&
    toolCallData(call).diaryIds.isNotEmpty;

List<DiaryCitation> diaryCitationsOf(Iterable<AssistantToolCall> calls) {
  final byId = <String, DiaryCitationKind>{};
  for (final call in calls) {
    final kind = _kindByTool[call.name];
    if (kind == null || !call.done) continue;
    for (final id in toolCallData(call).diaryIds) {
      final seen = byId[id];
      if (seen == null || kind.index > seen.index) byId[id] = kind;
    }
  }
  return [for (final e in byId.entries) (id: e.key, kind: e.value)];
}

List<String> _normalizeIds(Iterable<String> ids) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in ids) {
    final id = raw.trim();
    if (id.isNotEmpty && seen.add(id)) out.add(id);
  }
  return out;
}

String citeDiary(String text, String diaryId) => citeDiaries(text, [diaryId]);

String citeDiaries(String text, Iterable<String> diaryIds) {
  final ids = _normalizeIds(diaryIds);
  if (ids.isEmpty) return text;
  return '$_citePrefix${ids.join(',')}]\n$text';
}

({List<String> diaryIds, String text}) splitDiaryCitations(String text) {
  if (!text.startsWith(_citePrefix)) {
    return (diaryIds: const <String>[], text: text);
  }
  final end = text.indexOf(']');
  if (end == -1) return (diaryIds: const <String>[], text: text);
  final ids = _normalizeIds(text.substring(_citePrefix.length, end).split(','));
  if (ids.isEmpty) return (diaryIds: const <String>[], text: text);
  var rest = text.substring(end + 1);
  if (rest.startsWith('\n')) rest = rest.substring(1);
  return (diaryIds: ids, text: rest);
}

({String? diaryId, String text}) splitDiaryCitation(String text) {
  final (:diaryIds, text: body) = splitDiaryCitations(text);
  return (diaryId: diaryIds.isEmpty ? null : diaryIds.first, text: body);
}

String diaryCitationForModel(String text) {
  final (:diaryIds, text: body) = splitDiaryCitations(text);
  if (diaryIds.isEmpty) return text;
  if (diaryIds.length == 1) {
    return 'The user is asking about the diary with id=${diaryIds.single}. '
        'Read it with get_diary before answering.\n\n$body';
  }
  return 'The user is asking about the diaries with '
      'ids=${diaryIds.join(', ')}. '
      'Read them with get_diary (pass all ids in one call) '
      'before answering.\n\n$body';
}
