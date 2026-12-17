import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_content/moodiary_content.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_diary/moodiary_diary.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_storage/testing.dart';
import 'package:mui/mui.dart';

import 'support/pump.dart';

class _PagedDiaries extends Fake implements DiaryRepository {
  final events = StreamController<DiaryEvent>.broadcast(sync: true);
  final rows = [
    for (var i = 0; i < 60; i++)
      Diary.empty(type: .tiptap).copyWith(
        id: 'entry-$i',
        content: TiptapContent.wrapPlainText('Entry $i'),
        contentText: 'Entry $i',
        time: DateTime(2026, 1, 1).subtract(Duration(hours: i)),
      ),
  ];

  @override
  Stream<DiaryEvent> get diaryEvents => events.stream;

  @override
  Future<List<DiarySummary>> getDiarySummariesByCategory({
    String? categoryId,
    bool uncategorized = false,
    String? tagName,
    int? offset,
    int? limit,
    DiarySort sort = .timeDesc,
  }) async => (rows.toList()..sort(diarySortComparator(sort)))
      .skip(offset!)
      .take(limit!)
      .map(diarySummaryFromDiary)
      .toList();

  @override
  Future<Map<DateTime, int>> diaryCountByMonth({
    String? categoryId,
    bool uncategorized = false,
    String? tagName,
    DiarySort sort = .timeDesc,
  }) async => {DateTime(2026, 1): rows.length};

  @override
  Future<int> softDeleteDiariesByIds(Set<String> ids) async {
    final before = rows.length;
    rows.removeWhere((row) => ids.contains(row.id));
    return before - rows.length;
  }
}

void main() {
  for (final (name, view) in <(String, Widget)>[
    ('feed', const DiaryFeedView()),
    ('timeline', const DiaryTimelineView()),
  ]) {
    testWidgets(
      '$name batch soft delete keeps the loaded depth and scroll position',
      (tester) async {
        KVStore.installForTesting(MemoryKVStorage());
        addTearDown(KVStore.resetForTesting);
        final repository = _PagedDiaries();
        addTearDown(repository.events.close);
        await tester.pumpWidget(
          muiTestApp(
            view,
            overrides: [diaryRepositoryProvider.overrideWithValue(repository)],
          ),
        );
        await tester.pumpAndSettle();

        final scrollable = find.byType(Scrollable);
        final position = tester.state<ScrollableState>(scrollable).position;
        final container = ProviderScope.containerOf(
          tester.element(scrollable),
          listen: false,
        );
        final provider = diaryControllerProvider();
        await container.read(provider.notifier).loadMore();
        await tester.pumpAndSettle();
        expect(container.read(provider).requireValue.items, hasLength(60));

        // 滚到远超第一页（30 条）高度的位置再删一篇
        position.jumpTo(3000);
        await tester.pump();
        await container.read(provider.notifier).softDeleteByIds({'entry-20'});
        await tester.pumpAndSettle();

        // 重载若只取第一页，列表会裁回 30 条、内容塌缩把滚动位置甩回顶部
        expect(position.pixels, 3000);
        final items = container.read(provider).requireValue.items;
        expect(items, hasLength(59));
        expect(items.map((diary) => diary.id), isNot(contains('entry-20')));
        expect(items.last.id, 'entry-59');
      },
    );
  }
}
