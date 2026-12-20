import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:moodiary_content/moodiary_content.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_ml/moodiary_ml.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

import 'embed_chunker.dart';

typedef SemanticHit = ({
  String diaryId,
  double distance,
  int startOff,
  int len,
});

typedef MemoryHit = ({String memoryId, double distance});

class EmbedIndexService {
  EmbedIndexService(this._db, this._engine, this._openDiaries);

  final MoodiaryDatabase _db;
  final SemanticEmbedder _engine;
  final OpenDiaryRegistry _openDiaries;

  static const int _embedBatch = 16;

  bool _draining = false;

  bool get enabled => _engine.ready;

  Future<int> drain({int? maxDiaries}) async {
    if (!enabled || _draining) return 0;
    _draining = true;
    try {
      if (MoodiaryKVs.embeddingIndexStale.get() ?? false) {
        await _resetForRebuild();
      }
      await _ensureVecTable();
      var processed = 0;
      while (maxDiaries == null || processed < maxDiaries) {
        final batch =
            await (_db.select(_db.embedQueue)
                  ..where(
                    (q) => q.diaryId.isNotIn(_openDiaries.editingSnapshot()),
                  )
                  ..orderBy([(q) => OrderingTerm.asc(q.enqueuedAt)])
                  ..limit(
                    maxDiaries == null
                        ? _embedBatch
                        : min(_embedBatch, maxDiaries - processed),
                  ))
                .get();
        if (batch.isEmpty) break;
        for (final item in batch) {
          await _reindexOne(item.diaryId);
          processed++;
        }
      }
      return processed;
    } catch (e, s) {
      logger.e('embed drain failed', error: e, stackTrace: s);
      return 0;
    } finally {
      _draining = false;
    }
  }

  Future<int> rebuildAll() {
    MoodiaryKVs.embeddingIndexStale.set(true);
    return drain();
  }

  Future<void> clearAll() async {
    await _db.transaction(() async {
      await _db.delete(_db.diaryChunks).go();
      await _db.delete(_db.embedQueue).go();
      if (await _vecTableExists()) {
        await _db.customStatement('DROP TABLE vec_diary_chunks');
      }
      await _dropMemoryTables();
    });
  }

  Future<List<SemanticHit>> search(
    String query, {
    int limit = 5,
    String? categoryId,
    DateTime? start,
    DateTime? endExclusive,
  }) async {
    if (!enabled || !await _vecTableExists()) return const [];
    if (!_draining) await drain(maxDiaries: 8);

    final qvec = await _engine.embedQuery(query);
    final k = max(limit * 4, 32);
    final filters = StringBuffer();
    final vars = <Variable<Object>>[Variable(_f32Blob(qvec)), Variable(k)];
    if (categoryId != null) {
      filters.write(' AND d.category_id = ?');
      vars.add(Variable(categoryId));
    }
    if (start != null) {
      filters.write(' AND d.time >= ?');
      vars.add(Variable(dbTime(start)));
    }
    if (endExclusive != null) {
      filters.write(' AND d.time < ?');
      vars.add(Variable(dbTime(endExclusive)));
    }
    final rows = await _db
        .customSelect(
          'SELECT v.distance AS distance, c.diary_id AS diary_id, '
          '       c.start_off AS start_off, c.len AS len '
          'FROM vec_diary_chunks v '
          'JOIN diary_chunks c ON c.rid = v.rowid '
          'JOIN diaries d ON d.id = c.diary_id '
          'WHERE v.embedding MATCH ? AND k = ? AND d.show = 1$filters '
          'ORDER BY v.distance',
          variables: vars,
        )
        .get();

    final best = <String, SemanticHit>{};
    for (final row in rows) {
      final id = row.read<String>('diary_id');
      if (best.containsKey(id)) continue;
      best[id] = (
        diaryId: id,
        distance: row.read<double>('distance'),
        startOff: row.read<int>('start_off'),
        len: row.read<int>('len'),
      );
      if (best.length >= limit) break;
    }
    return best.values.toList();
  }

  /// 只做记忆向量召回（不碰日记分块）；索引按需增量同步，记忆增删改无需逐个通知。
  Future<List<MemoryHit>> searchMemories(
    String query, {
    int limit = 12,
  }) async {
    final trimmed = query.trim();
    if (!enabled || trimmed.isEmpty || limit <= 0) return const [];
    try {
      // 顺带处理模型切换留下的 stale：会连同记忆向量一起清掉重建。
      if (!_draining) await drain(maxDiaries: 0);
      if (MoodiaryKVs.embeddingIndexStale.get() ?? false) return const [];
      await _ensureMemoryTables();
      await _syncMemories();
      final qvec = await _engine.embedQuery(trimmed);
      final rows = await _db
          .customSelect(
            'SELECT mv.memory_id AS memory_id, v.distance AS distance '
            'FROM vec_memories v '
            'JOIN memory_vectors mv ON mv.rid = v.rowid '
            'WHERE v.embedding MATCH ? AND k = ? '
            'ORDER BY v.distance',
            variables: [Variable(_f32Blob(qvec)), Variable(limit)],
          )
          .get();
      return [
        for (final row in rows)
          (
            memoryId: row.read<String>('memory_id'),
            distance: row.read<double>('distance'),
          ),
      ];
    } catch (e, s) {
      logger.e('memory semantic search failed', error: e, stackTrace: s);
      return const [];
    }
  }

  Future<void> _reindexOne(String diaryId) async {
    final row =
        await (_db.select(_db.diaries)
              ..where((d) => d.id.equals(diaryId))
              ..limit(1))
            .getSingleOrNull();
    final oldChunks =
        await (_db.select(_db.diaryChunks)
              ..where((c) => c.diaryId.equals(diaryId))
              ..orderBy([(c) => OrderingTerm.asc(c.seq)]))
            .get();

    if (row == null) {
      await _db.transaction(() async {
        await _deleteChunks(diaryId, oldChunks);
        await _dequeue(diaryId);
      });
      return;
    }

    final spans = chunkOffsets(row.contentText);
    final texts = [
      for (final span in spans)
        MediaMarkup.strip(
          row.contentText.substring(span.start, span.start + span.len),
        ),
    ];
    final hashes = [for (final t in texts) _hash(t)];

    final unchanged =
        oldChunks.length == hashes.length &&
        [
          for (var i = 0; i < hashes.length; i++)
            oldChunks[i].textHash == hashes[i],
        ].every((same) => same);
    if (unchanged) {
      await _dequeue(diaryId);
      return;
    }

    final vectors = <Float32List>[];
    for (var i = 0; i < texts.length; i += _embedBatch) {
      vectors.addAll(
        await _engine.embedPassages(
          texts.sublist(i, min(i + _embedBatch, texts.length)),
        ),
      );
    }

    await _db.transaction(() async {
      await _deleteChunks(diaryId, oldChunks);
      for (var i = 0; i < spans.length; i++) {
        final chunk = await _db
            .into(_db.diaryChunks)
            .insertReturning(
              DiaryChunksCompanion.insert(
                diaryId: diaryId,
                seq: i,
                startOff: spans[i].start,
                len: spans[i].len,
                textHash: hashes[i],
              ),
            );
        await _db.customStatement(
          'INSERT INTO vec_diary_chunks(rowid, embedding) VALUES (?, ?)',
          [chunk.rid, _f32Blob(vectors[i])],
        );
      }
      await _dequeue(diaryId);
    });
  }

  Future<void> _deleteChunks(String diaryId, List<DiaryChunkRow> old) async {
    if (old.isEmpty) return;
    if (await _vecTableExists()) {
      await _db.customStatement(
        'DELETE FROM vec_diary_chunks WHERE rowid IN '
        '(SELECT rid FROM diary_chunks WHERE diary_id = ?)',
        [diaryId],
      );
    }
    await (_db.delete(
      _db.diaryChunks,
    )..where((c) => c.diaryId.equals(diaryId))).go();
  }

  Future<void> _dequeue(String diaryId) => (_db.delete(
    _db.embedQueue,
  )..where((q) => q.diaryId.equals(diaryId))).go();

  Future<void> _resetForRebuild() async {
    await _db.transaction(() async {
      if (await _vecTableExists()) {
        await _db.customStatement('DROP TABLE vec_diary_chunks');
      }
      await _dropMemoryTables();
      await _db.delete(_db.diaryChunks).go();
      await _db.delete(_db.embedQueue).go();
      await _db.customStatement(
        'INSERT INTO embed_queue(diary_id, enqueued_at) '
        'SELECT id, ? FROM diaries',
        [dbTime(DateTime.timestamp())],
      );
    });
    MoodiaryKVs.embeddingIndexStale.set(false);
  }

  Future<void> _ensureVecTable() async {
    final dim = _engine.dim;
    if (dim <= 0) throw StateError('embeddingDim not set');
    await _db.customStatement(
      'CREATE VIRTUAL TABLE IF NOT EXISTS vec_diary_chunks '
      'USING vec0(embedding float[$dim] distance_metric=cosine)',
    );
  }

  Future<bool> _vecTableExists() => _tableExists('vec_diary_chunks');

  Future<bool> _tableExists(String name) async {
    final rows = await _db
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
          variables: [Variable.withString(name)],
        )
        .get();
    return rows.isNotEmpty;
  }

  Future<void> _dropMemoryTables() async {
    if (await _tableExists('vec_memories')) {
      await _db.customStatement('DROP TABLE vec_memories');
    }
    if (await _tableExists('memory_vectors')) {
      await _db.customStatement('DROP TABLE memory_vectors');
    }
  }

  Future<void> _ensureMemoryTables() async {
    final dim = _engine.dim;
    if (dim <= 0) throw StateError('embeddingDim not set');
    final cols = await _db
        .customSelect(
          "SELECT sql FROM sqlite_master WHERE type = 'table' "
          "AND name = 'vec_memories'",
        )
        .get();
    final vecSql = cols.isEmpty ? null : cols.first.readNullable<String>('sql');
    final mapExists = await _tableExists('memory_vectors');
    // 模型维度变化、或上次建表中途失败：旧向量不能复用，整组重建。
    if ((vecSql != null && !vecSql.contains('float[$dim]')) ||
        (vecSql == null) != (!mapExists)) {
      await _dropMemoryTables();
    }
    await _db.customStatement(
      'CREATE VIRTUAL TABLE IF NOT EXISTS vec_memories '
      'USING vec0(embedding float[$dim] distance_metric=cosine)',
    );
    await _db.customStatement(
      'CREATE TABLE IF NOT EXISTS memory_vectors ('
      'rid INTEGER PRIMARY KEY, '
      'memory_id TEXT NOT NULL UNIQUE, '
      'text_hash TEXT NOT NULL)',
    );
  }

  Future<void> _memorySync = Future.value();

  Future<void> _syncMemories() {
    final run = _memorySync.then((_) => _syncMemoriesNow());
    _memorySync = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _syncMemoriesNow() async {
    final memories = await _db.select(_db.memories).get();
    final indexedRows = await _db
        .customSelect('SELECT rid, memory_id, text_hash FROM memory_vectors')
        .get();
    final indexed = <String, ({int rid, String hash})>{
      for (final row in indexedRows)
        row.read<String>('memory_id'): (
          rid: row.read<int>('rid'),
          hash: row.read<String>('text_hash'),
        ),
    };
    final hashes = {for (final m in memories) m.id: _hash(m.content)};
    final removed = [
      for (final entry in indexed.entries)
        if (hashes[entry.key] != entry.value.hash) entry.key,
    ];
    final pending = [
      for (final m in memories)
        if (indexed[m.id]?.hash != hashes[m.id]) m,
    ];
    if (removed.isEmpty && pending.isEmpty) return;

    final vectors = <Float32List>[];
    for (var i = 0; i < pending.length; i += _embedBatch) {
      final end = min(i + _embedBatch, pending.length);
      vectors.addAll(
        await _engine.embedPassages([
          for (final m in pending.sublist(i, end)) m.content,
        ]),
      );
    }

    await _db.transaction(() async {
      for (final id in removed) {
        final old = indexed[id];
        if (old == null) continue;
        await _db.customStatement(
          'DELETE FROM vec_memories WHERE rowid = ?',
          [old.rid],
        );
        await _db.customStatement(
          'DELETE FROM memory_vectors WHERE rid = ?',
          [old.rid],
        );
      }
      for (var i = 0; i < pending.length; i++) {
        final m = pending[i];
        final rid = await _db.customInsert(
          'INSERT INTO memory_vectors(memory_id, text_hash) VALUES (?, ?)',
          variables: [
            Variable.withString(m.id),
            Variable.withString(hashes[m.id]!),
          ],
        );
        await _db.customStatement(
          'INSERT INTO vec_memories(rowid, embedding) VALUES (?, ?)',
          [rid, _f32Blob(vectors[i])],
        );
      }
    });
  }

  static String _hash(String text) => md5.convert(utf8.encode(text)).toString();

  static Uint8List _f32Blob(Float32List v) =>
      v.buffer.asUint8List(v.offsetInBytes, v.lengthInBytes);
}
