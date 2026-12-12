import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_http/moodiary_http.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_ml/moodiary_ml.dart';
import 'package:moodiary_semantic/moodiary_semantic.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

/// 语义检索页的两条设置项：嵌入模型选择 + 重建索引（启用后才有第二条）。
List<Widget> buildSemanticTiles(BuildContext context, WidgetRef ref) {
  // 激活 / 停用模型后 active 才会变，watch 一下让所在的分组重建
  ref.watch(kvValueProvider(MoodiaryKVs.embeddingModelId));
  final manager = ref.read(embeddingModelManagerProvider);
  final active = manager.active;
  return [
    SettingListTile(
      leading: Icon(
        LucideIcons.sparkles,
        color: context.theme.colors.onSurfaceVariant,
      ),
      title: context.l10n.app.semanticModelTitle,
      subtitle: active?.displayName ?? context.l10n.app.semanticStateOff,
      trailing: Icon(
        LucideIcons.chevronRight,
        color: context.theme.colors.onSurfaceVariant,
      ),
      onTap: () => MSheet.show<void>(
        context,
        builder: (_) => _ModelPickerSheet(manager: manager),
      ),
    ),
    if (active != null) const _SemanticRebuildTile(),
  ];
}

class _SemanticRebuildTile extends ConsumerStatefulWidget {
  const _SemanticRebuildTile();

  @override
  ConsumerState<_SemanticRebuildTile> createState() =>
      _SemanticRebuildTileState();
}

class _SemanticRebuildTileState extends ConsumerState<_SemanticRebuildTile> {
  bool _rebuilding = false;

  Future<void> _rebuild() async {
    setState(() => _rebuilding = true);
    try {
      final count = await ref.read(embedIndexServiceProvider).rebuildAll();
      toast.success(message: l10n.app.semanticRebuildDone(count: count));
    } catch (e, s) {
      logger.e('semantic rebuild failed', error: e, stackTrace: s);
    } finally {
      if (mounted) setState(() => _rebuilding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingListTile(
      leading: Icon(
        LucideIcons.refreshCw,
        color: context.theme.colors.onSurfaceVariant,
      ),
      title: context.l10n.app.semanticRebuildTitle,
      subtitle: context.l10n.app.semanticRebuildSubtitle,
      trailing: _rebuilding
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              LucideIcons.chevronRight,
              color: context.theme.colors.onSurfaceVariant,
            ),
      onTap: _rebuilding ? null : _rebuild,
    );
  }
}

class _ModelPickerSheet extends ConsumerStatefulWidget {
  final EmbeddingModelManager manager;

  const _ModelPickerSheet({required this.manager});

  @override
  ConsumerState<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends ConsumerState<_ModelPickerSheet> {
  String? _downloadingId;
  double _progress = 0;

  EmbeddingModelManager get _manager => widget.manager;

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final active = _manager.active;
    return SafeArea(
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .fromLTRB(24, 8, 24, 8),
            child: Text(
              context.l10n.app.semanticPickTitle,
              style: context.theme.typography.titleMedium.onSurface,
            ),
          ),
          for (final (i, spec) in embeddingModelCatalog.indexed)
            _modelTile(
              context,
              spec,
              isFirst: i == 0,
              isLast: i == embeddingModelCatalog.length - 1 && active == null,
              isActive: spec.id == active?.id,
            ),
          if (active != null)
            SettingListTile(
              isLast: true,
              leading: Icon(LucideIcons.circleOff, color: scheme.error),
              title: context.l10n.app.semanticDisableTitle,
              onTap: _downloadingId != null ? null : _disable,
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _modelTile(
    BuildContext context,
    EmbeddingModelSpec spec, {
    required bool isFirst,
    required bool isLast,
    required bool isActive,
  }) {
    final scheme = context.theme.colors;
    final downloading = _downloadingId == spec.id;
    final downloaded = _manager.isDownloaded(spec);
    final sizeMb = (spec.sizeBytes / (1024 * 1024)).round();
    final subtitle = downloading
        ? (_progress < 0
              ? context.l10n.app.semanticVerifying
              : context.l10n.app.semanticDownloading(
                  percent: (_progress * 100).toStringAsFixed(0),
                ))
        : '$sizeMb MB · ${_descOf(context, spec)}';
    return SettingListTile(
      isFirst: isFirst,
      isLast: isLast,
      leading: Icon(
        isActive ? LucideIcons.circleCheck : LucideIcons.box,
        color: isActive ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: spec.displayName,
      subtitle: subtitle,
      trailing: downloading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : (downloaded && !isActive)
          ? IconButton(
              icon: Icon(LucideIcons.trash2, color: scheme.onSurfaceVariant),
              onPressed: () => _delete(spec),
            )
          : null,
      onTap: (isActive || _downloadingId != null)
          ? null
          : () => _activate(spec),
    );
  }

  String _descOf(BuildContext context, EmbeddingModelSpec spec) {
    return switch (spec.id) {
      'qwen3-embedding-0.6b-int8' => context.l10n.app.semanticDescQwen3,
      _ => '',
    };
  }

  Future<void> _activate(EmbeddingModelSpec spec) async {
    final downloaded = _manager.isDownloaded(spec);
    final sizeMb = (spec.sizeBytes / (1024 * 1024)).round();
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.app.semanticEnableTitle,
      message: downloaded
          ? l10n.app.semanticActivateLocalMessage
          : l10n.app.semanticActivateDownloadMessage(size: '$sizeMb MB'),
      confirmLabel: l10n.app.semanticEnableConfirm,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _downloadingId = spec.id;
      _progress = 0;
    });
    try {
      final index = ref.read(embedIndexServiceProvider);
      if (!downloaded) {
        await _manager.download(
          spec,
          onProgress: (received, total) {
            if (!mounted) return;
            setState(() => _progress = total > 0 ? received / total : 0);
          },
        );
      }
      if (mounted) setState(() => _progress = -1);
      await _manager.activate(spec);
      unawaited(index.drain());
      toast.success(message: l10n.app.semanticEnabled);
      if (mounted) Navigator.of(context).pop();
    } catch (e, s) {
      logger.e('activate embedding model failed', error: e, stackTrace: s);
      toast.error(
        message: e is HttpException
            ? l10n.app.servicesModelDownloadFailed
            : l10n.app.semanticEnableFailed,
      );
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Future<void> _delete(EmbeddingModelSpec spec) async {
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.app.semanticDeleteTitle,
      message: l10n.app.semanticDeleteMessage,
      confirmLabel: l10n.app.semanticDeleteConfirm,
      isDestructive: true,
    );
    if (!confirmed) return;
    await _manager.delete(spec);
    if (mounted) setState(() {});
  }

  Future<void> _disable() async {
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.app.semanticDisableTitle,
      message: l10n.app.semanticDisableMessage,
      confirmLabel: l10n.app.semanticDisableConfirm,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      _manager.deactivate();
      await ref.read(embedIndexServiceProvider).clearAll();
      if (mounted) Navigator.of(context).pop();
    } catch (e, s) {
      logger.e('disable semantic search failed', error: e, stackTrace: s);
    }
  }
}

/// 模型下载源：国内镜像（默认）/ Hugging Face 官方 / 自定义地址。
class ModelDownloadTile extends ConsumerWidget {
  const ModelDownloadTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(kvValueProvider(MoodiaryKVs.modelDownloadEndpoint));
    final endpoint = value.trim();
    final host = Uri.parse(HfHub.normalize(endpoint)).authority;
    final label = switch (_hfSourceOf(endpoint)) {
      _HfSource.mirror => context.l10n.app.servicesHfMirror,
      _HfSource.official => context.l10n.app.servicesHfOfficial,
      _HfSource.custom => context.l10n.common.custom,
    };
    return SettingListTile(
      leading: Icon(
        LucideIcons.download,
        color: context.theme.colors.onSurfaceVariant,
      ),
      title: context.l10n.app.servicesModelDownload,
      subtitle: '$label · $host',
      trailing: Icon(
        LucideIcons.chevronRight,
        color: context.theme.colors.onSurfaceVariant,
      ),
      onTap: () => _pickEndpoint(context, endpoint),
    );
  }

  Future<void> _pickEndpoint(BuildContext context, String endpoint) async {
    final current = _hfSourceOf(endpoint);
    final picked = await MSheet.picker<_HfSource>(
      context,
      title: context.l10n.app.servicesHfEndpoint,
      selected: current,
      options: [
        MSheetOption(
          value: _HfSource.mirror,
          label: context.l10n.app.servicesHfMirror,
          subtitle: Uri.parse(HfHub.mirrorEndpoint).host,
          icon: LucideIcons.cloud,
        ),
        MSheetOption(
          value: _HfSource.official,
          label: context.l10n.app.servicesHfOfficial,
          subtitle: Uri.parse(HfHub.officialEndpoint).host,
          icon: LucideIcons.globe,
        ),
        MSheetOption(
          value: _HfSource.custom,
          label: context.l10n.app.servicesHfCustomAddress,
          subtitle: current == _HfSource.custom
              ? endpoint
              : context.l10n.app.servicesHfCustomHint,
          icon: LucideIcons.server,
        ),
      ],
    );
    if (picked == null || !context.mounted) return;
    if (picked == _HfSource.custom) {
      final result = await MAlert.prompt(
        context,
        title: l10n.app.servicesHfCustomAddress,
        message: l10n.app.servicesHfEndpointHelp,
        initialValue: endpoint,
        hintText: HfHub.officialEndpoint,
        keyboardType: TextInputType.url,
      );
      final value = result?.trim() ?? '';
      if (value.isEmpty) return;
      MoodiaryKVs.modelDownloadEndpoint.set(value);
    } else {
      MoodiaryKVs.modelDownloadEndpoint.set(
        picked == _HfSource.mirror
            ? HfHub.mirrorEndpoint
            : HfHub.officialEndpoint,
      );
    }
    toast.success(message: l10n.app.servicesSaved);
  }
}

enum _HfSource { mirror, official, custom }

/// 按归一化后的基址归类；旧版存的空串仍视为官方。
_HfSource _hfSourceOf(String endpoint) {
  final normalized = HfHub.normalize(endpoint);
  if (normalized == HfHub.mirrorEndpoint) return _HfSource.mirror;
  if (normalized == HfHub.officialEndpoint) return _HfSource.official;
  return _HfSource.custom;
}
