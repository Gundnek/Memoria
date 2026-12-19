import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_http/moodiary_http.dart';
import 'package:moodiary_logging/moodiary_logging.dart';

import 'hf_hub.dart';

/// One on-device speech-to-text model. Downloaded on demand, never bundled.
class SpeechModelSpec {
  const SpeechModelSpec({
    required this.id,
    required this.displayName,
    required this.modelHfPath,
    required this.tokensHfPath,
    required this.modelBytes,
    required this.tokensBytes,
  });

  final String id;

  final String displayName;

  final String modelHfPath;

  final String tokensHfPath;

  /// Exact byte sizes used to reject truncated or stale model files.
  final int modelBytes;

  final int tokensBytes;

  /// Combined size of all model files.
  int get sizeBytes => modelBytes + tokensBytes;

  String get modelFileName => '$id.onnx';

  String get tokensFileName => '$id.tokens.txt';
}

const speechModelCatalog = <SpeechModelSpec>[
  SpeechModelSpec(
    id: 'sensevoice-small-int8',
    displayName: 'SenseVoice Small (int8)',
    modelHfPath: 'csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/model.int8.onnx',
    tokensHfPath: 'csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/tokens.txt',
    modelBytes: 239233841,
    tokensBytes: 315894,
  ),
];

/// In-flight speech model download progress, shared by every page.
class SpeechDownloadProgress {
  const SpeechDownloadProgress({required this.specId, required this.progress});

  final String specId;

  /// 0..1 fraction of the model file, or 0 while preparing.
  final double progress;
}

class SpeechModelManager {
  SpeechModelManager(this._http);

  final IHttpClient _http;

  /// Non-null while a speech model download is running.
  final ValueNotifier<SpeechDownloadProgress?> downloadProgress = ValueNotifier(
    null,
  );

  /// Incremented when model files are removed so loaded backends can drop
  /// their resident recognizer instead of keeping the deleted model in memory.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Future<void>? _inFlight;

  bool get isDownloading => _inFlight != null;

  static SpeechModelSpec? byId(String id) {
    for (final spec in speechModelCatalog) {
      if (spec.id == id) return spec;
    }
    return null;
  }

  SpeechModelSpec get spec => speechModelCatalog.first;

  String modelPathOf(SpeechModelSpec spec) =>
      AppFiles.getRealPath('model', spec.modelFileName);

  String tokensPathOf(SpeechModelSpec spec) =>
      AppFiles.getRealPath('model', spec.tokensFileName);

  bool isDownloaded(SpeechModelSpec spec) =>
      _hasBytes(modelPathOf(spec), spec.modelBytes) &&
      _hasBytes(tokensPathOf(spec), spec.tokensBytes);

  static bool _hasBytes(String path, int expected) {
    final file = File(path);
    try {
      return file.existsSync() && file.lengthSync() == expected;
    } on FileSystemException {
      return false;
    }
  }

  static final _activeParts = <String>{};

  /// `.part` files a running speech-model download still owns.
  static bool ownsPartialDownload(String path) => _activeParts.contains(path);

  @visibleForTesting
  static void debugHoldPartialDownload(String path, {bool held = true}) =>
      held ? _activeParts.add(path) : _activeParts.remove(path);

  /// Downloads the model once; concurrent callers share the same future.
  Future<void> download(
    SpeechModelSpec spec, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) {
    if (isDownloaded(spec)) return Future.value();
    final active = _inFlight;
    if (active != null) return active;
    late final Future<void> future;
    future = _download(spec, onProgress: onProgress, cancel: cancel)
        .whenComplete(() {
          if (identical(_inFlight, future)) _inFlight = null;
          downloadProgress.value = null;
        });
    _inFlight = future;
    return future;
  }

  Future<void> _download(
    SpeechModelSpec spec, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    final modelPath = modelPathOf(spec);
    final tokensPath = tokensPathOf(spec);
    final parts = {'$modelPath.part', '$tokensPath.part'};
    _activeParts.addAll(parts);
    downloadProgress.value = SpeechDownloadProgress(
      specId: spec.id,
      progress: 0,
    );
    try {
      await Directory(modelPath).parent.create(recursive: true);
      if (!_hasBytes(tokensPath, spec.tokensBytes)) {
        await _fetchExact(
          url: HfHub.resolve(spec.tokensHfPath),
          destPath: tokensPath,
          expectedBytes: spec.tokensBytes,
          cancel: cancel,
        );
      }
      if (!_hasBytes(modelPath, spec.modelBytes)) {
        await _fetchExact(
          url: HfHub.resolve(spec.modelHfPath),
          destPath: modelPath,
          expectedBytes: spec.modelBytes,
          cancel: cancel,
          onProgress: (received, total) {
            final fraction = total > 0
                ? (received / total).clamp(0.0, 1.0)
                : 0.0;
            downloadProgress.value = SpeechDownloadProgress(
              specId: spec.id,
              progress: fraction,
            );
            onProgress?.call(received, total);
          },
        );
      }
    } finally {
      _activeParts.removeAll(parts);
    }
  }

  Future<void> _fetchExact({
    required String url,
    required String destPath,
    required int expectedBytes,
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    final dest = File(destPath);
    if (await dest.exists()) {
      await AppFiles.deleteFile(destPath);
    }
    final partPath = '$destPath.part';
    final part = File(partPath);
    try {
      if (await part.exists()) await part.delete();
      await _http.downloadFile(
        url,
        partPath,
        onProgress: onProgress,
        silent: true,
        cancel: cancel,
      );
      final length = await part.length();
      if (length != expectedBytes) {
        logger.e(
          'speech model file size mismatch',
          error: StateError(
            'expected $expectedBytes bytes, got $length for $destPath',
          ),
        );
        await AppFiles.deleteFile(partPath);
        throw StateError('speech model download was incomplete');
      }
      await part.rename(destPath);
    } catch (_) {
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> delete(SpeechModelSpec spec) async {
    if (isDownloading) return;
    await AppFiles.deleteFile(modelPathOf(spec));
    await AppFiles.deleteFile(tokensPathOf(spec));
    revision.value++;
  }
}
