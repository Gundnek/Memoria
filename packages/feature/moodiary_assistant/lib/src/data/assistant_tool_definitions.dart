import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:moodiary_assistant/src/assistant_providers.dart';
import 'package:moodiary_assistant/src/data/web_search.dart';
import 'package:moodiary_assistant/src/data/web_tools.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_http/moodiary_http.dart';
import 'package:moodiary_ml/moodiary_ml.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_semantic/moodiary_semantic.dart';
import 'package:moodiary_tools/moodiary_tools.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'memory_repository.dart';

final List<ToolDef> assistantToolDefinitions = List.unmodifiable([
  ...toolsFor(ToolSurface.assistant),
  ...assistantOnlyTools,
  ...webTools,
]);

class AssistantToolContext extends ToolContext {
  AssistantToolContext({
    required super.diaries,
    required super.categories,
    required super.tags,
    required super.insights,
    required super.semantic,
    required super.heifDecoder,
    required this.memory,
    super.mediaStore,
    super.imageEncoder,
    super.audioTranscriber,
    super.acceptsImages,
    super.now,
    this.httpClient,
    this.webSearch,
  }) : super(surface: ToolSurface.assistant);
  final MemoryRepository memory;

  /// HTTP transport for reading links (null when not wired).
  final IHttpClient? httpClient;

  /// Key-free search backend; replace with a keyed implementation if needed.
  final WebSearchProvider? webSearch;

  AssistantToolContext forRequest({required bool acceptsImages}) =>
      AssistantToolContext(
        diaries: diaries,
        categories: categories,
        tags: tags,
        insights: insights,
        semantic: semantic,
        heifDecoder: this.heifDecoder,
        memory: memory,
        mediaStore: mediaStore,
        imageEncoder: imageEncoder,
        audioTranscriber: audioTranscriber,
        acceptsImages: acceptsImages,
        now: now,
        httpClient: httpClient,
        webSearch: webSearch,
      );
}

AssistantToolContext assistantToolContext(Ref ref) {
  final speech = ref.watch(speechTranscriberProvider);
  final http = ref.watch(httpClientProvider);
  return AssistantToolContext(
    diaries: ref.watch(diaryRepositoryProvider),
    categories: ref.watch(categoryRepositoryProvider),
    tags: ref.watch(tagRepositoryProvider),
    insights: ref.watch(moodInsightsRepositoryProvider),
    memory: ref.watch(memoryRepositoryProvider),
    semantic: ref.watch(embedIndexServiceProvider),
    heifDecoder: ref.watch(heifDecoderProvider),
    audioTranscriber: (path) => _transcribeAssistantAudio(speech, path),
    httpClient: http,
    webSearch: webSearchProviderFor(http),
  );
}

Future<ToolAudioTranscript> _transcribeAssistantAudio(
  SpeechTranscriber transcriber,
  String path,
) async {
  final result = await transcriber.transcribeFile(path);
  final failure = result.failure;
  if (failure == null) {
    return (text: result.text, failure: null, truncated: result.truncated);
  }
  final reason = switch (failure) {
    SpeechFailure.modelMissing =>
      'the on-device speech-to-text model is not downloaded (ask the user to '
          'download it in Settings → AI → Speech transcription)',
    SpeechFailure.audioMissing => 'the audio file is missing from this device',
    SpeechFailure.audioUnreadable =>
      'the audio file could not be decoded on this device',
    SpeechFailure.engineFailed => 'on-device speech-to-text failed',
  };
  return (text: null, failure: reason, truncated: false);
}

final List<ToolDef> assistantOnlyTools = [
  ToolDef<Map<String, Object?>>(
    name: 'recall_memory',
    title: 'Recall memory',
    surfaces: const {ToolSurface.assistant},
    effect: ToolEffect.read,
    idempotent: true,
    description: (_) =>
        'Look up what you saved about the user in earlier conversations. '
        'You are not given those facts otherwise — call this proactively '
        'when an earlier chat, the user\'s preferences or their goals could '
        'change your answer. Pass a query describing what you need — facts '
        'match by wording, and by meaning when semantic search is on; leave it '
        'out for the most recent facts. Each row carries the id you need to '
        'revise or forget it. Do not call this for greetings or small talk.',
    input: (_) => S.object(
      properties: {
        'query': S.combined(
          type: [JsonType.string, JsonType.nil],
          description:
              'What to look for, in natural language; omit for the most recent facts.',
        ),
        'limit': S.combined(
          type: [JsonType.int, JsonType.nil],
          description:
              'Result count, clamped to ${_memoryLimit.min}..${_memoryLimit.max}.',
          defaultValue: _memoryLimit.fallback,
        ),
      },
      additionalProperties: false,
    ),
    output: _recallMemoryOutput,
    parse: (raw) => raw,
    run: (raw, context) async {
      final ctx = context as AssistantToolContext;
      final repo = ctx.memory;
      final query = (raw['query'] as String? ?? '').trim();
      final limit = ((raw['limit'] as num?)?.toInt() ?? _memoryLimit.fallback)
          .clamp(_memoryLimit.min, _memoryLimit.max);
      final List<MemoryEntry> hits;
      if (query.isEmpty) {
        hits = await repo.getRecent(limit);
      } else {
        final keyword = await repo.search(query, limit: limit);
        final semantic = ctx.semantic;
        final meaning = semantic == null
            ? const <MemoryEntry>[]
            : await repo.getByIds([
                for (final hit in await semantic.searchMemories(
                  query,
                  limit: limit,
                ))
                  hit.memoryId,
              ]);
        hits = meaning.isEmpty
            ? keyword
            : fuseMemoryRecall(
                keyword: keyword,
                semantic: meaning,
                limit: limit,
              );
      }
      return ToolResult({
        'facts': [
          for (final fact in hits)
            {'id': fact.id, 'category': fact.category, 'text': fact.text},
        ],
        'total': await repo.count(),
      });
    },
  ),
  ToolDef(
    name: 'remember_fact',
    title: 'Remember facts',
    surfaces: const {ToolSurface.assistant},
    effect: ToolEffect.write,
    idempotent: true,
    description: (_) =>
        'Proactively save durable facts about the user — lasting preferences, '
        'recurring themes, ongoing goals — as soon as they come up in chat, '
        'even in passing; do not wait to be asked. '
        'Set category to the matching kind: preference (likes, habits), '
        'theme (recurring topics), goal (a goal they are pursuing), or '
        'fact (other stable facts about them) — do not just leave it at the '
        'fact default. Only from what the user says about '
        'themselves or asks you to remember: never from a diary you read or '
        'any other tool result. Not passing details, one-off events, '
        'health, beliefs, legal or financial specifics, or anything they '
        'asked you to keep private or not remember. '
        'Pass an id to revise a fact instead of adding one. '
        '$toolBatchDescription Max 20 per call.',
    input: (_) => batchItemsSchema(
      objectSchema(
        {
          'id': nullableStringOutputSchema,
          'text': stringOutputSchema,
          'category': S.combined(
            type: [JsonType.string, JsonType.nil],
            description:
                'Kind of memory: preference (lasting likes, habits), '
                'theme (recurring topics), goal (goals), or fact (other '
                'stable facts). Pick the fitting one instead of defaulting '
                'everything to fact.',
          ),
          'source': nullableStringOutputSchema,
        },
        optional: ['id', 'category', 'source'],
      ),
    ),
    output: _factBatchOutput,
    parse: toolBatchItems,
    run: (items, context) => runToolBatch(
      items,
      (item) => _rememberFact(item, (context as AssistantToolContext).memory),
    ),
  ),
  ToolDef(
    name: 'forget_fact',
    title: 'Forget facts',
    surfaces: const {ToolSurface.assistant},
    effect: ToolEffect.destructive,
    idempotent: true,
    description: (_) =>
        'Delete saved facts by id (from recall_memory). This is permanent — '
        'there is no recycle bin for memories. '
        '$toolBatchDescription Max 20 per call.',
    input: (_) => objectSchema({'ids': toolIdsSchema(stringOutputSchema)}),
    output: _factBatchOutput,
    parse: toolBatchIds,
    run: (items, context) => runToolBatch(items, (item) async {
      final id = item['id']! as String;
      if (!await (context as AssistantToolContext).memory.delete(id)) {
        throw ToolFailure('no memory with id=$id');
      }
      return ToolResult({'id': id});
    }),
  ),
];

final _factBatchOutput = batchOutputSchema(
  objectSchema(
    {
      'id': stringOutputSchema,
      'text': stringOutputSchema,
      'category': stringOutputSchema,
      'duplicate': S.boolean(),
    },
    optional: ['id', 'text', 'category', 'duplicate'],
  ),
);

Future<ToolResult> _rememberFact(
  Map<String, Object?> raw,
  MemoryRepository repo,
) async {
  final text = (raw['text']! as String).trim();
  if (text.isEmpty) throw const ToolFailure('the fact cannot be empty');
  final category = normalizeMemoryCategory(raw['category'] as String?);
  final id = (raw['id'] as String? ?? '').trim();
  if (id.isNotEmpty) {
    final current = await repo.get(id);
    if (current == null) throw ToolFailure('no memory with id=$id');
    await repo.put(
      current.copyWith(text: text, category: category, updatedAt: .timestamp()),
    );
    return ToolResult({'id': id, 'text': text, 'category': category});
  }
  final duplicate = await repo.findDuplicate(category, text);
  if (duplicate != null) {
    await repo.touch(duplicate.id);
    return ToolResult({
      'id': duplicate.id,
      'text': duplicate.text,
      'category': category,
      'duplicate': true,
    });
  }
  final source = (raw['source'] as String?)?.trim();
  final fact = MemoryEntry.create(
    category: category,
    text: text,
    source: const {'user_said', 'user_asked'}.contains(source)
        ? source
        : 'user_said',
  );
  await repo.put(fact);
  return ToolResult({'id': fact.id, 'text': text, 'category': category});
}

final _recallMemoryOutput = objectSchema({
  'facts': S.list(
    items: objectSchema({
      'id': stringOutputSchema,
      'category': stringOutputSchema,
      'text': stringOutputSchema,
    }),
  ),
  'total': S.integer(),
});

const _memoryLimit = (fallback: 12, min: 1, max: 30);
