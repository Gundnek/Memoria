// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';

import 'package:fast_image/fast_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tiptap/flutter_tiptap.dart' as ft;
import 'package:moodiary_components/moodiary_components.dart' as components;
import 'package:moodiary_editor/moodiary_editor.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:mui/mui.dart';

import 'support/settle.dart';

final _schema = ft.Schema.standard();
const _surface = Key('video-surface');
const _name = 'video-0199e6c0-1234-7abc-8def-0123456789ab.mp4';

String _document(List<ft.Node> nodes) =>
    jsonEncode(_schema.node('doc', attrs: {'v': 2}, content: nodes).toJson());

ft.Node _video() => _schema.node('video', attrs: {'src': _name, 'name': null});

FastImageProbe _header({int width = 720, int height = 1280}) => FastImageProbe(
  format: FastImageFormat.jpeg,
  width: width,
  height: height,
  progressive: false,
  regionDecodable: false,
);

({String path, String mime}) _resolve(String name, {bool poster = false}) =>
    poster
    ? (path: '/$name.jpg', mime: 'image/jpeg')
    : (path: '/$name', mime: 'video/mp4');

/// 模拟部分 Android 机型：初始化事件里尺寸无效，之后也不再上报。
class _Port implements VideoPlaybackPort {
  _Port({this.width = 0, this.height = 0, this.rotation = 90});
  final int width, height, rotation;
  final _snapshots = StreamController<VideoPortSnapshot>.broadcast(sync: true);

  @override
  Stream<VideoPortSnapshot> get snapshots => _snapshots.stream;

  @override
  late final VideoPortSnapshot snapshot = VideoPortSnapshot(
    isInitialized: true,
    isPlaying: false,
    isBuffering: false,
    isCompleted: false,
    position: Duration.zero,
    duration: const Duration(seconds: 5),
    width: width,
    height: height,
    rotationDegrees: rotation,
    errorMessage: null,
  );

  @override
  Future<void> initialize() async => _snapshots.add(snapshot);
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setLooping(bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  Future<void> dispose() => _snapshots.close();
}

Widget _editor(MoodiaryEditorHost host) => ProviderScope(
  retry: (_, _) => null,
  overrides: [
    components.videoSurfaceBuilderProvider.overrideWithValue(
      (_) => const SizedBox.expand(key: _surface),
    ),
    components.videoAmbientPortFactoryProvider.overrideWithValue(
      () => const {},
    ),
  ],
  child: TranslationProvider(
    child: MaterialApp(
      theme: buildMuiTheme(brightness: Brightness.light),
      localizationsDelegates: const [
        ...GlobalMaterialLocalizations.delegates,
        GlobalMuiLocalizations.delegate,
      ],
      builder: (context, child) => MaterialUiCompatibilityBridge(child: child!),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: 600,
            child: ft.TiptapEditor(
              controller: host.editor,
              scrollController: host.scroll,
              readOnly: host.readOnly,
              nodeViews: host.nodeViews,
              nodeHeightEstimator: host.estimateNodeHeight,
            ),
          ),
        ),
      ),
    ),
  ),
);

/// 竖屏视频按自己的比例铺满卡片：卡片和画面都是 9:16，宽度撑满一行。
void _expectPortrait(WidgetTester tester) {
  final surface = tester.getSize(find.byKey(_surface));
  expect(surface.height / surface.width, closeTo(16 / 9, 1e-6));
  // 最近的 ClipRRect 就是视频卡片本身
  final card = tester.getSize(
    find
        .ancestor(of: find.byKey(_surface), matching: find.byType(ClipRRect))
        .at(0),
  );
  expect(card.height / card.width, closeTo(16 / 9, 1e-6));
  expect(card.width, moreOrLessEquals(surface.width));
  expect(card.height, moreOrLessEquals(surface.height));
}

void main() {
  testWidgets('打开文档时先读视频文件头，高度估算不再写死 16:9', (tester) async {
    final pending = Completer<double?>();
    var probes = 0;
    final node = _video();
    final host = MoodiaryEditorHost(
      MoodiaryEditor(
        initialContent: _document([node]),
        readOnly: true,
        mediaResolver: (name, {poster = false}) async =>
            _resolve(name, poster: poster),
      ),
      videoAspect: (_) => pending.future,
      imageProbe: ({required filePath}) async {
        probes++;
        return _header();
      },
    );
    addTearDown(host.dispose);
    // 文件头还没读到：先按横屏估
    expect(host.estimateNodeHeight(node, 300), closeTo(300 * 9 / 16, 1e-9));
    pending.complete(9 / 16);
    await tester.pump();
    expect(host.estimateNodeHeight(node, 300), closeTo(300 * 16 / 9, 1e-9));
    // 文件头读得出，就不用再去读封面
    expect(probes, 0);
  });

  testWidgets('视频文件头读不出来时退回封面：播放器报不出尺寸也按封面的 9:16 排版', (tester) async {
    var probes = 0;
    final host = MoodiaryEditorHost(
      MoodiaryEditor(
        initialContent: _document([_schema.node('paragraph')]),
        mediaResolver: (name, {poster = false}) async =>
            _resolve(name, poster: poster),
      ),
      videoPortFactory: (_) => _Port(),
      videoAspect: (_) async => null,
      imageProbe: ({required filePath}) async {
        probes++;
        return _header();
      },
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      host.dispose();
    });
    await tester.pumpWidget(_editor(host));
    await settleEditor(tester);
    await host.exec(EditorCommand.insertVideo, {'name': _name});
    await settleEditor(tester);
    _expectPortrait(tester);
    final node = host.editor.state.doc.child(0);
    expect(node.type, 'video');
    expect(host.estimateNodeHeight(node, 300), closeTo(300 * 16 / 9, 1e-9));
    // 文档预探测和播放器初始化要的是同一个值，封面只读一次
    expect(probes, 1);
  });

  testWidgets('播放器报出有效尺寸时以播放器为准，迟到的封面盖不回去', (tester) async {
    final pending = Completer<FastImageProbe>();
    var probes = 0;
    final node = _video();
    final host = MoodiaryEditorHost(
      MoodiaryEditor(
        initialContent: _document([node]),
        readOnly: true,
        mediaResolver: (name, {poster = false}) async =>
            _resolve(name, poster: poster),
      ),
      // 横屏视频，封面却量成了竖屏
      videoPortFactory: (_) => _Port(width: 1280, height: 720, rotation: 0),
      videoAspect: (_) async => null,
      imageProbe: ({required filePath}) {
        probes++;
        return pending.future;
      },
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      host.dispose();
    });
    await tester.pumpWidget(_editor(host));
    await settleEditor(tester);
    expect(find.byKey(_surface), findsOneWidget);
    expect(_aspect(tester), closeTo(16 / 9, 1e-6));
    expect(host.estimateNodeHeight(node, 300), closeTo(300 * 9 / 16, 1e-9));
    // 封面比播放器晚到：不能把已经量准的值改回竖屏
    pending.complete(_header());
    await settleEditor(tester);
    expect(_aspect(tester), closeTo(16 / 9, 1e-6));
    expect(host.estimateNodeHeight(node, 300), closeTo(300 * 9 / 16, 1e-9));
    // 文档预探测和播放器初始化要的是同一个值，封面只读一次
    expect(probes, 1);
  });
}

/// 画面的宽高比（宽 / 高）。
double _aspect(WidgetTester tester) {
  final surface = tester.getSize(find.byKey(_surface));
  return surface.width / surface.height;
}
