import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:moodiary_logging/moodiary_logging.dart';

import 'speech_backend.dart';
import 'speech_models.dart';

enum SpeechFailure { modelMissing, audioMissing, audioUnreadable, engineFailed }

class SpeechTranscriptionResult {
  const SpeechTranscriptionResult.transcribed(
    this.text, {
    this.language = '',
    this.truncated = false,
  }) : failure = null,
       detail = null;

  const SpeechTranscriptionResult.failed(this.failure, this.detail)
    : text = '',
      language = '',
      truncated = false;

  final String text;

  final String language;

  final bool truncated;

  final SpeechFailure? failure;

  final String? detail;
}

typedef SpeechDecodedAudio = ({Uint8List? pcm, bool truncated});

typedef SpeechAudioDecoder = Future<SpeechDecodedAudio> Function(String path);

/// Transcribes one audio file on-device: decode to 16 kHz mono PCM, run the
/// configured speech backend, and cache by path + file stat.
class SpeechTranscriber {
  SpeechTranscriber(
    this._models,
    this._backend, {
    required SpeechAudioDecoder decodeAudio,
    int maxChars = defaultMaxChars,
  }) : _decodeAudio = decodeAudio,
       _maxChars = maxChars {
    _models.revision.addListener(_onModelRevision);
  }

  static const int defaultMaxChars = 6000;
  static const int _maxCached = 8;

  final SpeechModelManager _models;
  final SpeechBackend _backend;
  final SpeechAudioDecoder _decodeAudio;
  final int _maxChars;

  final LinkedHashMap<String, _CachedTranscript> _cache = LinkedHashMap();
  Future<void> _chain = Future.value();

  Future<SpeechTranscriptionResult> transcribeFile(
    String path, {
    int? maxChars,
    bool force = false,
  }) {
    final task = _chain.then(
      (_) => _transcribe(path, maxChars: maxChars ?? _maxChars, force: force),
    );
    _chain = task.then<void>((_) {}, onError: (_) {});
    return task;
  }

  Future<SpeechTranscriptionResult> _transcribe(
    String path, {
    required int maxChars,
    required bool force,
  }) async {
    final spec = _models.spec;
    if (!_models.isDownloaded(spec)) {
      return const SpeechTranscriptionResult.failed(
        SpeechFailure.modelMissing,
        'the on-device speech-to-text model is not downloaded',
      );
    }
    final FileStat stat;
    try {
      stat = await File(path).stat();
    } catch (e) {
      return SpeechTranscriptionResult.failed(SpeechFailure.audioMissing, '$e');
    }
    if (stat.type != FileSystemEntityType.file) {
      return const SpeechTranscriptionResult.failed(
        SpeechFailure.audioMissing,
        'the audio file is missing from this device',
      );
    }
    final cached = _cache[path];
    if (!force &&
        cached != null &&
        cached.modified == stat.modified &&
        cached.size == stat.size &&
        cached.maxChars == maxChars) {
      return cached.result;
    }
    try {
      final totalWatch = Stopwatch()..start();
      final decoded = await _decodeAudio(path);
      final pcm = decoded.pcm;
      if (pcm == null || pcm.length < 4) {
        logger.d(
          'speech decode failed (type ${_fileType(path)},'
          ' decode ${totalWatch.elapsedMilliseconds}ms): empty audio',
        );
        return const SpeechTranscriptionResult.failed(
          SpeechFailure.audioUnreadable,
          'the recording could not be decoded or contains no audio',
        );
      }
      final samples = _floatSamples(pcm);
      if (samples.isEmpty) {
        logger.d(
          'speech decode failed (type ${_fileType(path)},'
          ' decode ${totalWatch.elapsedMilliseconds}ms): no samples',
        );
        return const SpeechTranscriptionResult.failed(
          SpeechFailure.audioUnreadable,
          'the recording could not be decoded or contains no audio',
        );
      }
      final decodeMs = totalWatch.elapsedMilliseconds;
      final transcript = await _backend.transcribe(
        modelPath: _models.modelPathOf(spec),
        tokensPath: _models.tokensPathOf(spec),
        samples: samples,
      );
      final text = transcript.text.trim();
      final clipped = text.length > maxChars ? _clipText(text, maxChars) : text;
      final result = SpeechTranscriptionResult.transcribed(
        clipped,
        language: transcript.language,
        truncated: decoded.truncated || text.length > maxChars,
      );
      logger.d(
        'speech transcribed (type ${_fileType(path)},'
        ' decode ${decodeMs}ms, total ${totalWatch.elapsedMilliseconds}ms,'
        ' ${result.text.length} chars, truncated=${result.truncated})',
      );
      _remember(path, stat.modified, stat.size, maxChars, result);
      return result;
    } catch (e, s) {
      logger.e(
        'speech transcription failed (type ${_fileType(path)})',
        error: e,
        stackTrace: s,
      );
      return SpeechTranscriptionResult.failed(
        SpeechFailure.engineFailed,
        'on-device speech-to-text failed',
      );
    }
  }

  void _remember(
    String path,
    DateTime modified,
    int size,
    int maxChars,
    SpeechTranscriptionResult result,
  ) {
    _cache.remove(path);
    _cache[path] = _CachedTranscript(
      modified: modified,
      size: size,
      maxChars: maxChars,
      result: result,
    );
    while (_cache.length > _maxCached) {
      _cache.remove(_cache.keys.first);
    }
  }

  void _onModelRevision() {
    // Drop any resident recognizer once the model files are removed.
    _chain = _chain.then(
      (_) => _backend.dispose(),
      onError: (_) => _backend.dispose(),
    );
  }

  Future<void> dispose() async {
    _models.revision.removeListener(_onModelRevision);
    await _chain;
    _cache.clear();
    await _backend.dispose();
  }
}

String _fileType(String path) {
  final slash = path.lastIndexOf('/');
  final backslash = path.lastIndexOf(r'\');
  final sep = slash > backslash ? slash : backslash;
  final dot = path.lastIndexOf('.');
  if (dot <= sep + 1 || dot == path.length - 1) return 'unknown';
  return path.substring(dot + 1).toLowerCase();
}

String _clipText(String text, int maxChars) {
  if (text.length <= maxChars) return text;
  var end = maxChars;
  // Do not leave a lone high surrogate at the cut point.
  if (end > 0) {
    final unit = text.codeUnitAt(end - 1);
    if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  }
  return text.substring(0, end);
}

Float32List _floatSamples(Uint8List bytes) {
  final count = bytes.length ~/ 4;
  if (count == 0) return Float32List(0);
  if (bytes.offsetInBytes % 4 == 0) {
    return Float32List.view(bytes.buffer, bytes.offsetInBytes, count);
  }
  final aligned = Uint8List(count * 4);
  aligned.setRange(0, count * 4, bytes);
  return Float32List.view(aligned.buffer);
}

class _CachedTranscript {
  const _CachedTranscript({
    required this.modified,
    required this.size,
    required this.maxChars,
    required this.result,
  });

  final DateTime modified;

  final int size;

  final int maxChars;

  final SpeechTranscriptionResult result;
}
