import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;

/// 参考项目 `glassTheme.ts` 的定稿常量：默认青灰玻璃底与亮度基准。
const double _refLuminance = 0.104;
const double _refGlassAlpha = 0.18;
const double _targetSaturation = 0.39;
const double _targetLightness = 0.26;

const double _minGlassAlpha = 0.12;
const double _maxGlassAlpha = 0.40;

const int _fallbackTintR = 41;
const int _fallbackTintG = 88;
const int _fallbackTintB = 94;

double _clamp(double v, double lo, double hi) => math.min(hi, math.max(lo, v));

double _displayLuminance(num v) => math.pow(v / 255, 2.2).toDouble();

/// 参考 `getLuminance`：WCAG 相对亮度，用来判断主色明暗。
double _relativeLuminance(int r, int g, int b) {
  double channel(int v) {
    final s = v / 255;
    return s <= 0.03928
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b);
}

/// HSL -> RGB，h ∈ [0, 360)，s / l ∈ [0, 1]。
(int, int, int) _hslToRgb(double h, double s, double l) {
  final c = (1 - (2 * l - 1).abs()) * s;
  final x = c * (1 - (((h / 60) % 2) - 1).abs());
  final m = l - c / 2;
  final (r1, g1, b1) = switch (h) {
    < 60 => (c, x, 0.0),
    < 120 => (x, c, 0.0),
    < 180 => (0.0, c, x),
    < 240 => (0.0, x, c),
    < 300 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  int toByte(double v) => ((v + m) * 255).round().clamp(0, 255);
  return (toByte(r1), toByte(g1), toByte(b1));
}

/// RGB -> HSL，h ∈ [0, 360)，s / l ∈ [0, 1]。
(double, double, double) _rgbToHsl(int r, int g, int b) {
  final rf = r / 255;
  final gf = g / 255;
  final bf = b / 255;
  final max = math.max(rf, math.max(gf, bf));
  final min = math.min(rf, math.min(gf, bf));
  final l = (max + min) / 2;
  final d = max - min;
  if (d == 0) return (0, 0, l);
  final s = d / (1 - (2 * l - 1).abs());
  final double h;
  if (max == rf) {
    h = ((gf - bf) / d) % 6;
  } else if (max == gf) {
    h = (bf - rf) / d + 2;
  } else {
    h = (rf - gf) / d + 4;
  }
  return ((h * 60 + 360) % 360, s, l);
}

/// 参考 `adjustColorForCard`：从主色推导卡片/描边的半透明色。
Color _adjustCardColor(
  int r,
  int g,
  int b, {
  required double alpha,
  required double saturationBoost,
  required double lightnessBoost,
}) {
  final (h, s, l) = _rgbToHsl(r, g, b);
  final adjustedS = math.min(1.0, s * (1 - saturationBoost));
  final adjustedL = math.min(0.92, l + (1 - l) * lightnessBoost);
  final (rr, gg, bb) = _hslToRgb(h, adjustedS, adjustedL);
  return Color.fromRGBO(rr, gg, bb, alpha);
}

/// 从背景图采样得到的取色结果，随参数一起缓存进 KV，首帧稳定不闪。
class SceneTone {
  const SceneTone({
    required this.hasDominant,
    required this.dominantR,
    required this.dominantG,
    required this.dominantB,
    required this.tintR,
    required this.tintG,
    required this.tintB,
    required this.meanLinearLuminance,
  });

  /// 采样失败/无数据时的兜底：参考项目无图默认色 + 定稿青灰玻璃底。
  static const SceneTone fallback = SceneTone(
    hasDominant: false,
    dominantR: 217,
    dominantG: 217,
    dominantB: 217,
    tintR: _fallbackTintR,
    tintG: _fallbackTintG,
    tintB: _fallbackTintB,
    meanLinearLuminance: _refLuminance,
  );

  /// 是否成功取到代表色；false 时卡片/玻璃走参考的无图默认样式。
  final bool hasDominant;

  /// 量化后的背景代表色（参考 `extractImageColors` 的 dominantColor）。
  final int dominantR;
  final int dominantG;
  final int dominantB;

  /// 玻璃底取色（参考 `glassTheme.ts` 的 `--accent-rgb`）。
  final int tintR;
  final int tintG;
  final int tintB;

  /// 整图在全不透明（无遮罩）时叠在黑底上的平均显示亮度。
  final double meanLinearLuminance;

  /// 主色的 WCAG 相对亮度（参考 `useImageColor.isDark` 用）。
  double get dominantLuminance =>
      _relativeLuminance(dominantR, dominantG, dominantB);

  /// 卡片底色/描边按“主色明暗”二选一（参考 `getCardStyleFromImage`）。
  bool get dominantIsDark => dominantLuminance < 0.5;

  /// 状态栏/系统栏是否用浅色图标：按“主色经遮罩压暗后的显示亮度”判定。
  bool isDarkForMask(double maskOpacity) {
    if (!hasDominant) return true;
    final imageOpacity = _clamp(1 - maskOpacity, 0, 1);
    return dominantLuminance * imageOpacity < 0.5;
  }

  /// 玻璃底 alpha：参考 `glassTheme.ts` 公式，随遮罩后的显示亮度在 0.12–0.40 自适应。
  double glassAlphaForMask(double maskOpacity) {
    if (!hasDominant) return _refGlassAlpha;
    final imageOpacity = _clamp(1 - maskOpacity, 0, 1);
    final displayed =
        meanLinearLuminance * math.pow(imageOpacity, 2.2).toDouble();
    return _clamp(
      _refGlassAlpha + 1.2 * (displayed - _refLuminance),
      _minGlassAlpha,
      _maxGlassAlpha,
    );
  }

  /// 浮层/底栏/抽屉的玻璃底色（不含 alpha，alpha 由 [glassAlphaForMask] 给出）。
  Color tintColorWithAlpha(double alpha) =>
      Color.fromRGBO(tintR, tintG, tintB, alpha);

  /// 滚动卡片底色：参考 `getCardStyleFromImage`（暗主色 0.10 / 亮主色 0.08）。
  Color get cardFillColor => hasDominant
      ? _adjustCardColor(
          dominantR,
          dominantG,
          dominantB,
          alpha: dominantIsDark ? 0.10 : 0.08,
          saturationBoost: 0.15,
          lightnessBoost: 0.15,
        )
      : const Color.fromRGBO(217, 217, 217, 0.07);

  /// 卡片细边：同一色相提亮、alpha 0.12 / 0.10。
  Color get cardBorderColor => hasDominant
      ? _adjustCardColor(
          dominantR,
          dominantG,
          dominantB,
          alpha: dominantIsDark ? 0.12 : 0.10,
          saturationBoost: 0.05,
          lightnessBoost: 0.25,
        )
      : const Color.fromRGBO(255, 255, 255, 0.08);

  /// 卡片暗影颜色：主色压暗到 40% 再取 0.35 alpha（参考 `shadowColor`）。
  Color get cardShadowColor => hasDominant
      ? Color.fromRGBO(
          (dominantR * 0.4).round(),
          (dominantG * 0.4).round(),
          (dominantB * 0.4).round(),
          0.35,
        )
      : const Color.fromRGBO(0, 0, 0, 0.25);

  /// 从 RGBA 字节流（如 64×64 缩略图）计算取色结果，纯函数、可单测。
  ///
  /// 主色：每 4 个像素取 1 个，跳过透明与近白/近黑，按 16 级量化后取最高频色；
  /// 玻璃取色：全图像素按参考 `glassTheme.ts` 的饱和度加权圆均值计算。
  factory SceneTone.fromRgbaBytes(Uint8List rgba) {
    if (rgba.isEmpty || rgba.length % 4 != 0) return fallback;

    final counts = <int, int>{};
    final colors = <int, (int, int, int)>{};

    var x = 0.0;
    var y = 0.0;
    var weight = 0.0;
    var satSum = 0.0;
    var satCount = 0;
    var lumSum = 0.0;
    var pixelCount = 0;

    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final a = rgba[i + 3];

      final (h, s, l) = _rgbToHsl(r, g, b);
      final w = s * s * (1 - (2 * l - 1).abs());
      final rad = h * math.pi / 180;
      x += math.cos(rad) * w;
      y += math.sin(rad) * w;
      weight += w;
      if (l > 0.1 && l < 0.9) {
        satSum += s;
        satCount++;
      }
      lumSum +=
          0.2126 * _displayLuminance(r) +
          0.7152 * _displayLuminance(g) +
          0.0722 * _displayLuminance(b);
      pixelCount++;

      // 主色采样：reference 每 4 个像素取 1 个（外层 i 自增 16）。
      if (i % 16 != 0) continue;
      if (a < 128) continue;
      if (r > 250 && g > 250 && b > 250) continue;
      if (r < 10 && g < 10 && b < 10) continue;
      final qr = (r / 16).round() * 16;
      final qg = (g / 16).round() * 16;
      final qb = (b / 16).round() * 16;
      final key = (qr << 16) | (qg << 8) | qb;
      counts[key] = (counts[key] ?? 0) + 1;
      colors[key] = (qr, qg, qb);
    }

    if (counts.isEmpty || pixelCount == 0) return fallback;

    // 最高频色；同票保留先出现的颜色。
    var bestKey = counts.keys.first;
    var bestCount = counts[bestKey]!;
    for (final entry in counts.entries) {
      if (entry.value > bestCount) {
        bestKey = entry.key;
        bestCount = entry.value;
      }
    }
    final (dr, dg, db) = colors[bestKey]!;

    final hue = weight > 1e-6
        ? ((math.atan2(y, x) * 180 / math.pi) + 360) % 360
        : 210.0;
    final meanSat = satCount > 0 ? satSum / satCount : 0.0;
    final tintSat =
        _targetSaturation * _clamp(meanSat / 0.2, 0.15, 1.0);
    final (tr, tg, tb) = _hslToRgb(hue, tintSat, _targetLightness);

    return SceneTone(
      hasDominant: true,
      dominantR: dr,
      dominantG: dg,
      dominantB: db,
      tintR: tr,
      tintG: tg,
      tintB: tb,
      meanLinearLuminance: lumSum / pixelCount,
    );
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'hasDominant': hasDominant,
    'dr': dominantR,
    'dg': dominantG,
    'db': dominantB,
    'tr': tintR,
    'tg': tintG,
    'tb': tintB,
    'lum': meanLinearLuminance,
  };

  String encode() => jsonEncode(toJson());

  /// 解析缓存的取色结果；任何字段缺失/非法都返回 null（调用方回退 [fallback]）。
  static SceneTone? tryDecode(String raw) {
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      int intOf(String key) {
        final v = decoded[key];
        if (v is! num || !v.isFinite) throw const FormatException();
        return v.round().clamp(0, 255);
      }

      final hasDominant = decoded['hasDominant'];
      final lum = decoded['lum'];
      if (hasDominant is! bool || lum is! num || !lum.isFinite) {
        return null;
      }
      return SceneTone(
        hasDominant: hasDominant,
        dominantR: intOf('dr'),
        dominantG: intOf('dg'),
        dominantB: intOf('db'),
        tintR: intOf('tr'),
        tintG: intOf('tg'),
        tintB: intOf('tb'),
        meanLinearLuminance: lum.toDouble().clamp(0.0, 1.0),
      );
    } on Object {
      return null;
    }
  }
}
