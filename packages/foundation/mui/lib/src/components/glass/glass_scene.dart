import 'dart:ui' show ColorFilter, ImageFilter;

import 'package:mui/mui.dart';

/// 场景模式浮层的背景滤镜：`blur(sigma) + saturate(saturation)`，
/// 对应参考项目 `backdrop-filter: blur(...) saturate(...)`。
ImageFilter mGlassBackdropFilter({
  required double blur,
  double saturation = 1.0,
}) {
  final sigma = blur > 0 ? blur : 0.01;
  final base = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
  if ((saturation - 1.0).abs() < 1e-6) return base;
  final inv = 1.0 - saturation;
  final r = 0.2126 * inv;
  final g = 0.7152 * inv;
  final b = 0.0722 * inv;
  return ImageFilter.compose(
    outer: ColorFilter.matrix(<double>[
      r + saturation, g, b, 0, 0,
      r, g + saturation, b, 0, 0,
      r, g, b + saturation, 0, 0,
      0, 0, 0, 1, 0,
    ]),
    inner: base,
  );
}

/// 左上角柔和高光：参考 `radial-gradient(120% 100% at 0% 0%, rgba(255,255,255,0.12), transparent 70%)`。
class MGlassCornerHighlight extends StatelessWidget {
  const MGlassCornerHighlight({super.key});

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.topLeft,
          radius: 1.2,
          colors: [
            Color.fromRGBO(255, 255, 255, 0.12),
            Color.fromRGBO(255, 255, 255, 0),
          ],
          stops: [0, 0.7],
        ),
      ),
    ),
  );
}
