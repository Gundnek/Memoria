import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_assistant/src/data/memory_repository.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_models/moodiary_models.dart';

void main() {
  late MoodiaryDatabase db;
  late MemoryRepository repo;

  setUp(() {
    db = MoodiaryDatabase.forTesting(NativeDatabase.memory());
    repo = MemoryRepository(db);
  });

  tearDown(() => db.close());

  Future<MemoryEntry> save(
    String text, {
    String category = 'preference',
  }) async {
    final entry = MemoryEntry.create(category: category, text: text);
    await repo.put(entry);
    return entry;
  }

  group('recallMemory 的排序', () {
    test('词元重叠多的排前面', () async {
      await save('我在准备十月的半马', category: 'goal');
      await save('我养了一只叫豆豆的猫', category: 'fact');
      final hits = await repo.search('半马');
      expect(hits, isNotEmpty);
      expect(hits.first.text, contains('半马'));
    });

    test('一个都不沾返回空', () async {
      await save('我养了一只猫', category: 'fact');
      expect(await repo.search('quantum'), isEmpty);
    });

    test('空 query 退回最近若干条', () async {
      await save('甲');
      await save('乙');
      final hits = await repo.search('');
      expect(hits, hasLength(2));
    });

    test('中文按字命中', () async {
      await save('晚上十一点后不聊沉重话题');
      final hits = await repo.search('沉重');
      expect(hits, hasLength(1));
    });
  });

  group('recall 融合（关键词 + 语义）', () {
    MemoryEntry entry(String id, {int minute = 0}) => MemoryEntry(
      id: id,
      category: 'fact',
      text: id,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1, 0, minute),
    );

    test('两路都命中的排最前，按 id 去重', () {
      final fused = fuseMemoryRecall(
        keyword: [entry('a'), entry('b')],
        semantic: [entry('b'), entry('c')],
        limit: 10,
      );
      expect(fused.map((m) => m.id), ['b', 'a', 'c']);
    });

    test('只命中语义也能召回，并受 limit 限制', () {
      final fused = fuseMemoryRecall(
        keyword: const [],
        semantic: [entry('a'), entry('b'), entry('c')],
        limit: 2,
      );
      expect(fused.map((m) => m.id), ['a', 'b']);
    });
  });

  test('getByIds 按给定顺序返回，缺失项跳过', () async {
    final a = await save('甲', category: 'fact');
    final b = await save('乙', category: 'fact');
    final hits = await repo.getByIds(['missing', b.id, a.id]);
    expect(hits.map((m) => m.id), [b.id, a.id]);
  });

  group('normalizeMemoryCategory', () {
    test('合法英文、大小写、复数与中文别名都归一化', () {
      expect(normalizeMemoryCategory('preference'), 'preference');
      expect(normalizeMemoryCategory('Preference'), 'preference');
      expect(normalizeMemoryCategory('preferences'), 'preference');
      expect(normalizeMemoryCategory('偏好'), 'preference');
      expect(normalizeMemoryCategory('theme'), 'theme');
      expect(normalizeMemoryCategory('主题'), 'theme');
      expect(normalizeMemoryCategory('Goal'), 'goal');
      expect(normalizeMemoryCategory('目标'), 'goal');
      expect(normalizeMemoryCategory(' fact '), 'fact');
      expect(normalizeMemoryCategory('事实'), 'fact');
    });

    test('空值和未知值退回 fact', () {
      expect(normalizeMemoryCategory(null), 'fact');
      expect(normalizeMemoryCategory(''), 'fact');
      expect(normalizeMemoryCategory('something else'), 'fact');
    });
  });

  group('写入去重', () {
    test('换标点或大小写不算新的一条', () async {
      await save('I run on Mondays.');
      await save('晚上十一点后，不聊沉重的话题。', category: 'theme');
      expect(
        await repo.findDuplicate('preference', 'i run on mondays'),
        isNotNull,
      );
      expect(await repo.findDuplicate('theme', '晚上十一点后不聊沉重的话题'), isNotNull);
    });

    test('类别不同不算重复', () async {
      await save('跑步');
      expect(await repo.findDuplicate('goal', '跑步'), isNull);
    });
  });
}
