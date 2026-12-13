import 'dart:async';
import 'dart:io';

import 'package:moodiary_platform/moodiary_platform.dart' show DeviceInfoPlugin;
import 'package:moodiary_utils/moodiary_utils.dart'
    show VideoHeader, readVideoHeader;
import 'package:mui/mui.dart';
import 'package:video_player/video_player.dart';

class VideoPlayerPluginPort implements VideoPlaybackPort {
  VideoPlayerPluginPort(this.source) {
    _controller = switch (source) {
      VideoFileSource(:final path) => VideoPlayerController.file(File(path)),
      VideoNetworkSource(:final uri) => VideoPlayerController.networkUrl(uri),
    };
    _controller.addListener(_emit);
  }

  final VideoSource source;
  late final VideoPlayerController _controller;
  final _out = StreamController<VideoPortSnapshot>.broadcast();

  /// 文件头里的编码尺寸和旋转角，用来补全插件报空的尺寸。
  ///
  /// video_player 只在初始化事件里报一次尺寸。播放器就绪早于解码器报出首帧格式时
  /// 那次是 0×0，旋转角也跟着丢，且之后不再更新。
  VideoHeader? _header;

  bool _closed = false;

  /// 插件这次没报出尺寸，要用文件头补。
  bool get _usesHeader =>
      _controller.value.size.width <= 0 || _controller.value.size.height <= 0;

  Widget buildSurface() {
    final player = VideoPlayer(_controller);
    // 插件丢掉的旋转角在这里补上；插件自己报出尺寸时它已经转过了
    final quarterTurns = _usesHeader ? (_header?.rotation ?? 0) ~/ 90 : 0;
    return quarterTurns == 0
        ? player
        : RotatedBox(quarterTurns: quarterTurns, child: player);
  }

  void _emit() {
    if (_closed) return;
    _out.add(snapshot);
  }

  @override
  Stream<VideoPortSnapshot> get snapshots => _out.stream;

  @override
  VideoPortSnapshot get snapshot {
    final v = _controller.value, header = _usesHeader ? _header : null;
    return VideoPortSnapshot(
      isInitialized: v.isInitialized,
      isPlaying: v.isPlaying,
      isBuffering: v.isBuffering,
      isCompleted: v.isCompleted,
      position: v.position,
      duration: v.duration,
      width: header?.width ?? v.size.width.round(),
      height: header?.height ?? v.size.height.round(),
      // rotationDegrees 必须原样带出：value.size/aspectRatio 不应用它，Android textureView 给的是编码朝向
      rotationDegrees: header?.rotation ?? v.rotationCorrection,
      errorMessage: v.hasError
          ? (v.errorDescription ?? 'unknown player error')
          : null,
    );
  }

  /// 解码画面是否停在编码朝向、需要 Flutter 这边转。
  ///
  /// Android 10 起引擎用 ImageReader 承接解码输出，拿到的是编码朝向；更早的系统（以及
  /// 华为的 Android 10，硬件缓冲有缺陷）走 SurfaceTexture，画面已经由平台转正。
  /// iOS / macOS 的插件自己处理朝向。
  static Future<bool>? _codedTexture;

  static Future<bool> _textureStaysCoded() => _codedTexture ??= () async {
    if (!Platform.isAndroid) return false;
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      return info.version.sdkInt >= 29 &&
          !(info.version.sdkInt == 29 &&
              info.manufacturer.toUpperCase() == 'HUAWEI');
    } catch (_) {
      return true;
    }
  }();

  @override
  Future<void> initialize() async {
    if (source case VideoFileSource(:final path)) {
      // 赶在插件报出初始化事件之前读好，第一帧快照就是补全的
      _header = await _effectiveHeader(path);
    }
    if (_closed) return;
    await _controller.initialize();
  }

  /// 文件头里的编码尺寸和旋转角，已按平台换算；读不出来时为 null。
  static Future<VideoHeader?> _effectiveHeader(String path) async {
    try {
      final header = await readVideoHeader(path);
      if (header == null || await _textureStaysCoded()) return header;
      // 平台已经把画面转正：不再要求旋转，只把宽高换成显示宽高
      final turned = header.rotation % 180 == 90;
      return (
        width: turned ? header.height : header.width,
        height: turned ? header.width : header.height,
        rotation: 0,
      );
    } catch (_) {
      // 读不出文件头不影响播放，退回插件自己报的尺寸
      return null;
    }
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seekTo(Duration position) => _controller.seekTo(position);

  @override
  Future<void> setVolume(double volume) => _controller.setVolume(volume);

  @override
  Future<void> setPlaybackSpeed(double speed) =>
      _controller.setPlaybackSpeed(speed);

  @override
  Future<void> setLooping(bool looping) => _controller.setLooping(looping);

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _controller.removeListener(_emit);
    await _out.close();
    await _controller.dispose();
  }
}

VideoPlaybackPort createVideoPlaybackPort(VideoSource source) =>
    VideoPlayerPluginPort(source);

Widget buildVideoSurface(VideoPlaybackPort port) =>
    (port as VideoPlayerPluginPort).buildSurface();
