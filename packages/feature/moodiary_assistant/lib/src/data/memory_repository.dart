import 'package:drift/drift.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_models/moodiary_models.dart';

/// 模型传入的 category 归一化：容错英文大小写/复数与中文标签，未知值退回 fact。
String normalizeMemoryCategory(String? raw) {
  final value = (raw ?? '').trim().toLowerCase();
  return switch (value) {
    'preference' || 'preferences' || '偏好' || '喜好' => 'preference',
    'theme' || 'themes' || '主题' || '话题' => 'theme',
    'goal' || 'goals' || '目标' => 'goal',
    'fact' || 'facts' || '事实' => 'fact',
    _ => 'fact',
  };
}

class MemoryRepository {
  MemoryRepository(this._db);

  final MoodiaryDatabase _db;

  static const List<String> categories = [
    'preference',
    'theme',
    'goal',
    'fact',
  ];

  static MemoryEntry _toEntry(MemoryRow r) => MemoryEntry(
    id: r.id,
    category: r.category,
    text: r.content,
    createdAt: dbToTime(r.createdAt),
    updatedAt: dbToTime(r.updatedAt),
    source: r.source,
  );

  static String normalizeFact(String text) {
    final buffer = StringBuffer();
    var space = false;
    for (final rune in text.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      if (_spaceRe.hasMatch(ch)) {
        space = true;
        continue;
      }
      if (_punctRe.hasMatch(ch)) continue;
      if (space && buffer.isNotEmpty) buffer.write(' ');
      space = false;
      buffer.write(ch);
    }
    return buffer.toString();
  }

  static final _spaceRe = RegExp(r'\s');

  static final _punctRe = RegExp(
    '[.,;:!?()\\[\\]-]|[\u3001\u3002\uFF0C\uFF1B\uFF1A\uFF01\uFF1F'
    '\u2026\u00B7\u300C\u300D\u300E\u300F\uFF08\uFF09\u3010\u3011'
    '\u201C\u201D\u2018\u2019\u0022\u0027]',
  );

  Future<List<MemoryEntry>> getAll() async {
    final rows = await (_db.select(
      _db.memories,
    )..orderBy([(m) => OrderingTerm.desc(m.updatedAt)])).get();
    return [for (final r in rows) _toEntry(r)];
  }

  Future<List<MemoryEntry>> getRecent(int limit) async {
    final rows =
        await (_db.select(_db.memories)
              ..orderBy([(m) => OrderingTerm.desc(m.updatedAt)])
              ..limit(limit))
            .get();
    return [for (final r in rows) _toEntry(r)];
  }

  Future<MemoryEntry?> findDuplicate(String category, String text) async {
    final key = normalizeFact(text);
    if (key.isEmpty) return null;
    final rows = await (_db.select(
      _db.memories,
    )..where((m) => m.category.equals(category))).get();
    for (final r in rows) {
      if (normalizeFact(r.content) == key) return _toEntry(r);
    }
    return null;
  }

  Future<void> touch(String id) async {
    await (_db.update(_db.memories)..where((m) => m.id.equals(id))).write(
      MemoriesCompanion(updatedAt: Value(dbTime(DateTime.timestamp()))),
    );
  }

  Future<int> clearAll() async => _db.delete(_db.memories).go();

  Future<int> count() async {
    final q = _db.selectOnly(_db.memories)
      ..addColumns([_db.memories.id.count()]);
    final row = await q.getSingle();
    return row.read(_db.memories.id.count()) ?? 0;
  }

  Future<List<MemoryEntry>> search(String query, {int limit = 12}) async {
    final all = await getAll();
    final terms = _terms(query);
    if (terms.isEmpty) return all.take(limit).toList();
    final scored = <(int, MemoryEntry)>[];
    for (final e in all) {
      final haystack = '${e.category} ${e.text}'.toLowerCase();
      var hits = 0;
      for (final t in terms) {
        if (haystack.contains(t)) hits++;
      }
      if (hits > 0) scored.add((hits, e));
    }
    if (scored.isEmpty) return const [];
    scored.sort((a, b) {
      final byHits = b.$1.compareTo(a.$1);
      return byHits != 0 ? byHits : b.$2.updatedAt.compareTo(a.$2.updatedAt);
    });
    return [for (final s in scored.take(limit)) s.$2];
  }

  static List<String> _terms(String query) {
    final lowered = query.toLowerCase();
    final out = <String>{};
    for (final w in lowered.split(RegExp(r'[^0-9a-z]+'))) {
      if (w.length > 1) out.add(w);
    }
    for (final rune in lowered.runes) {
      final ch = String.fromCharCode(rune);
      if (rune > 0x2E80) out.add(ch);
    }
    return out.toList();
  }

  Future<MemoryEntry?> get(String id) async {
    final row = await (_db.select(
      _db.memories,
    )..where((m) => m.id.equals(id))).getSingleOrNull();
    return row == null ? null : _toEntry(row);
  }

  /// 按给定 id 顺序读取；不存在的（已被删）直接略过。
  Future<List<MemoryEntry>> getByIds(Iterable<String> ids) async {
    final unique = <String>{...ids};
    if (unique.isEmpty) return const [];
    final rows = await (_db.select(_db.memories)
          ..where((m) => m.id.isIn(unique)))
        .get();
    final byId = {for (final r in rows) r.id: _toEntry(r)};
    return [
      for (final id in unique)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  Future<void> put(MemoryEntry entry) async {
    await _db
        .into(_db.memories)
        .insertOnConflictUpdate(
          MemoriesCompanion.insert(
            id: entry.id,
            category: entry.category,
            content: entry.text,
            createdAt: dbTime(entry.createdAt),
            updatedAt: dbTime(entry.updatedAt),
            source: Value(entry.source),
          ),
        );
  }

  Future<bool> delete(String id) async {
    final removed = await (_db.delete(
      _db.memories,
    )..where((m) => m.id.equals(id))).go();
    return removed > 0;
  }
}

/// 关键词与语义两路召回的 RRF 融合，按 id 去重。
List<MemoryEntry> fuseMemoryRecall({
  required List<MemoryEntry> keyword,
  required List<MemoryEntry> semantic,
  required int limit,
}) {
  const k = 60;
  final scores = <String, double>{};
  final byId = <String, MemoryEntry>{};
  for (var i = 0; i < keyword.length; i++) {
    final entry = keyword[i];
    byId[entry.id] = entry;
    scores[entry.id] = (scores[entry.id] ?? 0) + 1 / (k + i + 1);
  }
  for (var i = 0; i < semantic.length; i++) {
    final entry = semantic[i];
    byId.putIfAbsent(entry.id, () => entry);
    scores[entry.id] = (scores[entry.id] ?? 0) + 1 / (k + i + 1);
  }
  final ids = scores.keys.toList()
    ..sort((a, b) {
      final byScore = scores[b]!.compareTo(scores[a]!);
      if (byScore != 0) return byScore;
      final byTime = byId[b]!.updatedAt.compareTo(byId[a]!.updatedAt);
      return byTime != 0 ? byTime : a.compareTo(b);
    });
  return [
    for (final id in ids.take(limit)) byId[id]!,
  ];
}
