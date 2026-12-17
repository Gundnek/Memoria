import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:moodiary_assistant/src/data/assistant_defs.dart';
import 'package:moodiary_assistant/src/data/assistant_tool_definitions.dart';
import 'package:moodiary_assistant/src/data/assistant_tools.dart';
import 'package:moodiary_assistant/src/data/impl/rig_assistant.dart';
import 'package:moodiary_assistant/src/data/memory_repository.dart';
import 'package:moodiary_content/moodiary_content.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_storage/testing.dart';
import 'package:moodiary_tools/moodiary_tools.dart';

void main() {
  late MoodiaryDatabase db;
  late AssistantToolContext context;
  setUp(() {
    db = MoodiaryDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    context = AssistantToolContext(
      diaries: DiaryRepository(db),
      tags: TagRepository(db),
      categories: CategoryRepository(db),
      insights: MoodInsightsRepository(db),
      memory: MemoryRepository(db),
      semantic: null,
      heifDecoder: null,
    );
    KVStore.installForTesting(MemoryKVStorage());
    addTearDown(KVStore.resetForTesting);
  });
  Future<String> dispatch(String name, Object? args) => dispatchAssistantTool(
    context: context,
    spec: AssistantToolRegistry.byId(name),
    toolName: name,
    argsJson: jsonEncode(args),
  );

  test('dispatch validates and serializes compact JSON; malformed calls return Failed', () async {
    final out = await dispatch('create_diary', {
      'items': [
        {'content': 'Hello'},
      ],
    });
    expect(out, jsonEncode(jsonDecode(out)));
    expect(jsonDecode(out)['results'].single['ok'], true);
    expect(
      await dispatch('create_diary', {'items': []}),
      startsWith('Failed:'),
    );
    expect(
      await dispatch('get_diary', {'id': 'bad shape'}),
      startsWith('Failed:'),
    );
    expect(await dispatch('unknown', {}), 'Failed: unknown tool "unknown".');
    expect(
      await dispatchAssistantTool(
        context: context,
        spec: AssistantToolRegistry.byId('get_diary'),
        toolName: 'get_diary',
        argsJson: '[',
      ),
      startsWith('Failed:'),
    );
    expect(
      await dispatch('get_diary_links', {'id': 'missing'}),
      startsWith('Failed:'),
    );
  });

  test(
    'the assistant catalog shares definitions and filters current allowlists',
    () {
      final live = AssistantToolRegistry.specs.map((spec) => spec.id).toSet();
      expect(live, AssistantTool.values.map((tool) => tool.id).toSet());
      for (final tool in moodiaryTools.where(
        (def) => def.surfaces.contains(ToolSurface.assistant),
      )) {
        expect(
          identical(AssistantToolRegistry.byId(tool.name)!.definition, tool),
          true,
        );
      }
      expect(live, containsAll(['list_diary_media', 'read_diary_media']));
      expect(
        AssistantToolRegistry.specsFor(['get_diary', 'list_categories'])
            .map((spec) => spec.id),
        ['get_diary', 'list_categories'],
      );
      expect(
        toolIdsWithoutMemory().toSet().intersection({
          'recall_memory',
          'remember_fact',
          'forget_fact',
        }),
        isEmpty,
      );
    },
  );

  test('JSON summaries count completed results and support no-argument stored records', () {
    String summarize(String name, Map<String, Object?> data) =>
        AssistantToolRegistry.byId(name)!.summaryOf({}, jsonEncode(data));
    expect(
      summarize('get_diary', {
        'diaries': [
          {'id': 'a'},
        ],
        'missing': ['b'],
      }),
      l10n.assistant.toolRead(count: 1),
    );
    expect(
      summarize('search_diaries', {'total': 47, 'hits': []}),
      l10n.assistant.toolMatched(count: 47),
    );
    expect(
      summarize('create_diary', {
        'results': [
          {
            'ok': true,
            'diary': {'excerpt': 'Saved'},
          },
        ],
      }),
      'Saved',
    );
    expect(
      summarize('update_diary', {
        'results': [
          {'ok': true},
          {'ok': false, 'error': 'missing'},
        ],
      }),
      l10n.assistant.toolBatchOutcome(succeeded: 1, failed: 1),
    );
    expect(
      summarize('list_tags', {
        'tags': [
          {'tag': 'travel'},
        ],
      }),
      l10n.assistant.toolListed(count: 1),
    );
    expect(
      summarize('list_diary_media', {'count': 0}),
      l10n.assistant.toolNoMatch,
    );
    expect(
      summarize('list_diary_media', {'count': 2}),
      l10n.assistant.toolListed(count: 2),
    );
    expect(
      summarize('read_diary_media', {'attached': true}),
      l10n.assistant.toolMediaAttached,
    );
    expect(
      summarize('read_diary_media', {'attached': false, 'transcript': '今天很开心'}),
      l10n.assistant.toolMediaTranscribed,
    );
    expect(
      summarize('read_diary_media', {'attached': false, 'note': 'metadata'}),
      l10n.assistant.toolMediaMetaOnly,
    );
    expect(
      summarize('web_search', {
        'query': 'x',
        'results': [
          {'title': 't', 'url': 'u', 'snippet': 's'},
        ],
      }),
      l10n.assistant.toolWebResults(count: 1),
    );
    expect(
      summarize('web_search', {'query': 'x', 'results': []}),
      l10n.assistant.toolNoMatch,
    );
    // Regression: search hits carry no `ok` field and must not be read as a
    // batch of failed writes (this mislabelled 5 hits as "0 succeeded 5 failed").
    expect(
      summarize('web_search', {
        'query': '今日国际新闻',
        'results': [
          for (var i = 0; i < 5; i++)
            {'title': 't$i', 'url': 'https://e.com/$i', 'snippet': 's$i'},
        ],
      }),
      l10n.assistant.toolWebResults(count: 5),
    );
    expect(
      summarize('read_url', {
        'url': 'https://example.com',
        'title': 't',
        'content': 'c',
        'truncated': false,
        'fullLength': 1,
      }),
      l10n.assistant.toolPageRead,
    );
  });

  test('cached summaries follow language changes in stored records', () async {
    final locale = LocaleSettings.currentLocale;
    addTearDown(() => LocaleSettings.setLocale(locale));
    final call = AssistantToolCall(
      callId: 'read',
      name: 'get_diary',
      argsJson: '{}',
      result: jsonEncode({
        'diaries': [
          {'id': 'entry'},
        ],
      }),
      done: true,
    );
    for (final locale in [AppLocale.en, AppLocale.zh]) {
      await LocaleSettings.setLocale(locale);
      AssistantToolRegistry.prepare(call);
      expect(
        AssistantToolRegistry.summaryOf(call),
        l10n.assistant.toolRead(count: 1),
      );
      expect(
        AssistantToolRegistry.recordOf([call]),
        contains(l10n.assistant.toolRead(count: 1)),
      );
    }
  });

  test(
    'assistant-only definitions validate outputs and preserve memory behavior',
    () async {
      Future<Map<String, Object?>> call(
        String name,
        Map<String, Object?> args,
      ) async {
        final def = assistantOnlyTools.firstWhere((tool) => tool.name == name);
        final result = await def.call(args, context);
        expect(await def.output.validate(result.data), isEmpty, reason: name);
        return result.data;
      }

      final remembered = await call('remember_fact', {
        'items': [
          {'text': 'Quiet replies', 'category': 'preference'},
          {'text': 'A goal', 'category': 'goal'},
        ],
      });
      final id = (remembered['results'] as List).first['id'];
      final duplicate = await call('remember_fact', {
        'items': [
          {'text': 'Quiet replies', 'category': 'preference'},
        ],
      });
      expect((duplicate['results'] as List).single['duplicate'], true);
      await call('remember_fact', {
        'items': [
          {'id': id, 'text': 'Revised', 'category': 'fact'},
        ],
      });
      final recall = await call('recall_memory', {});
      expect(recall['total'], 2);
      expect((recall['facts'] as List).length, 2);
      final forgotten = await call('forget_fact', {
        'ids': [id, 'missing'],
      });
      expect((forgotten['results'] as List).map((row) => row['ok']), [
        true,
        false,
      ]);
    },
  );

  test('media results travel in an envelope the Rust bridge unwraps', () async {
    final root = Directory.systemTemp.createTempSync('assistant-media-');
    addTearDown(() => root.deleteSync(recursive: true));
    final image = File('${root.path}/image/photo.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4]);
    final diary = withDerivedMedia(
      Diary(
        id: 'diary-media',
        content: jsonEncode(
          TiptapContent.newDoc([
            {
              'type': 'paragraph',
              'content': [
                {'type': 'text', 'text': 'body'},
              ],
            },
            {
              'type': 'image',
              'attrs': {'src': 'photo.png'},
            },
          ]),
        ),
        contentText: 'body',
        time: DateTime.utc(2026, 1, 1),
        lastModified: DateTime.utc(2026, 1, 1),
        show: true,
        imageName: const [],
        audioName: const [],
        videoName: const [],
        tagIds: const [],
        type: 'tiptap',
      ),
    );
    await context.diaries.insertADiary(diary);
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 5, 6]);
    String? encodedFrom;
    final mediaContext = AssistantToolContext(
      diaries: context.diaries,
      categories: context.categories,
      tags: context.tags,
      insights: context.insights,
      memory: context.memory,
      semantic: null,
      heifDecoder: null,
      mediaStore: DiaryMediaStore(
        pathOf: (kind, name) => '${root.path}/$kind/$name',
      ),
      imageEncoder: (path, {required maxEdge, required quality}) async {
        encodedFrom = path;
        expect(maxEdge, 1024);
        expect(quality, 80);
        return jpeg;
      },
    );
    expect(image.existsSync(), isTrue);
    final out = await dispatchAssistantTool(
      context: mediaContext.forRequest(acceptsImages: true),
      spec: AssistantToolRegistry.byId('read_diary_media'),
      toolName: 'read_diary_media',
      argsJson: jsonEncode({'id': 'diary-media', 'name': 'photo.png'}),
    );
    final envelope = jsonDecode(out) as Map<String, dynamic>;
    expect(envelope[assistantToolMediaEnvelopeKey], 1);
    expect(envelope['images'], [
      {'data': base64Encode(jpeg), 'mimeType': 'image/jpeg'},
    ]);
    final data = jsonDecode(envelope['text'] as String) as Map<String, dynamic>;
    expect(data['attached'], true);
    expect(data['attachedBytes'], jpeg.length);
    expect(encodedFrom, '${root.path}/image/photo.png');

    final blocked = await dispatchAssistantTool(
      context: mediaContext.forRequest(acceptsImages: false),
      spec: AssistantToolRegistry.byId('read_diary_media'),
      toolName: 'read_diary_media',
      argsJson: jsonEncode({'id': 'diary-media', 'name': 'photo.png'}),
    );
    final blockedData = jsonDecode(blocked) as Map<String, dynamic>;
    expect(blockedData.containsKey(assistantToolMediaEnvelopeKey), isFalse);
    expect(blockedData['attached'], false);
  });
}
