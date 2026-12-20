import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_theme/moodiary_theme.dart';

Uint8List solidRgba(int r, int g, int b, {int count = 64 * 64}) {
  final bytes = Uint8List(count * 4);
  for (var i = 0; i < count; i++) {
    bytes[i * 4] = r;
    bytes[i * 4 + 1] = g;
    bytes[i * 4 + 2] = b;
    bytes[i * 4 + 3] = 255;
  }
  return bytes;
}

void main() {
  group('SceneTone 兜底', () {
    test('空/非法字节流回退参考无图默认值', () {
      expect(SceneTone.fromRgbaBytes(Uint8List(0)).hasDominant, isFalse);
      expect(SceneTone.fromRgbaBytes(Uint8List(3)).hasDominant, isFalse);

      const fallback = SceneTone.fallback;
      expect(fallback.hasDominant, isFalse);
      expect(fallback.glassAlphaForMask(0), 0.18);
      expect(fallback.glassAlphaForMask(1), 0.18);
      expect(
        fallback.cardFillColor,
        const Color.fromRGBO(232, 236, 243, 0.08),
      );
      expect(
        fallback.cardBorderColor,
        const Color.fromRGBO(255, 255, 255, 0.12),
      );
      expect(fallback.cardShadowColor, const Color.fromRGBO(0, 0, 0, 0.30));
      expect(fallback.isDarkForMask(0.42), isTrue);
    });

    test('透明/近白/近黑像素不参与主色', () {
      final bytes = Uint8List(16 * 4);
      for (var i = 0; i < 16; i++) {
        bytes[i * 4] = 255;
        bytes[i * 4 + 1] = 255;
        bytes[i * 4 + 2] = 255;
        bytes[i * 4 + 3] = 255;
      }
      expect(SceneTone.fromRgbaBytes(bytes).hasDominant, isFalse);
    });
  });

  group('SceneTone 取色（对齐参考 glassTheme / getCardStyleFromImage）', () {
    test('参考定稿色 41,88,94：主色量化、玻璃取色、暗主色分支', () {
      final tone = SceneTone.fromRgbaBytes(solidRgba(41, 88, 94));
      expect(tone.hasDominant, isTrue);
      // 16 级量化：41→48，88→96，94→96。
      expect((tone.dominantR, tone.dominantG, tone.dominantB), (48, 96, 96));
      expect(tone.dominantIsDark, isTrue);
      // 图片色相只混入 15%，其余为中性冷灰基色：约 rgb(32, 42, 50)。
      expect(tone.tintR, closeTo(32, 1));
      expect(tone.tintG, closeTo(42, 1));
      expect(tone.tintB, closeTo(50, 1));
      // 暗主色：中性冷白底 alpha 0.10、白描边 alpha 0.14、中性黑阴影 0.30。
      expect(tone.cardFillColor, const Color.fromRGBO(232, 236, 243, 0.10));
      expect(
        tone.cardBorderColor,
        const Color.fromRGBO(255, 255, 255, 0.14),
      );
      expect(tone.cardShadowColor, const Color.fromRGBO(0, 0, 0, 0.30));
    });

    test('亮主色：底色 alpha 0.08、描边 alpha 0.12', () {
      final tone = SceneTone.fromRgbaBytes(solidRgba(230, 220, 190));
      expect(tone.hasDominant, isTrue);
      expect(tone.dominantIsDark, isFalse);
      expect(tone.cardFillColor.a, closeTo(0.08, 1e-6));
      expect(tone.cardBorderColor.a, closeTo(0.12, 1e-6));
      expect(tone.cardShadowColor, const Color.fromRGBO(0, 0, 0, 0.30));
    });

    test('glassAlpha 公式与上下限', () {
      SceneTone tone(double lum) => SceneTone(
        hasDominant: true,
        dominantR: 100,
        dominantG: 100,
        dominantB: 100,
        tintR: 41,
        tintG: 88,
        tintB: 94,
        meanLinearLuminance: lum,
      );

      expect(tone(0.104).glassAlphaForMask(0), closeTo(0.18, 1e-6));
      // 遮罩半黑后显示亮度按 (1-mask)^2.2 衰减，落到下限 0.12。
      expect(tone(0.104).glassAlphaForMask(0.5), closeTo(0.12, 1e-6));
      expect(tone(0.25).glassAlphaForMask(0), closeTo(0.3552, 1e-4));
      // 极亮图撞上限 0.40。
      expect(tone(0.40).glassAlphaForMask(0), closeTo(0.40, 1e-6));
    });

    test('遮罩影响玻璃底不透明度：越黑越透', () {
      final tone = SceneTone.fromRgbaBytes(solidRgba(120, 160, 200));
      expect(
        tone.glassAlphaForMask(0.1),
        greaterThan(tone.glassAlphaForMask(0.8)),
      );
    });

    test('状态栏明暗按遮罩后的显示亮度判定', () {
      // 纯白主色：不遮时是亮底（深色图标），重遮罩后变暗底（浅色图标）。
      const white = SceneTone(
        hasDominant: true,
        dominantR: 255,
        dominantG: 255,
        dominantB: 255,
        tintR: 41,
        tintG: 88,
        tintB: 94,
        meanLinearLuminance: 1,
      );
      expect(white.dominantIsDark, isFalse);
      expect(white.isDarkForMask(0.42), isFalse);
      expect(white.isDarkForMask(0.8), isTrue);
    });
  });

  group('SceneTone 序列化', () {
    test('encode / tryDecode 往返一致', () {
      final source = SceneTone.fromRgbaBytes(solidRgba(41, 88, 94));
      final decoded = SceneTone.tryDecode(source.encode())!;
      expect(decoded.hasDominant, isTrue);
      expect(
        (decoded.dominantR, decoded.dominantG, decoded.dominantB),
        (source.dominantR, source.dominantG, source.dominantB),
      );
      expect(
        (decoded.tintR, decoded.tintG, decoded.tintB),
        (source.tintR, source.tintG, source.tintB),
      );
      expect(
        decoded.meanLinearLuminance,
        closeTo(source.meanLinearLuminance, 1e-9),
      );
    });

    test('损坏/缺字段 JSON 返回 null', () {
      expect(SceneTone.tryDecode(''), isNull);
      expect(SceneTone.tryDecode('not-json'), isNull);
      expect(SceneTone.tryDecode('{"v":1}'), isNull);
      expect(
        SceneTone.tryDecode(
          '{"v":1,"hasDominant":true,"dr":1,"dg":2,"db":3,"tr":4,"tg":5,"tb":6}',
        ),
        isNull,
      );
    });
  });
}
