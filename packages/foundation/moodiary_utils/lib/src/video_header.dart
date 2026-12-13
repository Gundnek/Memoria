import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// ISO BMFF（MP4 / MOV）文件头里视频轨道的编码宽高与顺时针旋转角。
///
/// [width] / [height] 是编码朝向的像素数，没有按 [rotation]（0 / 90 / 180 / 270）换算。
typedef VideoHeader = ({int width, int height, int rotation});

/// 读视频文件头，返回视频轨道的编码宽高和旋转角。
///
/// 只读盒子头，不解码也不扫整个文件。宽高优先取采样表（`stsd`）里的编码尺寸；
/// 有些封装把它写成 0×0，这时退回轨道头（`tkhd`）的显示尺寸换回编码朝向。不是这种
/// 容器、找不到视频轨道、两处都读不出尺寸、文件读不了或数据损坏时返回 null。
Future<VideoHeader?> readVideoHeader(String path) async {
  RandomAccessFile? file;
  try {
    file = await File(path).open();
    return await _VideoHeaderReader(file).read();
  } catch (_) {
    // 打不开、读到一半读不了、数据损坏：一律当作读不出
    return null;
  } finally {
    try {
      await file?.close();
    } catch (_) {
      // 关句柄失败不影响结果
    }
  }
}

/// 视频的显示宽高比（已按旋转角换算）；读不出文件头时为 null。
Future<double?> readVideoDisplayAspect(String path) async {
  final header = await readVideoHeader(path);
  if (header == null) return null;
  final rotated = header.rotation % 180 == 90;
  final width = rotated ? header.height : header.width;
  final height = rotated ? header.width : header.height;
  return width / height;
}

class _VideoHeaderReader {
  _VideoHeaderReader(this._file);

  final RandomAccessFile _file;

  Future<VideoHeader?> read() async {
    final end = await _file.length();
    VideoHeader? video;
    await _walk(0, end, (type, body, boxEnd) async {
      if (type != 'moov') return false;
      await _walk(body, boxEnd, (type, body, boxEnd) async {
        if (type != 'trak') return false;
        final track = await _track(body, boxEnd);
        if (track == null) return false;
        video = track;
        return true;
      });
      return video != null;
    });
    return video;
  }

  /// 依次访问 [start, end) 里的子盒子；[visit] 返回 true 时停止并返回 true。
  Future<bool> _walk(
    int start,
    int end,
    Future<bool> Function(String type, int body, int boxEnd) visit,
  ) async {
    var offset = start;
    while (offset + 8 <= end) {
      await _file.setPosition(offset);
      final bytes = await _file.read(16);
      final head = ByteData.sublistView(bytes);
      if (bytes.length < 8) return false;
      var size = head.getUint32(0, Endian.big);
      final type = String.fromCharCodes(bytes, 4, 8);
      var header = 8;
      if (size == 1) {
        // largesize：64 位长度紧跟在类型后面
        if (bytes.length < 16) return false;
        size =
            head.getUint32(8, Endian.big) << 32 |
            head.getUint32(12, Endian.big);
        header = 16;
      } else if (size == 0) {
        // 长度写到文件末尾
        size = end - offset;
      }
      if (size < header || size > end - offset) return false;
      if (await visit(type, offset + header, offset + size)) return true;
      offset += size;
    }
    return false;
  }

  Future<VideoHeader?> _track(int start, int end) async {
    var rotation = 0, video = false;
    (int, int)? coded;
    (int, int) display = (0, 0);
    await _walk(start, end, (type, body, boxEnd) async {
      switch (type) {
        case 'tkhd':
          final tkhd = await _tkhd(body, boxEnd);
          rotation = tkhd.rotation;
          display = (tkhd.width, tkhd.height);
        case 'mdia':
          await _walk(body, boxEnd, (type, body, boxEnd) async {
            if (type == 'hdlr') {
              video = await _handlesVideo(body, boxEnd);
            } else if (type == 'minf') {
              await _walk(body, boxEnd, (type, body, boxEnd) async {
                if (type != 'stbl') return false;
                await _walk(body, boxEnd, (type, body, boxEnd) async {
                  if (type != 'stsd') return false;
                  coded = await _codedSize(body, boxEnd);
                  return true;
                });
                return false;
              });
            }
            return false;
          });
      }
      return false;
    });
    if (!video) return null;
    final size = coded;
    // 优先采样表里的编码宽高；有些封装把它写成 0×0，退回 tkhd 的显示尺寸换回编码朝向
    if (size != null && size.$1 > 0 && size.$2 > 0) {
      return (width: size.$1, height: size.$2, rotation: rotation);
    }
    if (display.$1 <= 0 || display.$2 <= 0) return null;
    final turned = rotation % 180 == 90;
    return (
      width: turned ? display.$2 : display.$1,
      height: turned ? display.$1 : display.$2,
      rotation: rotation,
    );
  }

  // tkhd：version + flags 4 字节；v0 的时间戳 / 轨道号 / 时长共 20 字节，v1 是 32 字节；
  // 随后保留 8 字节加 layer / alternate_group / volume 8 字节，然后是 3×3 矩阵，
  // 最后是 16.16 定点的显示宽高（已含矩阵，音频轨道为 0）。
  Future<({int rotation, int width, int height})> _tkhd(
    int body,
    int end,
  ) async {
    await _file.setPosition(body);
    // 不越出盒子，免得把后面的盒子内容当成矩阵 / 宽高
    final data = ByteData.sublistView(
      await _file.read(math.min(96, end - body)),
    );
    const none = (rotation: 0, width: 0, height: 0);
    if (data.lengthInBytes < 1) return none;
    final matrix = 4 + (data.getUint8(0) == 1 ? 32 : 20) + 16;
    if (data.lengthInBytes < matrix + 8) return none;
    // 矩阵左上角四个定点数里，前两个足以判定直角旋转
    final a = data.getInt32(matrix, Endian.big);
    final b = data.getInt32(matrix + 4, Endian.big);
    final degrees = math.atan2(b.toDouble(), a.toDouble()) * 180 / math.pi;
    final rotation = ((degrees / 90).round() % 4 + 4) % 4 * 90;
    if (data.lengthInBytes < matrix + 44) {
      return (rotation: rotation, width: 0, height: 0);
    }
    return (
      rotation: rotation,
      width: data.getUint32(matrix + 36, Endian.big) >> 16,
      height: data.getUint32(matrix + 40, Endian.big) >> 16,
    );
  }

  // hdlr：version + flags 4 字节，pre_defined 4 字节，然后是 handler_type。
  Future<bool> _handlesVideo(int body, int end) async {
    if (end - body < 12) return false;
    await _file.setPosition(body + 8);
    final type = await _file.read(4);
    return type.length == 4 && String.fromCharCodes(type) == 'vide';
  }

  // stsd：version + flags 4 字节，entry_count 4 字节，然后是第一个 sample entry：
  // 头 8 字节加 24 字节保留 / 预定义字段之后是 16 位的 width 和 height。
  Future<(int, int)?> _codedSize(int body, int end) async {
    if (end - body < 44) return null;
    await _file.setPosition(body);
    final data = ByteData.sublistView(await _file.read(44));
    if (data.lengthInBytes < 44 || data.getUint32(4, Endian.big) == 0) {
      return null;
    }
    return (data.getUint16(40, Endian.big), data.getUint16(42, Endian.big));
  }
}
