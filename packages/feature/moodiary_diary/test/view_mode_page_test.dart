import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_diary/moodiary_diary.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_storage/testing.dart';

import 'support/pump.dart';

void main() {
  late MemoryKVStorage kv;

  setUp(() {
    kv = MemoryKVStorage();
    KVStore.installForTesting(kv);
    addTearDown(KVStore.resetForTesting);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(muiTestApp(const ViewModePage()));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  int? storedSort() => kv.data[MoodiaryKVs.homeSortMode.name] as int?;

  testWidgets('选择即落盘，不再有确定按钮', (tester) async {
    await open(tester);

    await pick(tester, '信息流');
    await pick(tester, '最早在前');
    expect(storedSort(), DiarySort.timeAsc.number);
    expect(kv.data[MoodiaryKVs.homeViewMode.name], ViewModeType.feed.number);
  });

  testWidgets('打开时归一旧组合：时间线 + 最近修改在前 → 最新在前', (tester) async {
    kv.data[MoodiaryKVs.homeViewMode.name] = ViewModeType.timeline.number;
    kv.data[MoodiaryKVs.homeSortMode.name] = DiarySort.lastModifiedDesc.number;

    await open(tester);
    expect(storedSort(), DiarySort.timeDesc.number);
  });

  testWidgets('「最近修改在前」只在信息流下出现', (tester) async {
    await open(tester);

    expect(find.text('最近修改在前'), findsNothing, reason: '默认是时间线');

    await pick(tester, '信息流');
    expect(find.text('最近修改在前'), findsOneWidget);

    await pick(tester, '时间线');
    expect(find.text('最近修改在前'), findsNothing);
  });

  testWidgets('切回时间线时把只属于信息流的排序退回默认', (tester) async {
    await open(tester);

    await pick(tester, '信息流');
    await pick(tester, '最近修改在前');
    await pick(tester, '时间线');
    expect(storedSort(), DiarySort.timeDesc.number);
  });
}
