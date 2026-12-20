import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_theme/moodiary_theme.dart';
import 'package:mui/mui.dart';

/// 场景背景解码前的兜底底色（接近纯黑）。
const Color _sceneBaseColor = Color.fromRGBO(11, 12, 14, 1);

/// 是否处于场景模式：KV 有背景文件名即视为启用（启动阶段已校验文件存在）。
final sceneBackgroundActiveProvider = Provider<bool>((ref) {
  final name = ref.watch(kvValueProvider(MoodiaryKVs.backgroundImage)).trim();
  return name.isNotEmpty;
});

/// 背景图绝对路径；未设置时为空串。
final sceneBackgroundPathProvider = Provider<String>((ref) {
  final name = ref.watch(kvValueProvider(MoodiaryKVs.backgroundImage)).trim();
  if (name.isEmpty) return '';
  return AppFiles.getRealPath('background', name);
});

/// 黑色遮罩 alpha（0.1–1.0，越大背景越暗）。
final sceneMaskOpacityProvider = Provider<double>((ref) {
  final value = ref.watch(kvValueProvider(MoodiaryKVs.backgroundMaskOpacity));
  return value.clamp(0.1, 1.0).toDouble();
});

/// 背景图自身模糊（0–20px）。
final sceneBackgroundBlurProvider = Provider<double>((ref) {
  final value = ref.watch(kvValueProvider(MoodiaryKVs.backgroundBlur));
  return value.clamp(0.0, 20.0).toDouble();
});

/// 背景取色缓存；缺失或损坏时回退参考默认值（青灰玻璃底 + 无图卡片色）。
final sceneToneProvider = Provider<SceneTone>((ref) {
  final raw = ref.watch(kvValueProvider(MoodiaryKVs.backgroundTone));
  return SceneTone.tryDecode(raw) ?? SceneTone.fallback;
});

/// 场景模式下状态栏/系统栏是否用浅色图标：按主色经遮罩后的显示亮度判定。
final sceneStatusBarDarkProvider = Provider<bool>((ref) {
  if (!ref.watch(sceneBackgroundActiveProvider)) return true;
  final tone = ref.watch(sceneToneProvider);
  final mask = ref.watch(sceneMaskOpacityProvider);
  return tone.isDarkForMask(mask);
});

/// App 级背景宿主：场景模式下把固定背景层垫在导航树下方；非场景直接返回原树。
class SceneBackdropHost extends ConsumerWidget {
  const SceneBackdropHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(sceneBackgroundActiveProvider)) return child;
    final path = ref.watch(sceneBackgroundPathProvider);
    final mask = ref.watch(sceneMaskOpacityProvider);
    final blur = ref.watch(sceneBackgroundBlurProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        SceneBackdrop(filePath: path, maskOpacity: mask, blur: blur),
        child,
      ],
    );
  }
}

/// 固定铺满视口的背景层：底部深色兜底 + `cover` 图（放大 1.05 遮模糊边缘）+ 黑罩。
class SceneBackdrop extends StatelessWidget {
  const SceneBackdrop({
    super.key,
    required this.filePath,
    required this.maskOpacity,
    required this.blur,
  });

  final String filePath;
  final double maskOpacity;
  final double blur;

  @override
  Widget build(BuildContext context) {
    Widget picture = Transform.scale(
      scale: 1.05,
      child: Image.file(
        File(filePath),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.expand(),
      ),
    );
    if (blur > 0) {
      picture = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: picture,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: _sceneBaseColor),
        ClipRect(child: picture),
        if (maskOpacity > 0)
          Positioned.fill(
            child: ColoredBox(color: Color.fromRGBO(0, 0, 0, maskOpacity)),
          ),
      ],
    );
  }
}
