import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_ml/moodiary_ml.dart';
import 'package:moodiary_mobile/app/settings/setting_routes.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:mui/mui.dart';
import 'package:path/path.dart' as p;

import 'storage_format.dart';

class StorageAreaDetail {
  final StorageAreaListing listing;
  final Map<String, String> displayNames;

  const StorageAreaDetail({
    required this.listing,
    this.displayNames = const {},
  });
}

/// Rescans only the selected area so the detail screen matches the category
/// bytes on the overview even when files are unreferenced or in the trash.
final storageAreaDetailProvider = FutureProvider.autoDispose
    .family<StorageAreaDetail, StorageArea>((ref, area) async {
      final repository = ref.read(diaryRepositoryProvider);
      final referenced = await repository.collectReferencedMedia();
      final names = <String, String>{};
      if (area == StorageArea.file) {
        for (final item in await repository.getMediaItems(
          type: MediaType.file,
        )) {
          final name = item.name?.trim() ?? '';
          if (name.isNotEmpty) names[item.fileName] = name;
        }
      }
      final listing = await scanStorageArea(
        area,
        input: StorageScanInput(
          referencedMedia: referenced,
          heldMedia: MediaHolds.snapshot(),
          liveModelFiles: liveModelFileNames(),
          retiredModelStems: retiredModelStems,
        ),
      );
      return StorageAreaDetail(listing: listing, displayNames: names);
    });

class StorageDetailPage extends ConsumerWidget {
  final StorageArea area;

  const StorageDetailPage({super.key, required this.area});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = switch (area) {
      StorageArea.model => context.l10n.storage.model,
      StorageArea.file => context.l10n.storage.file,
      _ => context.l10n.storage.title,
    };
    final detail = ref.watch(storageAreaDetailProvider(area));
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Padding(
        padding: const .symmetric(horizontal: 8),
        child: detail.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _LoadFailed(area: area),
          data: (detail) => _DetailBody(area: area, detail: detail),
        ),
      ),
    );
  }
}

class _LoadFailed extends ConsumerWidget {
  final StorageArea area;

  const _LoadFailed({required this.area});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisSize: .min,
        children: [
          Text(
            context.l10n.storage.loadFailed,
            style: context.theme.typography.bodyMedium.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => ref.invalidate(storageAreaDetailProvider(area)),
            child: Text(context.l10n.storage.retry),
          ),
        ],
      ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  final StorageArea area;
  final StorageAreaDetail detail;

  const _DetailBody({required this.area, required this.detail});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listing = detail.listing;
    final files = [...listing.files]
      ..sort((a, b) => b.bytes.compareTo(a.bytes));
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _Summary(bytes: listing.bytes, count: files.length),
        ),
        if (area == StorageArea.model)
          MSliverSettingGroup(
            title: context.l10n.storage.modelManage,
            children: _modelManageTiles(context, ref, area),
          ),
        if (files.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const .symmetric(vertical: 48),
              child: Center(
                child: Text(
                  context.l10n.storage.empty,
                  style: context.theme.typography.bodyMedium.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          MSliverSettingGroup(
            title: context.l10n.storage.breakdown,
            children: [
              for (final file in files)
                _FileTile(
                  area: area,
                  file: file,
                  displayName: detail.displayNames[file.name],
                ),
            ],
          ),
        SliverGap(context.safeBottom),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  final int bytes;
  final int count;

  const _Summary({required this.bytes, required this.count});

  @override
  Widget build(BuildContext context) {
    final typo = context.theme.typography;
    return Padding(
      padding: const .fromLTRB(16, 12, 16, 8),
      child: Row(
        crossAxisAlignment: .end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  context.l10n.storage.used,
                  style: typo.bodySmall.onSurfaceVariant,
                ),
                const SizedBox(height: 2),
                Text(
                  storageSize(bytes),
                  style: typo.headlineMedium.emphasized.onSurface,
                ),
              ],
            ),
          ),
          Text(
            context.l10n.storage.fileCount(count: count),
            style: typo.labelMedium.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

List<Widget> _modelManageTiles(
  BuildContext context,
  WidgetRef ref,
  StorageArea area,
) {
  Widget chevron() => Icon(
    LucideIcons.chevronRight,
    color: context.theme.colors.onSurfaceVariant,
  );
  Future<void> open(MoodiaryRouteBase route) async {
    await route.push<void>(context);
    if (context.mounted) ref.invalidate(storageAreaDetailProvider(area));
  }

  return [
    SettingListTile(
      leading: const Icon(LucideIcons.sparkles),
      title: context.l10n.app.semanticTitle,
      subtitle: context.l10n.app.semanticModelTitle,
      trailing: chevron(),
      onTap: () => open(const SemanticSearchRoute()),
    ),
    SettingListTile(
      leading: const Icon(LucideIcons.audioLines),
      title: context.l10n.app.speechTitle,
      subtitle: context.l10n.app.speechModelTitle,
      trailing: chevron(),
      onTap: () => open(const SpeechModelRoute()),
    ),
  ];
}

class _FileTile extends StatelessWidget {
  final StorageArea area;
  final StorageAreaFile file;
  final String? displayName;

  const _FileTile({required this.area, required this.file, this.displayName});

  @override
  Widget build(BuildContext context) {
    final label = _label(context);
    final subtitle = area == StorageArea.file
        ? _fileSubtitle(context)
        : '$label · ${storageSize(file.bytes)}';
    return SettingListTile(
      leading: Icon(_icon(), color: context.theme.colors.onSurfaceVariant),
      title: area == StorageArea.file ? (displayName ?? file.name) : file.name,
      subtitle: subtitle,
    );
  }

  IconData _icon() {
    if (area == StorageArea.file) return LucideIcons.paperclip;
    if (file.kind == StorageCleanupKind.partialDownload ||
        file.name.endsWith('.part')) {
      return LucideIcons.download;
    }
    return switch (file.kind) {
      StorageCleanupKind.retiredModel ||
      StorageCleanupKind.unusedModel => LucideIcons.box,
      _ =>
        _embeddingSpec(file.name) != null
            ? LucideIcons.sparkles
            : LucideIcons.audioLines,
    };
  }

  String _label(BuildContext context) {
    final embedding = _embeddingSpec(file.name);
    if (embedding != null) {
      return '${context.l10n.app.semanticModelTitle} · ${embedding.displayName}';
    }
    final speech = _speechSpec(file.name);
    if (speech != null) {
      return '${context.l10n.app.speechModelTitle} · ${speech.displayName}';
    }
    return switch (file.kind) {
      StorageCleanupKind.partialDownload => context.l10n.storage.partial,
      StorageCleanupKind.retiredModel => context.l10n.storage.retiredMood,
      StorageCleanupKind.unusedModel => context.l10n.storage.unusedModel,
      _ when file.name.endsWith('.part') => context.l10n.storage.downloading,
      _ => context.l10n.storage.unusedModel,
    };
  }

  String _fileSubtitle(BuildContext context) {
    final shown = displayName ?? file.name;
    final extension = p.extension(shown).replaceFirst('.', '').toUpperCase();
    return [
      if (extension.isNotEmpty) extension,
      storageSize(file.bytes),
      if (file.kind == StorageCleanupKind.unusedMedia)
        context.l10n.storage.unusedFile,
    ].join(' · ');
  }
}

EmbeddingModelSpec? _embeddingSpec(String name) {
  for (final spec in embeddingModelCatalog) {
    if (spec.modelFileName == name || spec.tokenizerFileName == name) {
      return spec;
    }
  }
  return null;
}

SpeechModelSpec? _speechSpec(String name) {
  for (final spec in speechModelCatalog) {
    if (spec.modelFileName == name || spec.tokensFileName == name) {
      return spec;
    }
  }
  return null;
}
