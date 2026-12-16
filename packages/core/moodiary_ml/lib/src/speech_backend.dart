import 'dart:typed_data';

class SpeechTranscript {
  const SpeechTranscript({required this.text, this.language = ''});

  final String text;

  final String language;
}

/// Speech-to-text runtime contract. Implementations may load models lazily and
/// must tolerate being called from a background isolate.
abstract class SpeechBackend {
  Future<SpeechTranscript> transcribe({
    required String modelPath,
    required String tokensPath,
    required Float32List samples,
    int sampleRate = 16000,
  });

  Future<void> dispose();
}
