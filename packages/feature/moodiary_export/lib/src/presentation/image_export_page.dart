import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_platform/moodiary_platform.dart';
import 'package:moodiary_preferences/moodiary_preferences.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../data/export_doc.dart';
import '../data/export_options.dart';
import '../data/export_scope.dart';
import '../data/export_service.dart';
import '../data/image_composer.dart';
import 'image_card/card_style.dart';

class ImageExportPage extends ConsumerStatefulWidget {
  final String? diaryId;

  /// 多篇分享：与 [diaryId] 同时给出时以本项为准。**每篇单独出一张图**，
  /// 不合并成一张长图——预览、分享、保存到相册都按篇分开。
  final Set<String>? diaryIds;

  final ExportScope? scope;

  const ImageExportPage({super.key, this.diaryId, this.diaryIds})
    : scope = null;

  factory ImageExportPage.fromRoute(GoRouterState state) {
    final raw = state.params['diary_ids'];
    final ids = raw is List
        ? raw.whereType<String>().toSet()
        : const <String>{};
    return ImageExportPage(
      diaryId: state.params['diary_id'] as String?,
      diaryIds: ids.isEmpty ? null : ids,
    );
  }

  const ImageExportPage.sample({super.key, required ExportScope this.scope})
    : diaryId = null,
      diaryIds = null;

  bool get isSample => scope != null;

  @override
  ConsumerState<ImageExportPage> createState() => _ImageExportPageState();
}

class _ImageExportPageState extends ConsumerState<ImageExportPage> {
  late final ExportSettings _settings = .decode(
    MoodiaryKVs.exportSettings.get() ?? '',
  );

  List<ExportDoc>? _docs;

  /// 每篇一份预览，与 [_docs] 一一对应。
  List<ImagePreviewBands> _previews = const [];
  Object? _error;
  bool _busy = false;

  // 只在这一页有效，不写回 exportSettings；null = 跟应用当前明暗
  Brightness? _brightness;

  bool get _hasPreview => _previews.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _render());
  }

  @override
  void dispose() {
    _disposeBands();
    super.dispose();
  }

  void _disposeBands() {
    for (final preview in _previews) {
      preview.dispose();
    }
    _previews = const [];
  }

  Brightness get _effectiveBrightness =>
      _brightness ?? Theme.of(context).brightness;

  ImageCardStyle _style({double? widthDp}) => ImageCardStyle.resolve(
    settings: ref.read(appSettingsControllerProvider),
    brightness: _effectiveBrightness,
    fallback: Theme.of(context).brightness,
    widthDp: widthDp ?? _settings.image.widthDp,
    watermark: _settings.image.watermark,
  );

  void _toggleBrightness() {
    setState(() {
      _brightness = _effectiveBrightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark;
    });
    _render();
  }

  Future<void> _render() async {
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    final palette = MoodPalette.of(context);
    final style = _style();
    try {
      final docs = _docs ??= await _loadDocs();
      if (!mounted) return;
      if (docs.isEmpty) {
        setState(() => _error = _EmptyScope());
        return;
      }
      // 每篇单独渲染：一次传多篇会合成一张长图。
      final previews = <ImagePreviewBands>[];
      for (final doc in docs) {
        final preview = await ImageComposer.renderBands(
          palette: palette,
          docs: [doc],
          common: _settings.common,
          style: style,
          devicePixelRatio: devicePixelRatio,
        );
        if (!mounted) {
          preview.dispose();
          for (final done in previews) {
            done.dispose();
          }
          return;
        }
        previews.add(preview);
      }
      setState(() {
        _disposeBands();
        _previews = previews;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<List<ExportDoc>> _loadDocs() async {
    final service = ref.read(exportServiceProvider);
    final scope = widget.scope;
    final repository = ref.read(diaryRepositoryProvider);
    final ids = widget.diaryIds;
    final List<Diary> diaries;
    if (scope != null) {
      diaries = await service.resolve(scope);
    } else if (ids != null && ids.isNotEmpty) {
      // 多篇：按 id 逐篇取，保持调用方给定的顺序无关——导出统一按时间排序
      final picked = <Diary>[];
      for (final id in ids) {
        final diary = await repository.getDiaryByBusinessId(id);
        if (diary != null) picked.add(diary);
      }
      picked.sort((a, b) => a.time.compareTo(b.time));
      diaries = picked;
    } else {
      diaries = [?await repository.getDiaryByBusinessId(widget.diaryId ?? '')];
    }
    final picked = widget.isSample ? diaries.take(1).toList() : diaries;
    return service.previewDocs(
      picked,
      includePosition: _settings.common.includePosition,
    );
  }

  /// 每篇一个文件，顺序与预览一致。
  Future<List<String>> _composeFiles() async {
    final docs = _docs;
    if (docs == null || docs.isEmpty) return const [];
    final palette = MoodPalette.of(context);
    final style = _style();
    final dir = Directory(
      p.join(PlatformService.get().applicationCachePath, 'export', 'share'),
    );
    if (dir.existsSync()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final paths = <String>[];
    for (var i = 0; i < docs.length; i++) {
      final result = await ImageComposer.composeToFile(
        palette: palette,
        docs: [docs[i]],
        common: _settings.common,
        options: _settings.image,
        style: style,
        outPath: p.join(dir.path, 'moodiary-$stamp-$i.png'),
      );
      if (File(result.path).existsSync()) paths.add(result.path);
    }
    return paths;
  }

  Future<void> _saveToAlbum() async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final paths = await _composeFiles();
      if (paths.isEmpty) {
        toast.error(message: l10n.export.artifactMissing);
        return;
      }
      var saved = 0;
      for (final path in paths) {
        if (await MediaManager.saveToGallery(path: path, type: .image)) {
          saved++;
        }
      }
      if (saved == paths.length) {
        toast.success(message: l10n.share.savedToAlbum);
      } else {
        toast.error(message: l10n.share.saveToAlbumFailed);
      }
    } catch (e) {
      toast.error(message: l10n.share.renderFailed(error: '$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final paths = await _composeFiles();
      if (paths.isEmpty) {
        toast.error(message: l10n.export.artifactMissing);
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [for (final path in paths) XFile(path, mimeType: 'image/png')],
          text: l10n.share.subject,
        ),
      );
    } catch (e) {
      toast.error(message: l10n.share.renderFailed(error: '$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isSample
              ? l10n.share.previewSampleTitle
              : l10n.share.previewTitle,
        ),
        actions: [
          IconButton(
            onPressed: _busy ? null : _toggleBrightness,
            tooltip: l10n.export.imageBrightness,
            icon: Icon(
              _effectiveBrightness == Brightness.dark
                  ? LucideIcons.sun
                  : LucideIcons.moon,
            ),
          ),
        ],
      ),
      body: _body(l10n),
      bottomNavigationBar: SafeArea(
        minimum: const .fromLTRB(16, 12, 16, 20),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 52,
                child: FilledButton.tonalIcon(
                  onPressed: !_hasPreview || _busy ? null : _saveToAlbum,
                  icon: const Icon(LucideIcons.image, size: 18),
                  label: Text(l10n.share.saveToAlbum),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: !_hasPreview || _busy ? null : _share,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.share2, size: 18),
                  label: Text(l10n.share.share),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(Translations l10n) {
    final scheme = context.theme.colors;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const .all(24),
          child: Text(
            _error is _EmptyScope
                ? l10n.share.empty
                : l10n.share.renderFailed(error: '$_error'),
            textAlign: .center,
            style: context.theme.typography.bodyMedium.onSurfaceVariant,
          ),
        ),
      );
    }
    if (!_hasPreview) {
      return Center(
        child: Column(
          mainAxisSize: .min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              l10n.share.rendering,
              style: context.theme.typography.bodyMedium.onSurfaceVariant,
            ),
          ],
        ),
      );
    }

    return ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          const padding = EdgeInsets.fromLTRB(24, 20, 24, 24);
          return SingleChildScrollView(
            padding: padding,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - padding.vertical,
              ),
              child: Center(
                // 每篇一张图，篇与篇之间留空，一眼能看出是分开的几张。
                child: Column(
                  mainAxisSize: .min,
                  spacing: 20,
                  children: [
                    for (final preview in _previews)
                      ClipRRect(
                        borderRadius: .circular(8),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: scheme.shadow.withValues(alpha: 0.22),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: .min,
                            children: [
                              for (final band in preview.bands)
                                RawImage(
                                  image: band,
                                  width: _settings.image.widthDp,
                                  fit: .fitWidth,
                                  filterQuality: .medium,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EmptyScope implements Exception {}
