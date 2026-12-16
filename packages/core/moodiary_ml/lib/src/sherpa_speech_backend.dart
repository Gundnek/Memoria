import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'speech_backend.dart';

/// Offline SenseVoice recognizer through sherpa-onnx. Each call runs in a
/// short-lived isolate so model loading and inference never block the UI.
final class SherpaSpeechBackend implements SpeechBackend {
  const SherpaSpeechBackend();

  @override
  Future<SpeechTranscript> transcribe({
    required String modelPath,
    required String tokensPath,
    required Float32List samples,
    int sampleRate = 16000,
  }) {
    return Isolate.run(
      () => recognizeOffline(
        modelPath: modelPath,
        tokensPath: tokensPath,
        samples: samples,
        sampleRate: sampleRate,
      ),
    );
  }

  @override
  Future<void> dispose() async {}
}

/// Recognizes already-decoded 16 kHz mono PCM. Long recordings are decoded in
/// fixed chunks to keep per-inference memory bounded.
SpeechTranscript recognizeOffline({
  required String modelPath,
  required String tokensPath,
  required Float32List samples,
  int sampleRate = 16000,
  int chunkSeconds = 25,
}) {
  if (samples.isEmpty) return const SpeechTranscript(text: '');
  sherpa.initBindings();
  final recognizer = sherpa.OfflineRecognizer(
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
  try {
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
  } finally {
    recognizer.free();
  }
}
