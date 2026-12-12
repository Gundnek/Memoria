import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';

import 'support/pump.dart';

const _options = [
  MSheetOption(value: 'a', label: 'Alpha'),
  MSheetOption(value: 'b', label: 'Beta'),
  MSheetOption(value: 'c', label: 'Charlie'),
];

Future<void> _open(
  WidgetTester tester,
  ValueChanged<List<String?>?> receive, {
  bool multi = true,
  List<MSheetOption<String?>> options = _options,
  Set<String?> initial = const {'c', 'a'},
  Future<String?> Function(String)? create,
  ValueChanged<Set<String?>>? onChanged,
}) async {
  await tester.pumpWidget(
    muiTestApp(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => receive(
            await MSheet.show<List<String?>>(
              context,
              builder: (_) => multi
                  ? MetaPickerSheet<String?>.multi(
                      title: 'Tags',
                      selectionSubtitle: (count) => '$count selected',
                      icon: LucideIcons.hash,
                      searchHint: 'Search',
                      matchesLabel: (count) => 'Matches $count',
                      options: options,
                      initial: initial,
                      recentLabel: 'Recent',
                      createValue: (name) => name,
                      onChanged: onChanged,
                    )
                  : MetaPickerSheet<String?>.single(
                      title: 'Category',
                      subtitle: 'Pick one',
                      icon: LucideIcons.folder,
                      searchHint: 'Search',
                      matchesLabel: (count) => 'Matches $count',
                      options: options,
                      onCreate: create,
                    ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Finder _optionsMatching([String? label]) => find.byWidgetPredicate(
  (widget) =>
      widget is MChip &&
      widget.variant == .tonal &&
      widget.onRemove == null &&
      (label == null || widget.label == label),
);

Finder _remove(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is MChip && widget.label == label && widget.onRemove != null,
  ),
  matching: find.byIcon(LucideIcons.x),
);

Future<void> _create(WidgetTester tester, String name) async {
  await tester.tap(find.text(l10n.common.create));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(MField), name);
  await tester.tap(find.text(tester.element(find.byType(MField)).muiL10n.ok));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('search only filters and creating opens its own prompt', (
    tester,
  ) async {
    Set<String?>? reported;
    await _open(tester, (_) {}, onChanged: (values) => reported = values);
    await tester.enterText(find.byType(EditableText), ' LP ');
    await tester.pump();
    expect(find.text('Matches 1'), findsOneWidget);
    expect(_optionsMatching('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
    expect(reported, isNull, reason: '检索不改变选中集合');

    // 新建与搜索框无关：点「新建」弹独立输入框，搜索框内容原样保留
    await tester.tap(find.text(l10n.common.create));
    await tester.pumpAndSettle();
    expect(find.text(l10n.diary.tagNew), findsOneWidget);
    await tester.tap(
      find.text(tester.element(find.byType(MField)).muiL10n.cancel),
    );
    await tester.pumpAndSettle();
    expect(reported, isNull, reason: '取消不产生变化');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      ' LP ',
    );
  });

  testWidgets('every change is reported in toggle then creation order', (
    tester,
  ) async {
    List<String?>? result;
    Set<String?>? reported;
    await _open(
      tester,
      (value) => result = value,
      onChanged: (values) => reported = values,
    );
    // 多选面板没有「完成」：选择变化实时交给调用方，关闭面板即保存
    expect(find.text(l10n.picker.done), findsNothing);
    for (final label in ['Charlie', 'Beta', 'Charlie']) {
      await tester.tap(_optionsMatching(label));
      await tester.pumpAndSettle();
    }
    for (final name in ['Zed', 'Delta']) {
      await _create(tester, name);
      expect(_remove(name), findsOneWidget);
    }
    expect(reported, ['a', 'b', 'c', 'Zed', 'Delta']);
    expect(result, isNull, reason: '面板本身不返回值');
  });

  testWidgets('dismissing the sheet keeps the last reported selection', (
    tester,
  ) async {
    List<String?>? result = [];
    Set<String?>? reported;
    await _open(
      tester,
      (value) => result = value,
      onChanged: (values) => reported = values,
    );
    await tester.tap(find.text('Beta'));
    await tester.pump();
    // 关闭靠点面板外遮罩；面板不返回值，但调用方已经拿到最新选择
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(reported, ['c', 'a', 'b']);
  });

  testWidgets('single selection returns the tapped value immediately', (
    tester,
  ) async {
    List<String?>? result;
    await _open(tester, (value) => result = value, multi: false);
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(result, ['b']);
    expect(find.text('Category'), findsNothing);
  });

  testWidgets('toggling preserves chip positions and reverting restores it', (
    tester,
  ) async {
    Set<String?>? reported;
    await _open(tester, (_) {}, onChanged: (values) => reported = values);
    expect(reported, isNull, reason: '打开时没有变化，不回调');
    final position = tester.getTopLeft(_optionsMatching('Charlie'));
    await tester.tap(_optionsMatching('Beta'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_optionsMatching('Charlie')), position);
    expect(tester.widget<MChip>(_optionsMatching('Beta')).selected, isTrue);
    expect(reported, ['c', 'a', 'b']);
    await tester.tap(_remove('Beta'));
    await tester.pumpAndSettle();
    expect(_remove('Beta'), findsNothing);
    expect(tester.widget<MChip>(_optionsMatching('Beta')).selected, isFalse);
    expect(reported, ['c', 'a']);
  });

  testWidgets('shows twelve recent options and expands in caller order', (
    tester,
  ) async {
    final options = List.generate(
      15,
      (index) => MSheetOption(value: '$index', label: '$index'),
    );
    await _open(tester, (_) {}, options: options, initial: {});
    expect(_optionsMatching(), findsNWidgets(12));
    expect(_optionsMatching('12'), findsNothing);
    final expand = find.text(l10n.diary.tagShowAll(count: 15));
    await tester.ensureVisible(expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(_optionsMatching(), findsNWidgets(15));
    expect(expand, findsNothing);
    expect(
      tester.widgetList<MChip>(_optionsMatching()).last,
      tester.widget<MChip>(_optionsMatching('14')),
    );
  });

  testWidgets('empty catalog supports creating and removing a pending tag', (
    tester,
  ) async {
    Set<String?>? reported;
    await _open(
      tester,
      (_) {},
      options: [],
      initial: {},
      onChanged: (values) => reported = values,
    );
    expect(find.text(l10n.diary.tagEmpty), findsOneWidget);
    expect(find.text('Recent'), findsNothing);
    await _create(tester, ' New ');
    expect(reported, ['New']);
    await tester.tap(_remove('New'));
    await tester.pumpAndSettle();
    expect(_remove('New'), findsNothing);
    expect(reported, isEmpty);
  });

  testWidgets('creating an existing name selects it instead of duplicating', (
    tester,
  ) async {
    Set<String?>? reported;
    await _open(
      tester,
      (_) {},
      initial: {},
      onChanged: (values) => reported = values,
    );
    await _create(tester, 'alpha');
    expect(reported, ['alpha']);
    expect(_remove('Alpha'), findsOneWidget);
    expect(_remove('alpha'), findsNothing, reason: '不重复挂待新建项');
    expect(tester.widget<MChip>(_optionsMatching('Alpha')).selected, isTrue);
  });

  testWidgets('the create prompt rejects an empty name', (tester) async {
    Set<String?>? reported;
    await _open(
      tester,
      (_) {},
      initial: {},
      onChanged: (values) => reported = values,
    );
    await tester.tap(find.text(l10n.common.create));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tester.element(find.byType(MField)).muiL10n.ok));
    await tester.pumpAndSettle();
    expect(find.text(l10n.diary.tagNameEmpty), findsOneWidget);
    expect(find.text(l10n.diary.tagNew), findsOneWidget, reason: '弹窗不关');
    expect(reported, isNull);
  });

  testWidgets(
    'single picker excludes the null option from its search threshold',
    (tester) async {
      final options = [
        const MSheetOption<String?>(value: null, label: 'None'),
        for (var index = 0; index < 8; index++)
          MSheetOption(value: '$index', label: '$index'),
      ];
      List<String?>? result;
      await _open(
        tester,
        (value) => result = value,
        multi: false,
        options: options.sublist(0, 8),
      );
      expect(find.byType(SearchBar), findsNothing);
      expect(find.text(l10n.picker.done), findsNothing);
      await tester.tap(_optionsMatching('None'));
      await tester.pumpAndSettle();
      expect(result, [null]);
      await _open(
        tester,
        (value) => result = value,
        multi: false,
        options: options,
        create: (query) async => 'saved $query',
      );
      await tester.enterText(find.byType(EditableText), ' Work ');
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.common.create));
      await tester.pumpAndSettle();
      expect(result, ['saved Work']);
    },
  );
}
