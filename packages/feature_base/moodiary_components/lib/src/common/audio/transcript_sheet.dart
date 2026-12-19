import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_ml/moodiary_ml.dart';
import 'package:mui/mui.dart';

/// Bottom sheet showing the on-device transcript of one local audio file,
/// with copy and re-transcribe actions. Shared by the editor audio toolbar and
/// the attachment detail page.
Future<void> showTranscriptSheet(
  BuildContext context, {
  required String audioPath,
  String? title,
}) {
  return MSheet.show<void>(
    context,
    builder: (_) => TranscriptSheet(audioPath: audioPath, title: title),
  );
}

class TranscriptSheet extends ConsumerStatefulWidget {
  const TranscriptSheet({super.key, required this.audioPath, this.title});

  final String audioPath;
  final String? title;

  @override
  ConsumerState<TranscriptSheet> createState() => _TranscriptSheetState();
}

class _TranscriptSheetState extends ConsumerState<TranscriptSheet> {
  SpeechTranscriptionResult? _result;
  bool _loading = true;
  bool _crashed = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load(force: false));
  }

  Future<void> _load({required bool force}) async {
    final gen = ++_gen;
    if (!_loading || force) {
      setState(() {
        _loading = true;
        _crashed = false;
      });
    }
    SpeechTranscriptionResult? result;
    var crashed = false;
    try {
      result = await ref
          .read(speechTranscriberProvider)
          .transcribeFile(widget.audioPath, force: force);
    } catch (_) {
      crashed = true;
    }
    if (!mounted || gen != _gen) return;
    setState(() {
      _loading = false;
      _crashed = crashed;
      _result = result;
    });
  }

  Future<void> _copy() async {
    final text = _result?.text.trim() ?? '';
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    toast.success(message: context.l10n.common.copied);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = context.theme;
    final title = widget.title?.trim();
    final result = _result;
    final hasText =
        !_loading &&
        !_crashed &&
        result != null &&
        result.failure == null &&
        result.text.trim().isNotEmpty;
    final Widget body;
    if (_loading) {
      body = const Padding(
        padding: .symmetric(vertical: 32),
        child: Center(child: MLoading()),
      );
    } else if (_crashed || result == null) {
      body = Text(
        l10n.editor.toolbar.transcribeFailed,
        style: theme.typography.bodyMedium.onSurfaceVariant,
      );
    } else if (result.failure == SpeechFailure.modelMissing) {
      body = Text(
        l10n.editor.toolbar.transcribeModelMissing,
        style: theme.typography.bodyMedium.onSurfaceVariant,
      );
    } else if (result.failure != null) {
      body = Text(
        l10n.editor.toolbar.transcribeFailed,
        style: theme.typography.bodyMedium.onSurfaceVariant,
      );
    } else if (result.text.trim().isEmpty) {
      body = Text(
        l10n.editor.toolbar.transcribeEmpty,
        style: theme.typography.bodyMedium.onSurfaceVariant,
      );
    } else {
      body = SingleChildScrollView(
        child: SelectableText(
          result.text.trim(),
          style: theme.typography.bodyMedium.onSurface,
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Padding(
              padding: const .only(bottom: 8),
              child: Text(
                title == null || title.isEmpty ? l10n.app.speechTitle : title,
                maxLines: 2,
                overflow: .ellipsis,
                style: theme.typography.titleLarge.emphasized.onSurface,
              ),
            ),
            Flexible(
              child: Padding(
                padding: const .symmetric(vertical: 8),
                child: body,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: hasText ? _copy : null,
                    icon: const Icon(LucideIcons.copy),
                    label: Text(l10n.common.copy),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _loading
                        ? null
                        : () => unawaited(_load(force: true)),
                    icon: const Icon(LucideIcons.refreshCw),
                    label: Text(l10n.common.retranscribe),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
