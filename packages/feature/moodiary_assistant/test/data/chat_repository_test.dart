import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_assistant/src/data/chat_repository.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_models/moodiary_models.dart';

void main() {
  late MoodiaryDatabase db;
  late ChatRepository repo;

  setUp(() {
    db = MoodiaryDatabase.forTesting(NativeDatabase.memory());
    repo = ChatRepository(db);
  });

  tearDown(() => db.close());

  test('countSessionsByProvider 只数钉住该供应商的会话', () async {
    for (final p in ['a', 'a', 'b']) {
      await repo.upsertSession(ChatSession.create(providerId: p, model: 'm'));
    }
    expect(await repo.countSessionsByProvider('a'), 2);
    expect(await repo.countSessionsByProvider('b'), 1);
    expect(await repo.countSessionsByProvider('c'), 0);
  });

  test('落库的旧工具名读出时映射成新名', () async {
    final session = ChatSession.create(providerId: 'a', model: 'm');
    await repo.upsertSession(session);
    await repo.addMessage(
      ChatMessage(
        id: 'm1',
        sessionId: session.id,
        role: 'assistant',
        content: '',
        createdAt: DateTime.utc(2026, 9, 18),
        toolCalls: const [
          AssistantToolCall(callId: 'c1', name: 'queryDiaries', done: true),
          AssistantToolCall(callId: 'c2', name: 'listMemories', done: true),
        ],
      ),
    );
    final messages = await repo.getMessages(session.id);
    expect(messages.single.toolCalls.map((c) => c.name), [
      'search_diaries',
      'recall_memory',
    ]);
  });

  test('常驻引用随会话往返，清空后读回空列表', () async {
    final session = ChatSession.create(
      providerId: 'a',
      model: 'm',
      attachedDiaryIds: const ['d1', 'd2'],
    );
    await repo.upsertSession(session);
    expect((await repo.getSession(session.id))!.attachedDiaryIds, ['d1', 'd2']);

    await repo.upsertSession(session.copyWith(attachedDiaryIds: const ['d2']));
    expect((await repo.getSession(session.id))!.attachedDiaryIds, ['d2']);

    await repo.upsertSession(session.copyWith(attachedDiaryIds: const []));
    expect((await repo.getSession(session.id))!.attachedDiaryIds, isEmpty);
  });

  test('库里的脏 JSON 或非字符串项读出为空/被过滤，不抛错', () async {
    final session = ChatSession.create(providerId: 'a', model: 'm');
    await repo.upsertSession(session);
    await db.customStatement(
      'UPDATE chat_sessions SET attached_diary_ids = ? WHERE id = ?',
      ['not json', session.id],
    );
    expect((await repo.getSession(session.id))!.attachedDiaryIds, isEmpty);

    await db.customStatement(
      'UPDATE chat_sessions SET attached_diary_ids = ? WHERE id = ?',
      ['{"a":1}', session.id],
    );
    expect((await repo.getSession(session.id))!.attachedDiaryIds, isEmpty);

    await db.customStatement(
      'UPDATE chat_sessions SET attached_diary_ids = ? WHERE id = ?',
      ['["a",1,"","a","b"]', session.id],
    );
    expect((await repo.getSession(session.id))!.attachedDiaryIds, ['a', 'b']);
  });
}
