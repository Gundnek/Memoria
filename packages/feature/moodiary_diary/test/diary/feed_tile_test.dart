import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_content/moodiary_content.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_diary/src/presentation/widget/diary_card_parts.dart';
import 'package:moodiary_diary/src/presentation/widget/feed_tile.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_platform/moodiary_platform.dart';
import 'package:mui/mui.dart';

final _mui = buildMuiTheme(brightness: Brightness.light);

DiarySummary diary({
  String text = 'body',
  DiaryMood? mood,
  List<String> images = const [],
  List<String> videos = const [],
  List<String> audios = const [],
  DiaryWeather? weather,
}) => diarySummaryFromDiary(
  Diary(
    id: 'test',
    content: TiptapContent.ensureMedia(
      TiptapContent.wrapPlainText(text),
      images: images,
      audios: audios,
      videos: videos,
    ),
    contentText: text,
    time: DateTime(2026, 7, 20, 9, 15),
    lastModified: DateTime(2026, 7, 20, 9, 15),
    show: true,
    mood: mood,
    weather: weather,
    imageName: images,
    audioName: audios,
    videoName: videos,
    type: DiaryType.tiptap.value,
  ),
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
  child: TranslationProvider(
    child: MaterialApp(
      home: Scaffold(body: ListView(children: [child])),
    ),
  ),
);

void main() {
  late Directory mediaDirectory;
  setUpAll(() {
    mediaDirectory = Directory.systemTemp.createTempSync('moodiary-media-');
    PlatformService.get().applicationSupportPath = mediaDirectory.path;
  });
  tearDownAll(() => mediaDirectory.deleteSync(recursive: true));

  testWidgets('renders text-only entry inside a ListView without error', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(text: '正文在这'),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.textContaining('正文在这', findRichText: true), findsOneWidget);
  });

  testWidgets('preview keeps five lines with or without media', (t) async {
    for (final images in [
      <String>[],
      ['cover.jpg'],
    ]) {
      await t.pumpWidget(
        wrap(
          DiaryFeedTile(
            fields: CardFields.all,
            diary: diary(images: images),
          ),
        ),
      );
      final preview = t.widget<DiaryPreviewText>(find.byType(DiaryPreviewText));
      expect(preview.maxLines, 5);
    }
  });

  testWidgets('meta line carries date, weather and place in one line', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(
            weather: const DiaryWeather(icon: '100', temp: '26', text: '晴'),
          ),
          place: place(),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    final meta = t.widget<Text>(find.textContaining('26°'));
    expect(find.byIcon(qweatherIcon('100')!), findsOneWidget);
    expect(meta.textSpan!.toPlainText(), contains('厦门 环岛路'));
    expect(meta.maxLines, 1);
    expect(meta.overflow, TextOverflow.ellipsis);
    expect(meta.textSpan!.toPlainText(), isNot(contains('晴')));
  });

  testWidgets('weather without a temperature shows the icon only', (t) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(
            weather: const DiaryWeather(icon: '100', text: '晴'),
          ),
        ),
      ),
    );
    expect(find.byIcon(qweatherIcon('100')!), findsOneWidget);
    expect(find.textContaining('晴'), findsNothing);
    expect(find.textContaining('°'), findsNothing);
  });

  testWidgets('metadata without weather uses plain text', (tester) async {
    await tester.pumpWidget(
      wrap(
        DiaryFeedTile(fields: CardFields.all, diary: diary(), place: place()),
      ),
    );
    final metadata = tester.widget<Text>(find.textContaining(place().name));
    expect(metadata.data, endsWith(' · ${place().name}'));
    expect(metadata.textSpan, isNull);
    expect(metadata.maxLines, 1);
    expect(metadata.overflow, TextOverflow.ellipsis);
  });

  testWidgets('selection mark leaves room for the preview', (t) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(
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

  testWidgets('audio-only entry puts a small microphone next to the category', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(text: '', audios: const ['a.m4a']),
          category: Category(
            id: 'c',
            categoryName: '生活',
            color: 1,
            lastModified: DateTime(2026),
          ),
          selecting: true,
        ),
      ),
    );
    expect(t.takeException(), isNull);
    final mic = find.byIcon(LucideIcons.mic);
    expect(mic, findsOneWidget);
    expect(find.byType(DiaryPreviewText), findsNothing);
    expect(find.text('1'), findsNothing);
    // 紧邻分类左侧：都在信息行里，麦克风在分类文字左边
    final micRect = t.getRect(mic);
    final categoryRect = t.getRect(find.text('生活'));
    expect(micRect.right, lessThan(categoryRect.left));
    expect(categoryRect.left - micRect.right, lessThan(14));
    expect((micRect.center.dy - categoryRect.center.dy).abs(), lessThan(6));
  });

  testWidgets('microphone badge sits before category on entries with images', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(images: const ['1.jpg'], audios: const ['a.m4a']),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.byIcon(LucideIcons.mic), findsOneWidget);
    expect(find.byType(DiaryMediaCell), findsOneWidget);
  });

  testWidgets('multiple recordings show the count next to the microphone', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(text: '', audios: const ['a.m4a', 'b.m4a']),
        ),
      ),
    );
    expect(find.byIcon(LucideIcons.mic), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('feed media all use the 3-column grid below the preview', (
    t,
  ) async {
    Future<Rect> firstCell(List<String> images) async {
      await t.pumpWidget(
        wrap(
          DiaryFeedTile(
            fields: CardFields.all,
            diary: diary(images: images),
          ),
        ),
      );
      final rect = t.getRect(find.byType(DiaryMediaCell).first);
      expect(
        rect.top,
        greaterThan(t.getRect(find.byType(DiaryPreviewText)).bottom),
      );
      return rect;
    }

    // 单张不再挂右侧，两张不再半宽铺满：格子与三张等大
    final single = await firstCell(const ['0.jpg']);
    final pair = await firstCell(const ['0.jpg', '1.jpg']);
    final triple = await firstCell(const ['0.jpg', '1.jpg', '2.jpg']);
    expect(single.width, closeTo(triple.width, 0.01));
    expect(pair.width, closeTo(triple.width, 0.01));
    expect(single.size, pair.size);
    expect(single.height, lessThanOrEqualTo(76));
  });

  testWidgets('photo-only feed cards use the same grid instead of filling', (
    t,
  ) async {
    for (final count in [1, 2, 3]) {
      await t.pumpWidget(
        wrap(
          DiaryFeedTile(
            fields: CardFields.all,
            diary: diary(
              text: '',
              images: List.generate(count, (index) => '$index.jpg'),
            ),
          ),
        ),
      );
      final tileRect = t.getRect(find.byType(DiaryFeedTile));
      // margin 15 + padding 13 on each side => inner width = tileWidth - 56
      final expectedInnerWidth = tileRect.width - 56;
      final cells = find.byType(DiaryMediaCell);
      expect(cells, findsNWidgets(count));
      final first = t.getRect(cells.first);
      expect(first.width, closeTo((expectedInnerWidth - 12) / 3, 0.01));
      expect(first.height, lessThanOrEqualTo(76));
      if (count > 1) {
        final second = t.getRect(cells.at(1));
        expect(second.left - first.right, closeTo(6, 0.01));
        expect(first.size, second.size);
        expect(first.top, second.top);
      }
    }
  });

  testWidgets('more than three media cells collapse into a +N overlay', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(
            images: const ['1.jpg', '2.jpg', '3.jpg', '4.jpg', '5.jpg'],
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.text('+2'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(3));
  });

  testWidgets('audio stays visible next to timestamp alongside images', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(images: const ['1.jpg'], audios: const ['a.m4a']),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.byIcon(LucideIcons.mic), findsOneWidget);
    expect(find.byType(DiaryMediaCell), findsOneWidget);
  });

  testWidgets('the shown timestamp follows the sort key', (t) async {
    final d = diarySummaryFromDiary(
      Diary(
        id: 'x',
        content: TiptapContent.wrapPlainText('body'),
        contentText: 'body',
        time: DateTime(2026, 7, 1, 9, 15),
        lastModified: DateTime(2026, 8, 20, 21, 30),
        show: true,
        mood: null,
        imageName: const [],
        audioName: const [],
        videoName: const [],
        type: DiaryType.tiptap.value,
      ),
    );

    await t.pumpWidget(
      wrap(DiaryFeedTile(fields: CardFields.all, diary: d, sort: .timeDesc)),
    );
    expect(find.textContaining('7/1', findRichText: true), findsOneWidget);

    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: d,
          sort: .lastModifiedDesc,
        ),
      ),
    );
    expect(find.textContaining('8/20', findRichText: true), findsOneWidget);
  });

  testWidgets('video takes the first cell and carries a video mark', (t) async {
    await t.pumpWidget(
      wrap(
        DiaryFeedTile(
          fields: CardFields.all,
          diary: diary(videos: const ['video-1.mp4'], images: const ['1.jpg']),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.byIcon(LucideIcons.video), findsOneWidget);
    expect(
      t.widget<DiaryMediaCell>(find.byType(DiaryMediaCell).first).media.isVideo,
      isTrue,
    );
  });
}
