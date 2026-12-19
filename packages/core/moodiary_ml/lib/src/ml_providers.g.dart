// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ml_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(embeddingModelManager)
final embeddingModelManagerProvider = EmbeddingModelManagerProvider._();

final class EmbeddingModelManagerProvider
    extends
        $FunctionalProvider<
          EmbeddingModelManager,
          EmbeddingModelManager,
          EmbeddingModelManager
        >
    with $Provider<EmbeddingModelManager> {
  EmbeddingModelManagerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'embeddingModelManagerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$embeddingModelManagerHash();

  @$internal
  @override
  $ProviderElement<EmbeddingModelManager> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  EmbeddingModelManager create(Ref ref) {
    return embeddingModelManager(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EmbeddingModelManager value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EmbeddingModelManager>(value),
    );
  }
}

String _$embeddingModelManagerHash() =>
    r'503d633f080768a2d19047437cce86f19fd48d5d';

@ProviderFor(embeddingBackend)
final embeddingBackendProvider = EmbeddingBackendProvider._();

final class EmbeddingBackendProvider
    extends
        $FunctionalProvider<
          EmbeddingBackend,
          EmbeddingBackend,
          EmbeddingBackend
        >
    with $Provider<EmbeddingBackend> {
  EmbeddingBackendProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'embeddingBackendProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$embeddingBackendHash();

  @$internal
  @override
  $ProviderElement<EmbeddingBackend> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  EmbeddingBackend create(Ref ref) {
    return embeddingBackend(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EmbeddingBackend value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EmbeddingBackend>(value),
    );
  }
}

String _$embeddingBackendHash() => r'185f0a9ca40223c5dfc1744df0fa243201b74ba2';

@ProviderFor(semanticEmbedder)
final semanticEmbedderProvider = SemanticEmbedderProvider._();

final class SemanticEmbedderProvider
    extends
        $FunctionalProvider<
          SemanticEmbedder,
          SemanticEmbedder,
          SemanticEmbedder
        >
    with $Provider<SemanticEmbedder> {
  SemanticEmbedderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'semanticEmbedderProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$semanticEmbedderHash();

  @$internal
  @override
  $ProviderElement<SemanticEmbedder> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SemanticEmbedder create(Ref ref) {
    return semanticEmbedder(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SemanticEmbedder value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SemanticEmbedder>(value),
    );
  }
}

String _$semanticEmbedderHash() => r'e517df04e100efb91298c1b6589d94e7a7b581e0';

@ProviderFor(speechModelManager)
final speechModelManagerProvider = SpeechModelManagerProvider._();

final class SpeechModelManagerProvider
    extends
        $FunctionalProvider<
          SpeechModelManager,
          SpeechModelManager,
          SpeechModelManager
        >
    with $Provider<SpeechModelManager> {
  SpeechModelManagerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'speechModelManagerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$speechModelManagerHash();

  @$internal
  @override
  $ProviderElement<SpeechModelManager> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SpeechModelManager create(Ref ref) {
    return speechModelManager(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SpeechModelManager value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SpeechModelManager>(value),
    );
  }
}

String _$speechModelManagerHash() =>
    r'a743e7edf7a564a010ca9acc33e0e15dc92be7a8';

@ProviderFor(speechBackend)
final speechBackendProvider = SpeechBackendProvider._();

final class SpeechBackendProvider
    extends $FunctionalProvider<SpeechBackend, SpeechBackend, SpeechBackend>
    with $Provider<SpeechBackend> {
  SpeechBackendProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'speechBackendProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$speechBackendHash();

  @$internal
  @override
  $ProviderElement<SpeechBackend> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SpeechBackend create(Ref ref) {
    return speechBackend(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SpeechBackend value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SpeechBackend>(value),
    );
  }
}

String _$speechBackendHash() => r'ff1e54a8e8202d00bbf8da69415eee34268be38a';

@ProviderFor(speechTranscriptStore)
final speechTranscriptStoreProvider = SpeechTranscriptStoreProvider._();

final class SpeechTranscriptStoreProvider
    extends
        $FunctionalProvider<
          SpeechTranscriptStore?,
          SpeechTranscriptStore?,
          SpeechTranscriptStore?
        >
    with $Provider<SpeechTranscriptStore?> {
  SpeechTranscriptStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'speechTranscriptStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$speechTranscriptStoreHash();

  @$internal
  @override
  $ProviderElement<SpeechTranscriptStore?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SpeechTranscriptStore? create(Ref ref) {
    return speechTranscriptStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SpeechTranscriptStore? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SpeechTranscriptStore?>(value),
    );
  }
}

String _$speechTranscriptStoreHash() =>
    r'a32cf78761f03c03015cc427335f81d46d305a7e';

@ProviderFor(speechTranscriber)
final speechTranscriberProvider = SpeechTranscriberProvider._();

final class SpeechTranscriberProvider
    extends
        $FunctionalProvider<
          SpeechTranscriber,
          SpeechTranscriber,
          SpeechTranscriber
        >
    with $Provider<SpeechTranscriber> {
  SpeechTranscriberProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'speechTranscriberProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$speechTranscriberHash();

  @$internal
  @override
  $ProviderElement<SpeechTranscriber> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SpeechTranscriber create(Ref ref) {
    return speechTranscriber(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SpeechTranscriber value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SpeechTranscriber>(value),
    );
  }
}

String _$speechTranscriberHash() => r'd6df227b2172ffdf62b4edec1c167f88e8ad27ee';
