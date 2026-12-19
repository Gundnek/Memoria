import 'package:moodiary_assistant/src/data/assistant_defs.dart';
import 'package:moodiary_assistant/src/data/llm_preset_repository.dart';
import 'package:moodiary_assistant/src/data/llm_provider_repository.dart';
import 'package:moodiary_assistant/src/data/model_resolver.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

/// A snapshot of the provider/model/key/capability resolution for one chat
/// session, shared by the chat page (UI) and the session runtime controller.
///
/// Resolution mirrors the page's original `_refreshReady` logic exactly,
/// including pinned session provider/model fallbacks and reasoning levels.
class AssistantSessionConfig {
  const AssistantSessionConfig({
    required this.provider,
    required this.modelId,
    required this.activeModel,
    required this.apiKey,
    required this.providers,
    required this.providerMissing,
    required this.catalogMissing,
    required this.modelMissing,
    required this.reasoningLevels,
    required this.reasoningLevel,
    required this.contextLimit,
    required this.maxTokens,
    required this.canUseTools,
    required this.canSendImage,
  });

  static const AssistantSessionConfig empty = AssistantSessionConfig(
    provider: null,
    modelId: '',
    activeModel: null,
    apiKey: '',
    providers: {},
    providerMissing: false,
    catalogMissing: false,
    modelMissing: false,
    reasoningLevels: [],
    reasoningLevel: null,
    contextLimit: assistantDefaultContextBudget,
    maxTokens: assistantFallbackMaxTokens,
    canUseTools: true,
    canSendImage: false,
  );

  final LlmProvider? provider;

  /// Resolved model id (empty when no provider).
  final String modelId;

  final LlmModelPreset? activeModel;

  /// Empty when no key is configured.
  final String apiKey;

  final Map<String, LlmProvider> providers;

  final bool providerMissing;
  final bool catalogMissing;
  final bool modelMissing;

  final List<String> reasoningLevels;

  /// Page/session reasoning selection: `null` means follow model, empty means
  /// off, otherwise a concrete level id.
  final String? reasoningLevel;

  final int contextLimit;
  final int maxTokens;
  final bool canUseTools;
  final bool canSendImage;

  String get providerId => provider?.id ?? '';

  bool get ready => provider != null && apiKey.isNotEmpty;

  String get effectiveLevel =>
      effectiveReasoningLevel(stored: reasoningLevel, levels: reasoningLevels);

  bool get historyAllowsImages {
    final model = activeModel;
    if (model != null) return model.acceptsImage;
    final provider = this.provider;
    if (provider == null || provider.isPreset) return true;
    return provider.attachment;
  }
}

/// Model resolution shared by the page and the runtime controller.
class AssistantSessionConfigResolver {
  AssistantSessionConfigResolver({
    required this.presets,
    required this.providers,
    ModelResolver? modelResolver,
  }) : resolver = modelResolver ?? ModelResolver(presets);

  final LlmPresetRepository presets;
  final LlmProviderRepository providers;
  final ModelResolver resolver;

  static ({bool tools, bool attachment}) capabilitiesFor(
    LlmProvider? provider,
    LlmModelPreset? model,
  ) {
    if (provider == null) return const (tools: true, attachment: false);
    if (model != null) {
      return (tools: model.toolCall, attachment: model.acceptsImage);
    }
    if (provider.isPreset) return const (tools: true, attachment: false);
    return (tools: provider.toolCall, attachment: provider.attachment);
  }

  Future<AssistantSessionConfig> resolve({
    required ChatSession? session,
    required String stagedProviderId,
    required String currentModelId,
    required String? reasoningLevel,
  }) async {
    final pinned = session == null || session.providerId.isEmpty
        ? null
        : await providers.getProvider(session.providerId);
    final staged = pinned != null || stagedProviderId.isEmpty
        ? null
        : await providers.getProvider(stagedProviderId);
    final lastId = MoodiaryKVs.assistantLastProviderId.get() ?? '';
    final last = pinned != null || staged != null || lastId.isEmpty
        ? null
        : await providers.getProvider(lastId);
    final provider =
        pinned ?? staged ?? last ?? await providers.getActiveProvider();
    final providerMissing =
        session != null && session.providerId.isNotEmpty && pinned == null;
    final all = await providers.getAllProviders();
    final providersById = {for (final p in all) p.id: p};
    final key = provider == null ? null : await providers.getKey(provider.id);
    final lastModel = MoodiaryKVs.assistantLastModelId.get() ?? '';
    final wanted = pinned != null && (session?.model.isNotEmpty ?? false)
        ? session!.model
        : providerMissing
        ? (provider?.defaultModel ?? '')
        : currentModelId.isNotEmpty
        ? currentModelId
        : last != null && lastModel.isNotEmpty
        ? lastModel
        : (provider?.defaultModel ?? '');
    final resolved = provider == null
        ? null
        : resolver.resolve(provider, wanted);
    final model = resolved?.preset;
    final catalogMissing =
        provider != null && provider.isPreset && presets.cachedAt == 0;
    final modelMissing =
        provider != null &&
        provider.isPreset &&
        !catalogMissing &&
        model == null &&
        (resolved?.modelId.isNotEmpty ?? false);
    final caps = capabilitiesFor(provider, model);
    final levels = provider == null
        ? const <String>[]
        : resolver.levelsForPreset(provider, model);
    return AssistantSessionConfig(
      provider: provider,
      modelId: resolved?.modelId ?? '',
      activeModel: model,
      apiKey: key ?? '',
      providers: Map.unmodifiable(providersById),
      providerMissing: providerMissing,
      catalogMissing: catalogMissing,
      modelMissing: modelMissing,
      reasoningLevels: List.unmodifiable(levels),
      reasoningLevel: reasoningLevel,
      contextLimit: model?.contextLimit ?? assistantDefaultContextBudget,
      maxTokens: maxTokensFor(model?.outputLimit),
      canUseTools: caps.tools,
      canSendImage: caps.attachment,
    );
  }
}
