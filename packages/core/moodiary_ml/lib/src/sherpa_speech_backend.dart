import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'speech_backend.dart';

/// Offline SenseVoice recognizer through sherpa-onnx. One resident worker
/// isolate loads the model lazily, reuses the loaded recognizer across calls,
/// and unloads it after [idleUnload] without activity. Calls are serialized so
/// model loading and inference never block the UI isolate.
final class SherpaSpeechBackend implements SpeechBackend {
  SherpaSpeechBackend({
    this.idleUnload = const Duration(seconds: 120),
    this.chunkSeconds = 25,
  });

  final Duration idleUnload;
  final int chunkSeconds;

  _SpeechWorker? _worker;
  Future<void> _chain = Future.value();
  Timer? _idleTimer;

  @override
  Future<SpeechTranscript> transcribe({
    required String modelPath,
    required String tokensPath,
    required Float32List samples,
    int sampleRate = 16000,
  }) {
    final task = _chain.then(
      (_) => _transcribe(
        modelPath: modelPath,
        tokensPath: tokensPath,
        samples: samples,
        sampleRate: sampleRate,
      ),
    );
    _chain = task.then<void>(
      (_) => _armIdleUnload(),
      onError: (_) {
        _armIdleUnload();
      },
    );
    return task;
  }

  Future<SpeechTranscript> _transcribe({
    required String modelPath,
    required String tokensPath,
    required Float32List samples,
    required int sampleRate,
  }) async {
    _idleTimer?.cancel();
    if (samples.isEmpty) return const SpeechTranscript(text: '');
    final worker = _worker ??= await _SpeechWorker.spawn();
    try {
      final response = await worker.transcribe(
        modelPath: modelPath,
        tokensPath: tokensPath,
        samples: samples,
        sampleRate: sampleRate,
        chunkSeconds: chunkSeconds,
      );
      logger.d(
        'speech worker ${response.reused ? 'reused' : 'loaded'} model'
        ' (load ${response.loadMs}ms, decode ${response.inferMs}ms,'
        ' ${samples.length ~/ sampleRate}s audio)',
      );
      return SpeechTranscript(text: response.text, language: response.language);
    } catch (_) {
      if (identical(_worker, worker)) {
        _worker = null;
        await worker.close();
      }
      rethrow;
    }
  }

  void _armIdleUnload() {
    _idleTimer?.cancel();
    if (idleUnload <= Duration.zero || _worker == null) return;
    _idleTimer = Timer(idleUnload, () {
      _chain = _chain.then((_) => _releaseWorker());
    });
  }

  Future<void> _releaseWorker() async {
    _idleTimer?.cancel();
    _idleTimer = null;
    final worker = _worker;
    _worker = null;
    if (worker != null) await worker.close();
  }

  /// Drops the resident worker and its loaded model. A later [transcribe]
  /// spawns a fresh worker, so this is safe to call when the model changes.
  @override
  Future<void> dispose() {
    _idleTimer?.cancel();
    _idleTimer = null;
    _chain = _chain.then(
      (_) => _releaseWorker(),
      onError: (_) {
        return _releaseWorker();
      },
    );
    return _chain;
  }
}

class _TranscribeRequest {
  const _TranscribeRequest({
    required this.modelPath,
    required this.tokensPath,
    required this.samples,
    required this.sampleRate,
    required this.chunkSeconds,
  });

  final String modelPath;
  final String tokensPath;
  final Float32List samples;
  final int sampleRate;
  final int chunkSeconds;
}

class _DisposeRequest {
  const _DisposeRequest();
}

class _TranscribeResponse {
  const _TranscribeResponse({
    required this.text,
    required this.language,
    required this.reused,
    required this.loadMs,
    required this.inferMs,
  });

  final String text;
  final String language;
  final bool reused;
  final int loadMs;
  final int inferMs;
}

class _WorkerFailure {
  const _WorkerFailure(this.message, this.stack);

  final String message;
  final String stack;
}

class _SpeechWorker {
  _SpeechWorker._(this._isolate, this._port, this._incoming, this._exited);

  final Isolate _isolate;
  final SendPort _port;
  final ReceivePort _incoming;
  final ReceivePort _exited;

  final List<Completer<Object?>> _pending = [];
  final Completer<void> _exitCompleter = Completer<void>();
  bool _closed = false;

  static Future<_SpeechWorker> spawn() async {
    final ready = ReceivePort();
    final incoming = ReceivePort();
    final exited = ReceivePort();
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(
        _speechWorkerMain,
        (ready.sendPort, incoming.sendPort),
        onExit: exited.sendPort,
        debugName: 'speech-worker',
      );
    } catch (_) {
      ready.close();
      incoming.close();
      exited.close();
      rethrow;
    }
    try {
      final port =
          await ready.first.timeout(const Duration(seconds: 10)) as SendPort;
      final worker = _SpeechWorker._(isolate, port, incoming, exited);
      incoming.listen(worker._onMessage, onDone: worker._onClosed);
      exited.listen((_) {
        if (!worker._exitCompleter.isCompleted) {
          worker._exitCompleter.complete();
        }
        worker._onClosed();
      });
      return worker;
    } catch (_) {
      incoming.close();
      exited.close();
      isolate.kill(priority: Isolate.immediate);
      rethrow;
    } finally {
      ready.close();
    }
  }

  Future<_TranscribeResponse> transcribe({
    required String modelPath,
    required String tokensPath,
    required Float32List samples,
    required int sampleRate,
    required int chunkSeconds,
  }) async {
    final result = await _send(
      _TranscribeRequest(
        modelPath: modelPath,
        tokensPath: tokensPath,
        samples: samples,
        sampleRate: sampleRate,
        chunkSeconds: chunkSeconds,
      ),
    );
    return result as _TranscribeResponse;
  }

  Future<Object?> _send(Object request) {
    if (_closed) {
      return Future.error(StateError('speech worker is closed'));
    }
    final completer = Completer<Object?>();
    _pending.add(completer);
    _port.send(request);
    return completer.future;
  }

  void _onMessage(Object? message) {
    if (_pending.isEmpty) return;
    final completer = _pending.removeAt(0);
    if (message is _TranscribeResponse) {
      completer.complete(message);
      return;
    }
    if (message is _WorkerFailure) {
      completer.completeError(
        StateError(message.message),
        StackTrace.fromString(message.stack),
      );
      return;
    }
    if (message is List && message.length >= 2) {
      completer.completeError(
        StateError('${message[0]}'),
        StackTrace.fromString('${message[1]}'),
      );
      return;
    }
    completer.completeError(StateError('unexpected speech worker reply'));
  }

  void _onClosed() {
    _closed = true;
    while (_pending.isNotEmpty) {
      _pending
          .removeAt(0)
          .completeError(StateError('speech worker exited unexpectedly'));
    }
  }

  Future<void> close() async {
    if (_closed) {
      _incoming.close();
      _exited.close();
      return;
    }
    _closed = true;
    try {
      _port.send(const _DisposeRequest());
      await _exitCompleter.future.timeout(const Duration(milliseconds: 1500));
    } catch (_) {
      // The worker may already be gone; killing it below is still safe.
    } finally {
      while (_pending.isNotEmpty) {
        _pending
            .removeAt(0)
            .completeError(StateError('speech worker was closed'));
      }
      _incoming.close();
      _exited.close();
      _isolate.kill(priority: Isolate.immediate);
    }
  }
}

void _speechWorkerMain((SendPort, SendPort) args) {
  final (ready, responses) = args;
  final requests = ReceivePort();
  ready.send(requests.sendPort);
  sherpa.OfflineRecognizer? recognizer;
  var loadedKey = '';
  var bindingsReady = false;
  requests.listen((request) {
    switch (request) {
      case _DisposeRequest():
        recognizer?.free();
        recognizer = null;
        requests.close();
        Isolate.exit();
      case _TranscribeRequest():
        final loadWatch = Stopwatch()..start();
        try {
          final key = '${request.modelPath}\u0000${request.tokensPath}';
          final reused = recognizer != null && key == loadedKey;
          if (!reused) {
            recognizer?.free();
            recognizer = null;
            loadedKey = '';
            if (!bindingsReady) {
              sherpa.initBindings();
              bindingsReady = true;
            }
            recognizer = _createRecognizer(
              modelPath: request.modelPath,
              tokensPath: request.tokensPath,
            );
            loadedKey = key;
          }
          final loadMs = loadWatch.elapsedMilliseconds;
          final inferWatch = Stopwatch()..start();
          final transcript = _recognizeWith(
            recognizer!,
            request.samples,
            sampleRate: request.sampleRate,
            chunkSeconds: request.chunkSeconds,
          );
          responses.send(
            _TranscribeResponse(
              text: transcript.text,
              language: transcript.language,
              reused: reused,
              loadMs: reused ? 0 : loadMs,
              inferMs: inferWatch.elapsedMilliseconds,
            ),
          );
        } catch (e, s) {
          responses.send(_WorkerFailure(e.toString(), s.toString()));
        }
    }
  });
}

sherpa.OfflineRecognizer _createRecognizer({
  required String modelPath,
  required String tokensPath,
}) {
  return sherpa.OfflineRecognizer(
    sherpa.OfflineRecognizerConfig(
      model: sherpa.OfflineModelConfig(
        senseVoice: sherpa.OfflineSenseVoiceModelConfig(
          model: modelPath,
          language: 'auto',
          useInverseTextNormalization: true,
        ),
        tokens: tokensPath,
        numThreads: 2,
        debug: false,
        provider: 'cpu',
        modelType: 'sense_voice',
      ),
    ),
  );
}

SpeechTranscript _recognizeWith(
  sherpa.OfflineRecognizer recognizer,
  Float32List samples, {
  required int sampleRate,
  required int chunkSeconds,
}) {
  final chunkFrames = sampleRate * chunkSeconds;
  final parts = <String>[];
  var language = '';
  for (var offset = 0; offset < samples.length; offset += chunkFrames) {
    final end = offset + chunkFrames < samples.length
        ? offset + chunkFrames
        : samples.length;
    final chunk = Float32List.sublistView(samples, offset, end);
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: chunk, sampleRate: sampleRate);
      recognizer.decode(stream);
      final result = recognizer.getResult(stream);
      final text = result.text.trim();
      if (text.isNotEmpty) parts.add(text);
      if (language.isEmpty && result.lang.trim().isNotEmpty) {
        language = result.lang.trim();
      }
    } finally {
      stream.free();
    }
  }
  return SpeechTranscript(text: parts.join(' '), language: language);
}

/// Recognizes already-decoded 16 kHz mono PCM in one shot. Kept as a
/// synchronous single-use path; the resident worker reuses [_recognizeWith]
/// with its loaded recognizer.
SpeechTranscript recognizeOffline({
  required String modelPath,
  required String tokensPath,
  required Float32List samples,
  int sampleRate = 16000,
  int chunkSeconds = 25,
}) {
  if (samples.isEmpty) return const SpeechTranscript(text: '');
  sherpa.initBindings();
  final recognizer = _createRecognizer(
    modelPath: modelPath,
    tokensPath: tokensPath,
  );
  try {
    return _recognizeWith(
      recognizer,
      samples,
      sampleRate: sampleRate,
      chunkSeconds: chunkSeconds,
    );
  } finally {
    recognizer.free();
  }
}
