import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_utils/moodiary_utils.dart';

List<int> _u16(int value) => [(value >> 8) & 0xff, value & 0xff];

List<int> _u32(int value) => [
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

List<int> _box(String type, List<int> payload) => [
  ..._u32(8 + payload.length),
  ...type.codeUnits,
  ...payload,
];

// 矩阵的前两行：逆时针看，(1, 0) 是 0°，(0, 1) 是 90°，(-1, 0) 是 180°，(0, -1) 是 270°
List<int> _matrix(int a, int b) => [
  ..._u32(a < 0 ? 0xffff0000 : a << 16), // a
  ..._u32(b < 0 ? 0xffff0000 : b << 16), // b
  ..._u32(0), // u
  ..._u32(
    b > 0
        ? 0xffff0000
        : b < 0
        ? 0x10000
        : 0,
  ), // c = -b
  ..._u32(a), // d = a
  ..._u32(0), // v
  ..._u32(0), // x
  ..._u32(0), // y
  ..._u32(0x40000000), // w = 1
];

List<int> _tkhd({
  int version = 0,
  required List<int> matrix,
  int width = 720,
  int height = 1280,
}) => [
  version,
  0,
  0,
  0, // version + flags
  ...List.filled(version == 1 ? 32 : 20, 0), // 时间戳 / 轨道号 / 时长
  ...List.filled(16, 0), // 保留 + layer / alternate_group / volume
  ...matrix,
  ..._u32(width << 16), // width（显示尺寸，已换算）
  ..._u32(height << 16), // height
];

List<int> _stsd(int width, int height) => _box('stsd', [
  ..._u32(0),
  ..._u32(1), // version + flags, entry_count
  ..._u32(86),
  ...'avc1'.codeUnits, // sample entry
  ...List.filled(24, 0), // 保留 / data_reference_index / pre_defined
  ..._u16(width),
  ..._u16(height),
  ...List.filled(50, 0),
]);

List<int> _mdia({required bool video, List<int>? stsd}) => _box('mdia', [
  ..._box('mdhd', List.filled(24, 0)),
  ..._box('hdlr', [
    ..._u32(0),
    ..._u32(0),
    ...(video ? 'vide' : 'soun').codeUnits,
    ...List.filled(12, 0),
  ]),
  ..._box('minf', [
    ..._box('stbl', [...?stsd, ..._box('stts', List.filled(8, 0))]),
  ]),
]);

List<int> _trak({required bool video, List<int>? tkhd, List<int>? stsd}) =>
    _box('trak', [
      if (tkhd != null) ..._box('tkhd', tkhd),
      ..._mdia(video: video, stsd: stsd),
    ]);

List<int> _moov(List<List<int>> tracks) => _box('moov', [
  ..._box('mvhd', List.filled(100, 0)),
  ...tracks.expand((track) => track),
]);

List<int> _ftyp() => _box('ftyp', [
  ...'isom'.codeUnits,
  ..._u32(0x200),
  ...'isomiso2avc1mp41'.codeUnits,
]);

Future<String> _write(Directory dir, String name, List<int> bytes) async {
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('video_header_test');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  group('竖屏视频（横屏编码 + 旋转 90°）', () {
    test('读到编码宽高和旋转角，显示宽高比已换算', () async {
      final path = await _write(dir, 'a.mp4', [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(0, 1)),
            stsd: _stsd(1280, 720),
          ),
        ]),
        ..._box('mdat', List.filled(64, 0)),
      ]);
      expect(await readVideoHeader(path), (
        width: 1280,
        height: 720,
        rotation: 90,
      ));
      expect(await readVideoDisplayAspect(path), closeTo(720 / 1280, 1e-9));
    });

    test('moov 在文件末尾、前面是 64 位长度的 mdat 时也能读到', () async {
      final media = List.filled(300000, 0x5a);
      final path = await _write(dir, 'tail.mp4', [
        ..._ftyp(),
        ..._u32(1),
        ...'mdat'.codeUnits,
        ..._u32(0),
        ..._u32(8 + 8 + media.length), // largesize
        ...media,
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(0, 1)),
            stsd: _stsd(1920, 1080),
          ),
        ]),
      ]);
      expect(await readVideoHeader(path), (
        width: 1920,
        height: 1080,
        rotation: 90,
      ));
    });

    test('moov 的长度写 0（到文件末尾）时也能读到', () async {
      final moov = _moov([_trak(video: true, stsd: _stsd(1280, 720))]);
      final path = await _write(dir, 'zero.mp4', [
        ..._ftyp(),
        ..._u32(0),
        ...moov.sublist(4),
      ]);
      expect(await readVideoHeader(path), (
        width: 1280,
        height: 720,
        rotation: 0,
      ));
    });
  });

  group('旋转角', () {
    for (final (turns, a, b) in [
      (0, 1, 0),
      (1, 0, 1),
      (2, -1, 0),
      (3, 0, -1),
    ]) {
      test('矩阵 ($a, $b) 是 ${turns * 90}°', () async {
        final path = await _write(dir, 'r$turns.mp4', [
          ..._ftyp(),
          ..._moov([
            _trak(
              video: true,
              tkhd: _tkhd(matrix: _matrix(a, b)),
              stsd: _stsd(640, 480),
            ),
          ]),
        ]);
        expect((await readVideoHeader(path))?.rotation, turns * 90);
        expect(
          await readVideoDisplayAspect(path),
          closeTo(turns.isOdd ? 480 / 640 : 640 / 480, 1e-9),
        );
      });
    }

    test('tkhd 是 version 1 时矩阵位置后移 12 字节', () async {
      final path = await _write(dir, 'v1.mp4', [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(version: 1, matrix: _matrix(0, 1)),
            stsd: _stsd(1280, 720),
          ),
        ]),
      ]);
      expect((await readVideoHeader(path))?.rotation, 90);
    });

    test('没有 tkhd 时按不旋转处理', () async {
      final path = await _write(dir, 'notkhd.mp4', [
        ..._ftyp(),
        ..._moov([_trak(video: true, stsd: _stsd(1280, 720))]),
      ]);
      expect(await readVideoHeader(path), (
        width: 1280,
        height: 720,
        rotation: 0,
      ));
    });

    test('tkhd 比矩阵还短时按不旋转处理，不会读到后面的盒子', () async {
      final path = await _write(dir, 'shorttkhd.mp4', [
        ..._ftyp(),
        ..._moov([
          _box('trak', [
            ..._box('tkhd', List.filled(20, 0)),
            // 紧跟的盒子内容全是 1：越界读的话会被当成矩阵，算出 45° 再凑成 90°
            ..._box('free', List.filled(64, 1)),
            ..._mdia(video: true, stsd: _stsd(1280, 720)),
          ]),
        ]),
      ]);
      expect(await readVideoHeader(path), (
        width: 1280,
        height: 720,
        rotation: 0,
      ));
    });
  });

  group('轨道', () {
    test('音频轨道在前时取的是视频轨道', () async {
      final path = await _write(dir, 'audio-first.mp4', [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: false,
            tkhd: _tkhd(matrix: _matrix(0, 1)),
            stsd: _stsd(8, 8),
          ),
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(0, 1)),
            stsd: _stsd(1280, 720),
          ),
        ]),
      ]);
      expect(await readVideoHeader(path), (
        width: 1280,
        height: 720,
        rotation: 90,
      ));
    });

    test('没有视频轨道时返回 null', () async {
      final sound = await _write(dir, 'sound.mp4', [
        ..._ftyp(),
        ..._moov([_trak(video: false, stsd: _stsd(1280, 720))]),
      ]);
      expect(await readVideoHeader(sound), isNull);
      expect(await readVideoDisplayAspect(sound), isNull);
    });
  });

  group('竖拍编码（无旋转元数据）', () {
    test('编码尺寸就是竖的，宽高比不再换算', () async {
      final path = await _write(dir, 'coded-portrait.mp4', [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(1, 0), width: 1080, height: 1920),
            stsd: _stsd(1080, 1920),
          ),
        ]),
      ]);
      expect(await readVideoHeader(path), (
        width: 1080,
        height: 1920,
        rotation: 0,
      ));
      expect(await readVideoDisplayAspect(path), closeTo(1080 / 1920, 1e-9));
    });

    test('stsd 写 0×0 时退回 tkhd 的显示尺寸', () async {
      final path = await _write(dir, 'zero-stsd.mp4', [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(1, 0)),
            stsd: _stsd(0, 0),
          ),
        ]),
      ]);
      // _tkhd 的显示尺寸是 720×1280（竖），编码尺寸就是它本身
      expect(await readVideoHeader(path), (
        width: 720,
        height: 1280,
        rotation: 0,
      ));
    });

    test('stsd 写 0×0 且带旋转时，显示尺寸换回编码朝向', () async {
      final path = await _write(dir, 'zero-stsd-rot.mp4', [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(0, 1)),
            stsd: _stsd(0, 0),
          ),
        ]),
      ]);
      // 显示 720×1280 + 旋转 90° → 编码 1280×720
      expect(await readVideoHeader(path), (
        width: 1280,
        height: 720,
        rotation: 90,
      ));
    });

    test('没有 stsd 时也退回 tkhd 的显示尺寸', () async {
      final path = await _write(dir, 'nostsd.mp4', [
        ..._ftyp(),
        ..._moov([_trak(video: true, tkhd: _tkhd(matrix: _matrix(0, 1)))]),
      ]);
      expect(await readVideoHeader(path), (
        width: 1280,
        height: 720,
        rotation: 90,
      ));
    });

    test('tkhd 也是 0×0 时返回 null', () async {
      final path = await _write(dir, 'zero-both.mp4', [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(1, 0), width: 0, height: 0),
            stsd: _stsd(0, 0),
          ),
        ]),
      ]);
      expect(await readVideoHeader(path), isNull);
    });
  });

  group('读不出来', () {
    test('不是 ISO BMFF（如 WebM 的 EBML 头）时返回 null', () async {
      final path = await _write(dir, 'a.webm', [
        0x1a,
        0x45,
        0xdf,
        0xa3,
        0x9f,
        ...List.filled(200, 0),
      ]);
      expect(await readVideoHeader(path), isNull);
    });

    test('moov 被截断时返回 null', () async {
      final bytes = [
        ..._ftyp(),
        ..._moov([
          _trak(
            video: true,
            tkhd: _tkhd(matrix: _matrix(0, 1)),
            stsd: _stsd(1280, 720),
          ),
        ]),
      ];
      final path = await _write(
        dir,
        'cut.mp4',
        bytes.sublist(0, bytes.length - 40),
      );
      expect(await readVideoHeader(path), isNull);
    });

    test('长度字段比文件还大时返回 null，不会卡住', () async {
      final path = await _write(dir, 'huge.mp4', [
        ..._ftyp(),
        ..._u32(0x7fffffff),
        ...'moov'.codeUnits,
        ...List.filled(16, 0),
      ]);
      expect(await readVideoHeader(path), isNull);
    });

    test('空文件和不存在的文件返回 null', () async {
      final empty = await _write(dir, 'empty.mp4', []);
      expect(await readVideoHeader(empty), isNull);
      expect(await readVideoHeader('${dir.path}/missing.mp4'), isNull);
    });
  });
}
