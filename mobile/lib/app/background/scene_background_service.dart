import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_theme/moodiary_theme.dart';
import 'package:platform_image_converter/platform_image_converter.dart';

const int _maxBackgroundEdge = 2160;
const int _jpegQuality = 85;

/// 自定义背景导入/移除与取色采样。
///
/// 转码结果写入 `applicationSupport/background/bg_<millis>.jpg`，取色写入
/// `backgroundTone`；先写新文件再改 KV，最后删旧文件，避免中断后丢背景。
class SceneBackgroundService {
  const SceneBackgroundService();

  Future<void> importFromPath(String sourcePath) async {
    final bytes = await File(sourcePath).readAsBytes();
    final jpeg = await ImageConverter.convert(
      inputData: bytes,
      format: OutputFormat.jpeg,
      quality: _jpegQuality,
      resizeMode: const FitResizeMode(
        width: _maxBackgroundEdge,
        height: _maxBackgroundEdge,
      ),
    );
    final tone = await sampleTone(jpeg);
    final name = 'bg_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await Directory(AppFiles.backgroundDir).create(recursive: true);
    final target = File(AppFiles.getRealPath('background', name));
    await target.writeAsBytes(jpeg, flush: true);

    final oldName = MoodiaryKVs.backgroundImage.get() ?? '';
    MoodiaryKVs.backgroundImage.set(name);
    MoodiaryKVs.backgroundTone.set(tone.encode());
    if (oldName.isNotEmpty && oldName != name) {
      await AppFiles.deleteBackground(oldName);
    }
  }

  Future<void> remove() async {
    final oldName = MoodiaryKVs.backgroundImage.get() ?? '';
    MoodiaryKVs.backgroundImage.set('');
    MoodiaryKVs.backgroundTone.set('');
    if (oldName.isNotEmpty) {
      await AppFiles.deleteBackground(oldName);
    }
  }

  /// 解码为 64px 宽的缩略图采样取色；任何失败/异常都回退 [SceneTone.fallback]。
  Future<SceneTone> sampleTone(Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(bytes, targetWidth: 64);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return SceneTone.fallback;
      final rgba = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      return SceneTone.fromRgbaBytes(rgba);
    } on Object {
      return SceneTone.fallback;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }
}
