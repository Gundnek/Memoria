import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_data/moodiary_data.dart';

void main() {
  late MoodiaryDatabase db;
  late AudioRepository repo;

  setUp(() {
    db = MoodiaryDatabase.forTesting(
      NativeDatabase.memory(
        setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    repo = AudioRepository(db);
  });

  tearDown(() => db.close());

  test('audio meta upsert keeps existing fields when omitted', () async {
    await repo.rememberMeta(
      fileName: 'audio-1.m4a',
      duration: const Duration(seconds: 3),
      sizeBytes: 1200,
    );
    var row = await repo.metaOf('audio-1.m4a');
    expect(row?.durationMs, 3000);
    expect(row?.sizeBytes, 1200);
    await repo.rememberMeta(fileName: 'audio-1.m4a', durationMs: 4000);
    row = await repo.metaOf('audio-1.m4a');
    expect(row?.durationMs, 4000);
    expect(row?.sizeBytes, 1200);
  });

  test('transcript store only returns ready rows for the same model', () async {
    final store = AudioTranscriptStore(repo);
    await store.writeReady(
      audioPath: r'D:\data\audio\audio-1.m4a',
      modelId: 'm1',
      text: 'hello',
      language: 'en',
    );
    final hit = await store.readReady(
      audioPath: '/other/audio-1.m4a',
      modelId: 'm1',
    );
    expect(hit?.text, 'hello');
    expect(hit?.language, 'en');
    expect(
      await store.readReady(audioPath: '/other/audio-1.m4a', modelId: 'm2'),
      isNull,
    );
    await store.writeFailed(
      audioPath: '/other/audio-1.m4a',
      modelId: 'm1',
      error: 'boom',
    );
    expect(
      await store.readReady(audioPath: '/other/audio-1.m4a', modelId: 'm1'),
      isNull,
    );
    final row = await repo.transcriptOf('audio-1.m4a');
    expect(row?.status, AudioRepository.statusFailed);
    expect(row?.error, 'boom');
    await store.writeReady(
      audioPath: '/other/audio-1.m4a',
      modelId: 'm1',
      text: 'again',
      language: 'en',
    );
    final recovered = await repo.transcriptOf('audio-1.m4a');
    expect(recovered?.error, isNull);
    expect(
      (await store.readReady(
        audioPath: '/other/audio-1.m4a',
        modelId: 'm1',
      ))?.text,
      'again',
    );
  });

  test('deleteFiles removes both derived rows', () async {
    await repo.rememberMeta(fileName: 'audio-1.m4a', sizeBytes: 10);
    await repo.rememberMeta(fileName: 'audio-2.m4a', sizeBytes: 20);
    await repo.saveTranscriptReady(
      fileName: 'audio-1.m4a',
      modelId: 'm1',
      text: 'one',
      language: 'en',
    );
    await repo.deleteFiles(['audio-1.m4a']);
    expect(await repo.metaOf('audio-1.m4a'), isNull);
    expect(await repo.transcriptOf('audio-1.m4a'), isNull);
    expect(await repo.metaOf('audio-2.m4a'), isNotNull);
  });
}
