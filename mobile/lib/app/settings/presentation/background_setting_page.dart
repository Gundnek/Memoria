import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_mobile/app/background/scene_background.dart';
import 'package:moodiary_mobile/app/background/scene_background_service.dart';
import 'package:moodiary_mobile/app/picker/asset_picker.dart';
import 'package:moodiary_preferences/moodiary_preferences.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

const Color _previewBase = Color.fromRGBO(11, 12, 14, 1);

/// 背景与卡片设置页：选图/移除 + 不透明度 / 模糊度 / 卡片毛玻璃三条滑块。
class BackgroundSettingPage extends ConsumerStatefulWidget {
  const BackgroundSettingPage({super.key});

  @override
  ConsumerState<BackgroundSettingPage> createState() =>
      _BackgroundSettingPageState();
}

class _BackgroundSettingPageState extends ConsumerState<BackgroundSettingPage> {
  bool _busy = false;
  Timer? _bumpTimer;

  @override
  void dispose() {
    _bumpTimer?.cancel();
    super.dispose();
  }

  void _scheduleTheme({bool immediate = false}) {
    _bumpTimer?.cancel();
    if (immediate) {
      unawaited(_bumpTheme());
      return;
    }
    _bumpTimer = Timer(const Duration(milliseconds: 120), () {
      unawaited(_bumpTheme());
    });
  }

  Future<void> _bumpTheme() async {
    if (!mounted) return;
    await ref.read(appSettingsControllerProvider.notifier).bumpTheme();
  }

  Future<void> _pickImage() async {
    if (_busy) return;
    final files = await MAssetPicker.pickImages(context, maxAssets: 1);
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await const SceneBackgroundService().importFromPath(files.first.path);
      await _bumpTheme();
    } catch (error, stack) {
      logger.e('scene background import failed', error: error, stackTrace: stack);
      if (mounted) toast.error(message: context.l10n.app.backgroundPickFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await const SceneBackgroundService().remove();
      await _bumpTheme();
    } catch (error, stack) {
      logger.e('scene background remove failed', error: error, stackTrace: stack);
      if (mounted) toast.error(message: context.l10n.app.backgroundPickFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n.app;
    final active = ref.watch(sceneBackgroundActiveProvider);
    final path = ref.watch(sceneBackgroundPathProvider);
    final hasImage = active && path.isNotEmpty;
    final mask = ref
        .watch(kvValueProvider(MoodiaryKVs.backgroundMaskOpacity))
        .clamp(0.1, 1.0);
    final bgBlur = ref
        .watch(kvValueProvider(MoodiaryKVs.backgroundBlur))
        .clamp(0.0, 20.0);
    final cardBlur = ref
        .watch(kvValueProvider(MoodiaryKVs.cardBlur))
        .clamp(0.0, 20.0);
    final maskPercent = (mask * 100).roundToDouble();

    return Scaffold(
      appBar: AppBar(title: Text(l10n.backgroundTitle)),
      body: CustomScrollView(
        slivers: [
          MSliverSettingGroup(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Row(
                  children: [
                    _PreviewThumb(
                      path: hasImage ? path : null,
                      blur: bgBlur,
                      mask: mask,
                      emptyLabel: l10n.backgroundNotSet,
                    ),
                    const Gap(16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _busy ? null : _pickImage,
                            icon: const Icon(LucideIcons.imagePlus),
                            label: Text(
                              hasImage
                                  ? l10n.backgroundReplace
                                  : l10n.backgroundPick,
                            ),
                          ),
                          if (hasImage)
                            TextButton(
                              onPressed: _busy ? null : _remove,
                              child: Text(l10n.backgroundRemove),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _SliderTile(
                title: l10n.backgroundOpacity,
                subtitle: l10n.backgroundOpacityHint,
                display: '${maskPercent.round()}%',
                value: maskPercent,
                min: 10,
                max: 100,
                divisions: 90,
                enabled: hasImage,
                onChanged: (v) {
                  MoodiaryKVs.backgroundMaskOpacity.set(v / 100);
                  _scheduleTheme();
                },
                onChangeEnd: (_) => _scheduleTheme(immediate: true),
              ),
              _SliderTile(
                title: l10n.backgroundBlur,
                display: _formatPx(bgBlur),
                value: bgBlur,
                min: 0,
                max: 20,
                divisions: 40,
                enabled: hasImage,
                onChanged: (v) {
                  MoodiaryKVs.backgroundBlur.set(v);
                  _scheduleTheme();
                },
                onChangeEnd: (_) => _scheduleTheme(immediate: true),
              ),
              _SliderTile(
                title: l10n.cardBlur,
                display: _formatPx(cardBlur),
                value: cardBlur,
                min: 0,
                max: 20,
                divisions: 20,
                enabled: hasImage,
                onChanged: (v) {
                  MoodiaryKVs.cardBlur.set(v.roundToDouble());
                  _scheduleTheme();
                },
                onChangeEnd: (_) => _scheduleTheme(immediate: true),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!hasImage)
                    _NoteText("${l10n.backgroundHint}\n${l10n.backgroundSlidersDisabledHint}")
                  else
                    _NoteText(l10n.backgroundLocalNote),
                ],
              ),
            ),
          ),
          SliverGap(context.safeBottom),
        ],
      ),
    );
  }
}

String _formatPx(double value) => value == value.roundToDouble()
    ? '${value.toInt()}px'
    : '${value.toStringAsFixed(1)}px';

class _NoteText extends StatelessWidget {
  const _NoteText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: context.theme.typography.bodySmall.onSurfaceVariant,
  );
}

class _PreviewThumb extends StatelessWidget {
  const _PreviewThumb({
    required this.path,
    required this.blur,
    required this.mask,
    required this.emptyLabel,
  });

  final String? path;
  final double blur;
  final double mask;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final file = path;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 80,
        height: 56,
        child: file == null
            ? ColoredBox(
                color: _previewBase,
                child: Center(
                  child: Text(
                    emptyLabel,
                    style: theme.typography.labelSmall.onSurfaceVariant,
                  ),
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  ClipRect(
                    child: _blurred(
                      blur,
                      Transform.scale(
                        scale: 1.05,
                        child: Image.file(
                          File(file),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          excludeFromSemantics: true,
                          errorBuilder: (_, _, _) =>
                              const ColoredBox(color: _previewBase),
                        ),
                      ),
                    ),
                  ),
                  if (mask > 0)
                    ColoredBox(color: Color.fromRGBO(0, 0, 0, mask)),
                ],
              ),
      ),
    );
  }

  Widget _blurred(double value, Widget child) {
    if (value <= 0) return child;
    return ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: value, sigmaY: value),
      child: child,
    );
  }
}

class _SliderTile extends StatelessWidget {
  const _SliderTile({
    required this.title,
    this.subtitle,
    required this.display,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.enabled,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String title;
  final String? subtitle;
  final String display;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: theme.typography.bodyLarge.onSurface),
              ),
              Text(
                display,
                style: theme.typography.bodyMedium.onSurfaceVariant,
              ),
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                subtitle!,
                style: theme.typography.bodySmall.onSurfaceVariant,
              ),
            ),
          Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: enabled ? onChanged : null,
            onChangeEnd: enabled ? onChangeEnd : null,
          ),
        ],
      ),
    );
  }
}
