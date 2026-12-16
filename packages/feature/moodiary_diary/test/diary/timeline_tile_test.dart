import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_content/moodiary_content.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_diary/src/presentation/widget/diary_card_parts.dart';
import 'package:moodiary_diary/src/presentation/widget/timeline_tile.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_platform/moodiary_platform.dart';

final _mui = buildMuiTheme(brightness: Brightness.light);

Diary diary({
  String text = 'body',
  DiaryMood? mood,
  DiaryWeather? weather,
  List<String> audio = const [],
  List<String> video = const [],
}) => Diary(
  id: 'test',
  content: TiptapContent.ensureMedia(
    TiptapContent.wrapPlainText(text),
    images: const [],
    audios: audio,
    videos: video,
  ),
  contentText: text,
  time: DateTime(2026, 7, 20, 9, 15),
  lastModified: DateTime(2026, 7, 20, 9, 15),
  show: true,
  mood: mood,
  weather: weather,
  imageName: const [],
  audioName: audio,
  videoName: video,
  type: DiaryType.tiptap.value,
);

Place place() => Place(
  id: 'p',
  name: '厦门 环岛路',
  latitude: 1,
  longitude: 2,
  lastModified: DateTime(2026),
);

Widget wrap(Widget child) => MuiTheme(
  data: _mui,
  child: MaterialApp(
    home: Scaffold(body: ListView(children: [child])),
  ),
);

DiaryTimelineTile tile({
  Diary? d,
  bool dayStart = true,
  bool breakBefore = false,
  Place? place,
  Category? category,
  bool selecting = false,
  bool selected = false,
  bool hasAbove = false,
  bool hasBelow = false,
}) {
  final value = d ?? diary();
  return DiaryTimelineTile(
    diary: diarySummaryFromDiary(value),
    fields: CardFields.all,
    stamp: value.time,
    dayStart: dayStart,
    breakBefore: breakBefore,
    place: place,
    category: category,
    selecting: selecting,
    selected: selected,
    hasAbove: hasAbove,
    hasBelow: hasBelow,
  );
}

void main() {
  late Directory mediaDirectory;
  setUpAll(() {
    mediaDirectory = Directory.systemTemp.createTempSync('moodiary-media-');
    PlatformService.get().applicationSupportPath = mediaDirectory.path;
  });
  tearDownAll(() => mediaDirectory.deleteSync(recursive: true));

  testWidgets('day column shows the day number only on the day start', (
    t,
  ) async {
    await t.pumpWidget(wrap(tile(dayStart: true)));
    expect(find.text('20'), findsOneWidget);

    await t.pumpWidget(wrap(tile(dayStart: false)));
    expect(find.text('20'), findsNothing);
  });

  testWidgets('shows the clock time of the grouping stamp', (t) async {
    await t.pumpWidget(wrap(tile()));
    expect(find.textContaining('9:15'), findsOneWidget);
  });

  testWidgets('selection mark leaves room for the preview', (t) async {
    await t.pumpWidget(
      wrap(
        tile(
          d: diary(
            text: 'A long preview that should leave room for the mark ' * 20,
          ),
          selecting: true,
          selected: true,
        ),
      ),
    );
    expect(find.byType(MSelectMark), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    expect(
      t.getTopRight(find.textContaining('A long preview')).dx,
      lessThan(t.getTopLeft(find.byType(MSelectMark)).dx),
    );
  });

  testWidgets('unselected entries still get an empty mark', (t) async {
    await t.pumpWidget(wrap(tile(selecting: true)));
    expect(find.byType(MSelectMark), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsNothing);
  });

  testWidgets('meta shows place below the video cell and mic before category', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        tile(
          d: diary(audio: const ['a.m4a'], video: const ['video-1.mp4']),
          place: place(),
          category: Category(
            id: 'c',
            categoryName: '生活',
            color: 1,
            lastModified: DateTime(2026),
          ),
        ),
      ),
    );
    final cell = find.byType(DiaryMediaCell);
    final size = t.getSize(cell);
    expect(size.width, greaterThan(size.height));
    expect(size.height, lessThanOrEqualTo(148));
    expect(find.byIcon(LucideIcons.video), findsOneWidget);
    expect(find.textContaining('厦门 环岛路'), findsOneWidget);
    final mic = find.byIcon(LucideIcons.mic);
    expect(mic, findsOneWidget);
    expect(find.text('1'), findsNothing);
    expect(t.getTopLeft(mic).dy, greaterThan(t.getBottomLeft(cell).dy));
    final micRect = t.getRect(mic);
    final categoryRect = t.getRect(find.text('生活'));
    expect(micRect.right, lessThan(categoryRect.left));
    expect(categoryRect.left - micRect.right, lessThan(14));
    expect((micRect.center.dy - categoryRect.center.dy).abs(), lessThan(6));
  });

  testWidgets('timeline media uses three compact columns', (t) async {
    for (final count in [2, 5]) {
      await t.pumpWidget(
        wrap(
          tile(
            d: diary().copyWith(
              imageName: List.generate(count, (index) => '$index.jpg'),
            ),
          ),
        ),
      );
      final cells = find.byType(DiaryMediaCell);
      final first = t.getRect(cells.first);
      expect(cells, findsNWidgets(count.clamp(0, 3)));
      expect(
        find.descendant(
          of: find.byType(DiaryTimelineTile),
          matching: find.byType(LayoutBuilder),
        ),
        findsOneWidget,
      );
      expect(
        t.widget<DiaryMediaCell>(cells.first).width,
        closeTo(first.width, 0.01),
      );
      expect(first.height, lessThanOrEqualTo(84));
      expect(t.getRect(cells.at(1)).left - first.right, closeTo(4, 0.01));
      expect(find.text('+2'), count == 5 ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('a single image uses the same compact cell as multi-image rows', (
    t,
  ) async {
    Future<Size> firstCellSize(List<String> images) async {
      await t.pumpWidget(wrap(tile(d: diary().copyWith(imageName: images))));
      return t.getRect(find.byType(DiaryMediaCell).first).size;
    }

    final single = await firstCellSize(const ['0.jpg']);
    final pair = await firstCellSize(const ['0.jpg', '1.jpg']);
    expect(single, pair);
    expect(single.height, lessThanOrEqualTo(84));
  });

  testWidgets('empty entries omit the preview and keep the timestamp', (
    t,
  ) async {
    await t.pumpWidget(wrap(tile(d: diary(text: ''))));
    expect(t.takeException(), isNull);
    expect(find.byType(DiaryPreviewText), findsNothing);
    expect(find.textContaining('9:15'), findsOneWidget);
  });

  testWidgets('心情显示在底部信息行，与时间同一行', (t) async {
    await t.pumpWidget(wrap(tile(d: diary(mood: .good))));
    expect(find.byType(MoodGlyph), findsOneWidget);
    final glyph = t.getCenter(find.byType(MoodGlyph));
    final stamp = t.getCenter(find.textContaining('9:15'));
    expect((glyph.dy - stamp.dy).abs(), lessThan(12));
  });

  testWidgets('未设置心情时信息行仍显示占位心情图标', (t) async {
    await t.pumpWidget(wrap(tile()));
    expect(find.byType(MoodGlyph), findsOneWidget);
  });

  testWidgets('mood colors are pairwise distinct', (t) async {
    final colors = {
      for (final m in DiaryMood.values)
        MoodPalette.classic.color(
          m,
          buildMuiTheme(brightness: Brightness.light).colorScheme,
        ),
    };
    expect(colors.length, DiaryMood.values.length);
  });

  testWidgets('天气图标取和风天气码，不是通用的云', (tester) async {
    // 101 = 和风天气码「多云」
    await tester.pumpWidget(
      wrap(
        tile(
          d: diary(
            weather: const DiaryWeather(icon: '101', temp: '26', text: '多云'),
          ),
        ),
      ),
    );
    expect(find.byIcon(qweatherIcon('101')!), findsOneWidget);
    expect(find.byIcon(LucideIcons.cloud), findsNothing);
    expect(find.textContaining('26°'), findsOneWidget);
  });

  testWidgets('认不出的天气码退回通用的云', (tester) async {
    await tester.pumpWidget(
      wrap(
        tile(
          d: diary(
            weather: const DiaryWeather(icon: 'nope', temp: '26', text: '?'),
          ),
        ),
      ),
    );
    expect(find.byIcon(LucideIcons.cloud), findsOneWidget);
  });
}
