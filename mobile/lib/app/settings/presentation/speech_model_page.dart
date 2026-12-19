import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_http/moodiary_http.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_ml/moodiary_ml.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/ai_model_tiles.dart';
import 'package:mui/mui.dart';

/// 语音转写页：本机语音模型下载 / 删除与模型下载源。
class SpeechModelPage extends ConsumerStatefulWidget {
  const SpeechModelPage({super.key});

  @override
  ConsumerState<SpeechModelPage> createState() => _SpeechModelPageState();
}

class _SpeechModelPageState extends ConsumerState<SpeechModelPage> {
  CancelToken? _cancel;
  bool _cancelRequested = false;
  bool _failed = false;

  Future<void> _download(SpeechModelSpec spec) async {
    final manager = ref.read(speechModelManagerProvider);
    if (manager.isDownloading) return;
    final sizeMb = (spec.sizeBytes / (1024 * 1024)).round();
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.app.speechDownloadConfirmTitle,
      message: l10n.app.speechDownloadConfirmMessage(size: '$sizeMb MB'),
      confirmLabel: l10n.app.speechDownload,
    );
    if (!confirmed || !mounted) return;
    final token = CancelToken();
    setState(() {
      _cancel = token;
      _cancelRequested = false;
      _failed = false;
    });
    try {
      await manager.download(spec, cancel: token);
      if (!mounted) return;
      toast.success(message: l10n.app.speechDownloadDone);
    } catch (e, s) {
      if (_cancelRequested) {
        if (mounted) {
          toast.info(message: l10n.app.speechDownloadCancelled);
        }
      } else {
        logger.e('download speech model failed', error: e, stackTrace: s);
        if (mounted) {
          setState(() => _failed = true);
          toast.error(
            message: e is HttpException
                ? l10n.app.servicesModelDownloadFailed
                : l10n.app.speechDownloadFailed,
          );
        }
      }
    } finally {
      token.dispose();
      if (mounted && identical(_cancel, token)) {
        setState(() {
          _cancel = null;
          _cancelRequested = false;
        });
      }
    }
  }

  Future<void> _cancelDownload() async {
    final token = _cancel;
    final manager = ref.read(speechModelManagerProvider);
    if (token == null || !manager.isDownloading) return;
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.app.speechCancelDownloadTitle,
      message: l10n.app.speechCancelDownloadMessage,
      confirmLabel: l10n.common.cancel,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    _cancelRequested = true;
    token.cancel();
  }

  Future<void> _delete(SpeechModelSpec spec) async {
    final manager = ref.read(speechModelManagerProvider);
    if (manager.isDownloading) return;
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.app.speechDeleteTitle,
      message: l10n.app.speechDeleteMessage,
      confirmLabel: l10n.app.speechDeleteConfirm,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await manager.delete(spec);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(speechModelManagerProvider);
    final spec = manager.spec;
    final sizeMb = (spec.sizeBytes / (1024 * 1024)).round();
    final scheme = context.theme.colors;
    return ValueListenableBuilder<SpeechDownloadProgress?>(
      valueListenable: manager.downloadProgress,
      builder: (context, progress, _) {
        final downloading = progress != null && progress.specId == spec.id;
        final downloaded = manager.isDownloaded(spec);
        final subtitle = downloading
            ? l10n.app.speechDownloading(
                percent: (progress.progress * 100).toStringAsFixed(0),
              )
            : '$sizeMb MB · ${downloaded ? l10n.app.speechDownloaded : l10n.app.speechNotDownloaded}';
        return Scaffold(
          appBar: AppBar(title: Text(context.l10n.app.speechTitle)),
          body: Padding(
            padding: const .symmetric(horizontal: 8.0),
            child: CustomScrollView(
              slivers: [
                MSliverSettingGroup(
                  children: [
                    SettingListTile(
                      leading: Icon(
                        downloaded
                            ? LucideIcons.circleCheck
                            : LucideIcons.audioLines,
                        color: downloaded
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      title: spec.displayName,
                      subtitle: subtitle,
                      trailing: downloading
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                IconButton(
                                  tooltip: l10n.common.cancel,
                                  icon: Icon(
                                    LucideIcons.x,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  onPressed: _cancelDownload,
                                ),
                              ],
                            )
                          : downloaded
                          ? IconButton(
                              tooltip: l10n.app.speechDeleteTitle,
                              icon: Icon(
                                LucideIcons.trash2,
                                color: scheme.onSurfaceVariant,
                              ),
                              onPressed: () => _delete(spec),
                            )
                          : IconButton(
                              tooltip: _failed
                                  ? l10n.common.retry
                                  : l10n.app.speechDownload,
                              icon: Icon(
                                _failed
                                    ? LucideIcons.refreshCw
                                    : LucideIcons.download,
                                color: scheme.primary,
                              ),
                              onPressed: () => _download(spec),
                            ),
                      onTap: (downloading || downloaded)
                          ? null
                          : () => _download(spec),
                    ),
                  ],
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const .fromLTRB(16, 8, 16, 16),
                    child: Text(
                      context.l10n.app.speechModelDesc,
                      style:
                          context.theme.typography.bodySmall.onSurfaceVariant,
                    ),
                  ),
                ),
                const MSliverSettingGroup(children: [ModelDownloadTile()]),
                SliverGap(context.safeBottom),
              ],
            ),
          ),
        );
      },
    );
  }
}
