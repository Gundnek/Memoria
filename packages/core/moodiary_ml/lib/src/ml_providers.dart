import 'dart:async';

import 'package:moodiary_http/moodiary_http.dart';
import 'package:moodiary_native/moodiary_native.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'embedding_backend.dart';
import 'embedding_engine.dart';
import 'embedding_models.dart';
import 'onnx_embedding_backend.dart';
import 'sherpa_speech_backend.dart';
import 'speech_backend.dart';
import 'speech_models.dart';
import 'speech_transcriber.dart';

part 'ml_providers.g.dart';

@Riverpod(keepAlive: true)
EmbeddingModelManager embeddingModelManager(Ref ref) =>
    EmbeddingModelManager(ref.watch(httpClientProvider));

@Riverpod(keepAlive: true)
EmbeddingBackend embeddingBackend(Ref ref) => OnnxEmbeddingBackend();

@Riverpod(keepAlive: true)
SemanticEmbedder semanticEmbedder(Ref ref) {
  final engine = EmbeddingEngine(
    ref.watch(embeddingModelManagerProvider),
    ref.watch(embeddingBackendProvider),
  );
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
}

@Riverpod(keepAlive: true)
SpeechModelManager speechModelManager(Ref ref) =>
    SpeechModelManager(ref.watch(httpClientProvider));

@Riverpod(keepAlive: true)
SpeechBackend speechBackend(Ref ref) {
  final backend = SherpaSpeechBackend();
  ref.onDispose(() => unawaited(backend.dispose()));
  return backend;
}

@Riverpod(keepAlive: true)
SpeechTranscriptStore? speechTranscriptStore(Ref ref) => null;

@Riverpod(keepAlive: true)
SpeechTranscriber speechTranscriber(Ref ref) {
  final transcriber = SpeechTranscriber(
    ref.watch(speechModelManagerProvider),
    ref.watch(speechBackendProvider),
    store: ref.watch(speechTranscriptStoreProvider),
    decodeAudio: (path) async {
      final decoded = await AudioDecoderApi().decodeToPcm16k(path);
      return (pcm: decoded?.pcm, truncated: decoded?.truncated ?? false);
    },
  );
  ref.onDispose(() => unawaited(transcriber.dispose()));
  return transcriber;
}
