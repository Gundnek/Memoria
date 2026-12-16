import 'dart:async';

import 'package:moodiary_assistant/src/application/assistant_session_config.dart';
import 'package:moodiary_assistant/src/application/assistant_session_controller.dart';
import 'package:moodiary_assistant/src/application/assistant_session_registry.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_http/moodiary_http.dart';
import 'package:moodiary_semantic/moodiary_semantic.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'data/assistant.dart';
import 'data/assistant_tool_definitions.dart';
import 'data/chat_repository.dart';
import 'data/impl/rig_assistant.dart';
import 'data/llm_preset_repository.dart';
import 'data/llm_provider_repository.dart';
import 'data/memory_repository.dart';
import 'data/model_catalog_repository.dart';
import 'data/model_resolver.dart';

part 'assistant_providers.g.dart';

@Riverpod(keepAlive: true)
AssistantService assistantService(Ref ref) =>
    RigAssistantService(assistantToolContext(ref));

@Riverpod(keepAlive: true)
ChatRepository chatRepository(Ref ref) {
  final repository = ChatRepository(ref.watch(moodiaryDatabaseProvider));
  ref.onDispose(() => unawaited(repository.dispose()));
  return repository;
}

@Riverpod(keepAlive: true)
LlmProviderRepository llmProviderRepository(Ref ref) {
  final repository = LlmProviderRepository(
    ref.watch(moodiaryDatabaseProvider),
    ref.watch(secureKvStorageProvider),
  );
  ref.onDispose(() => unawaited(repository.dispose()));
  return repository;
}

@Riverpod(keepAlive: true)
LlmPresetRepository llmPresetRepository(Ref ref) =>
    LlmPresetRepository(ref.watch(httpClientProvider));

@Riverpod(keepAlive: true)
ModelCatalogRepository modelCatalogRepository(Ref ref) =>
    ModelCatalogRepository(ref.watch(httpClientProvider));

@Riverpod(keepAlive: true)
MemoryRepository memoryRepository(Ref ref) =>
    MemoryRepository(ref.watch(moodiaryDatabaseProvider));

@Riverpod(keepAlive: true)
AssistantSessionRegistry assistantSessionRegistry(Ref ref) {
  final presets = ref.watch(llmPresetRepositoryProvider);
  final providers = ref.watch(llmProviderRepositoryProvider);
  final resolver = ModelResolver(presets);
  final registry = AssistantSessionRegistry(
    AssistantSessionDeps(
      service: ref.watch(assistantServiceProvider),
      chats: ref.watch(chatRepositoryProvider),
      providers: providers,
      presets: presets,
      memories: ref.watch(memoryRepositoryProvider),
      index: ref.watch(embedIndexServiceProvider),
      resolver: resolver,
      configResolver: AssistantSessionConfigResolver(
        presets: presets,
        providers: providers,
        modelResolver: resolver,
      ),
    ),
  );
  ref.onDispose(registry.dispose);
  return registry;
}
