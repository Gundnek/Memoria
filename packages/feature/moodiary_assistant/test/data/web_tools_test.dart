import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:moodiary_assistant/src/data/assistant_tool_definitions.dart';
import 'package:moodiary_assistant/src/data/assistant_tools.dart';
import 'package:moodiary_assistant/src/data/impl/rig_assistant.dart';
import 'package:moodiary_assistant/src/data/memory_repository.dart';
import 'package:moodiary_assistant/src/data/web_page.dart';
import 'package:moodiary_assistant/src/data/web_search.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_http/moodiary_http.dart';

class _StubHttp extends IHttpClient {
  _StubHttp(this.responder, {this.contentType = 'text/html; charset=utf-8'});

  final Future<String> Function(String url, Map<String, dynamic>? query)
  responder;
  final String contentType;
  final List<String> calls = [];

  @override
  Future<HttpResponse<T>> request<T>(
    HttpMethod method,
    String url, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? headers,
    HttpBody? body,
    Duration? timeout,
    bool silent = false,
    bool plainText = false,
  }) async {
    calls.add(url);
    return HttpResponse<T>(
      statusCode: 200,
      data: await responder(url, query) as T,
      headers: {'content-type': contentType},
    );
  }

  @override
  Future<HttpResponse<Uint8List>> requestBytes(
    HttpMethod method,
    String url, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? headers,
    HttpBody? body,
    Duration? timeout,
    bool silent = false,
    bool? throwOnStatus,
  }) => throw UnimplementedError();

  @override
  Future<void> downloadFile(
    String url,
    String destPath, {
    Map<String, dynamic>? headers,
    void Function(int received, int total)? onProgress,
    Duration? timeout,
    bool silent = false,
    CancelToken? cancel,
  }) => throw UnimplementedError();

  @override
  Future<HttpResponse<Uint8List>> uploadFile(
    String url, {
    required String filePath,
    HttpMethod method = .post,
    Map<String, dynamic>? headers,
    void Function(int sent, int total)? onProgress,
    Duration? timeout,
    bool silent = false,
    bool? throwOnStatus,
    CancelToken? cancel,
  }) => throw UnimplementedError();
}

class _FakeSearch implements WebSearchProvider {
  String? query;
  int? limit;

  @override
  Future<List<WebSearchResult>> search(String query, {int limit = 5}) async {
    this.query = query;
    this.limit = limit;
    return [
      const WebSearchResult(
        title: 'Flutter',
        url: 'https://flutter.dev',
        snippet: 'UI toolkit',
      ),
    ];
  }
}

class _FakeDiaries extends Fake implements DiaryRepository {}

class _FakeTags extends Fake implements TagRepository {}

class _FakeCategories extends Fake implements CategoryRepository {}

class _FakeInsights extends Fake implements MoodInsightsRepository {}

class _FakeMemory extends Fake implements MemoryRepository {}

AssistantToolContext _context({WebSearchProvider? search, IHttpClient? http}) =>
    AssistantToolContext(
      diaries: _FakeDiaries(),
      tags: _FakeTags(),
      categories: _FakeCategories(),
      insights: _FakeInsights(),
      memory: _FakeMemory(),
      semantic: null,
      heifDecoder: null,
      httpClient: http,
      webSearch: search,
    );

Future<String> _dispatch(
  String name,
  Object? args,
  AssistantToolContext context,
) => dispatchAssistantTool(
  context: context,
  spec: AssistantToolRegistry.byId(name),
  toolName: name,
  argsJson: jsonEncode(args),
);

void main() {
  group('parseBingSearchHtml', () {
    test('extracts titles, decoded urls and snippets up to the limit', () {
      final encoded = base64Url
          .encode(utf8.encode('https://example.com/b'))
          .replaceAll('=', '');
      final html =
          '''
<html><body><ol>
<li class="b_algo"><h2><a href="https://example.com/a">Example <b>A</b></a></h2>
<div class="b_caption"><p class="b_lineclamp2">First snippet &amp; more.</p></div></li>
<li class="b_algo"><h2><a href="https://www.bing.com/ck/a?u=a1$encoded&amp;ntb=1">Example B</a></h2><p>Second snippet</p></li>
<li class="b_algo"><h2><a href="https://example.com/a">Duplicate</a></h2></li>
</ol></body></html>
''';
      final results = parseBingSearchHtml(html, limit: 5);
      expect(results, hasLength(2));
      expect(results[0].title, 'Example A');
      expect(results[0].url, 'https://example.com/a');
      expect(results[0].snippet, 'First snippet & more.');
      expect(results[1].url, 'https://example.com/b');
      expect(results[1].snippet, 'Second snippet');
      expect(parseBingSearchHtml(html, limit: 1), hasLength(1));
    });
  });

  group('parseBingRss', () {
    test('extracts items, unwraps CDATA, unescapes entities and dedupes', () {
      const rss = '''
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0"><channel>
<title>Bing: query</title>
<item><title>Example &amp; A</title><link>https://example.com/a</link><description>First snippet &amp; more.</description></item>
<item><title><![CDATA[Example B]]></title><link>https://example.com/b</link><description><![CDATA[Second &amp; snippet]]></description></item>
<item><title>Duplicate</title><link>https://example.com/a</link><description>dup</description></item>
<item><title>No link</title><description>skip me</description></item>
</channel></rss>
''';
      final results = parseBingRss(rss, limit: 5);
      expect(results, hasLength(2));
      expect(results[0].title, 'Example & A');
      expect(results[0].url, 'https://example.com/a');
      expect(results[0].snippet, 'First snippet & more.');
      expect(results[1].title, 'Example B');
      expect(results[1].url, 'https://example.com/b');
      expect(results[1].snippet, 'Second & snippet');
      expect(parseBingRss(rss, limit: 1), hasLength(1));
    });
  });

  group('parseDuckDuckGoHtml', () {
    test('unwraps uddg redirects and skips ads', () {
      final target = Uri.encodeQueryComponent('https://example.com/page');
      final html =
          '''
<html><body>
<div class="result result--ad"><h2 class="result__title"><a class="result__a" href="https://ads.example.com">Ad</a></h2></div>
<div class="result results_links"><div class="result__body">
<h2 class="result__title"><a class="result__a" href="//duckduckgo.com/l/?uddg=$target&amp;rut=x">Example <b>Page</b></a></h2>
<a class="result__snippet" href="https://example.com/page">Readable snippet.</a>
</div></div>
</body></html>
''';
      final results = parseDuckDuckGoHtml(html, limit: 5);
      expect(results, hasLength(1));
      expect(results.single.title, 'Example Page');
      expect(results.single.url, 'https://example.com/page');
      expect(results.single.snippet, 'Readable snippet.');
    });
  });

  group('validatePublicWebUrl', () {
    test('accepts public http(s) urls', () {
      for (final raw in [
        'https://example.com/a?b=1',
        'http://8.8.8.8/',
        'https://[2606:4700:4700::1111]/',
        'https://[2606:4700:4700:0:0:0:0:1111]/',
      ]) {
        expect(validatePublicWebUrl(raw).toString(), isNotEmpty);
      }
    });

    test('rejects non-http, local and private targets', () {
      for (final raw in [
        '',
        'ftp://example.com',
        'http://localhost:8080',
        'http://127.0.0.1',
        'http://10.0.0.1',
        'http://172.16.0.1',
        'http://192.168.1.1',
        'http://169.254.169.254',
        'http://[::1]/',
        'http://[0:0:0:0:0:0:0:1]/',
        'http://[::ffff:127.0.0.1]/',
        'http://[fe80::1]/',
        'http://foo.localhost/',
        'http://intranet',
        'http://127.1',
        'http://2130706433',
        'http://0177.0.0.1',
        'http://0x7f.0.0.1',
        'https://user:pass@example.com',
      ]) {
        expect(
          () => validatePublicWebUrl(raw),
          throwsA(isA<WebPageException>()),
          reason: raw,
        );
      }
    });
  });

  group('extractReadableHtml', () {
    test('keeps article text, drops script and navigation', () {
      final page = extractReadableHtml('''
<html><head><title>  Doc &amp; Title </title></head>
<body>
<nav>Nav junk</nav>
<main><article><h1>Heading</h1>
<p>First <a href="https://example.com">link</a> paragraph.</p>
<script>evil()</script>
<p>Second one.</p></article></main>
</body></html>
''');
      expect(page.title, 'Doc & Title');
      expect(page.text, contains('Heading'));
      expect(page.text, contains('First link paragraph.'));
      expect(page.text, contains('Second one.'));
      expect(page.text, isNot(contains('Nav junk')));
      expect(page.text, isNot(contains('evil()')));
      expect(page.fullLength, page.text.length);
    });

    test('falls back to og:title when title is empty and caps its length', () {
      final page = extractReadableHtml('''
<html><head><title>  </title>
<meta property="og:title" content="Open Graph Title"></head>
<body><article><p>Body</p></article></body></html>
''');
      expect(page.title, 'Open Graph Title');
      final long = extractReadableHtml(
        '<html><head><title>${'x' * 500}</title></head><body><p>B</p></body></html>',
      );
      expect(long.title.length, lessThanOrEqualTo(501));
    });
  });

  group('PublicWebSearchProvider', () {
    test('falls back to DuckDuckGo when Bing fails', () async {
      const ddg =
          '<div class="result"><a class="result__a" href="https://example.com/a">A</a><a class="result__snippet">S</a></div>';
      final http = _StubHttp((url, query) async {
        if (url.contains('bing.com')) {
          throw const HttpException(.connection, 'blocked');
        }
        return ddg;
      });
      final results = await PublicWebSearchProvider(http)
          .search('flutter', limit: 3);
      // Both Bing variants fail, so the chain reaches DuckDuckGo: 3 requests.
      expect(http.calls, hasLength(3));
      expect(results.single.url, 'https://example.com/a');
    });

    test('prefers Bing RSS and stops once it yields hits', () async {
      const rss =
          '<rss><channel><item><title>A</title><link>https://example.com/a</link><description>s</description></item></channel></rss>';
      final http = _StubHttp((url, query) async {
        if (url.contains('bing.com') && query?['format'] == 'rss') return rss;
        throw const HttpException(.connection, 'should not be reached');
      });
      final results = await PublicWebSearchProvider(http)
          .search('flutter', limit: 3);
      expect(http.calls, hasLength(1));
      expect(results.single.url, 'https://example.com/a');
    });
  });

  group('web tools dispatch', () {
    test(
      'web_search parses limit, calls provider and validates output',
      () async {
        final search = _FakeSearch();
        final out = await _dispatch('web_search', {
          'query': ' flutter ',
          'limit': 20,
        }, _context(search: search));
        final data = jsonDecode(out) as Map<String, dynamic>;
        expect(search.query, 'flutter');
        expect(search.limit, 8);
        expect(data['query'], 'flutter');
        expect(data['results'], [
          {
            'title': 'Flutter',
            'url': 'https://flutter.dev',
            'snippet': 'UI toolkit',
          },
        ]);
        final spec = AssistantToolRegistry.byId('web_search')!;
        expect(await spec.definition.output.validate(data), isEmpty);
      },
    );

    test('read_url fetches and extracts text', () async {
      final http = _StubHttp(
        (_, _) async => '<html><head><title>Page</title></head><body><article><p>Hello world</p><script>bad()</script></article></body></html>',
      );
      final out = await _dispatch('read_url', {
        'url': 'https://example.com/page',
      }, _context(http: http));
      final data = jsonDecode(out) as Map<String, dynamic>;
      expect(http.calls, ['https://example.com/page']);
      expect(data['title'], 'Page');
      expect(data['content'], 'Hello world');
      expect(data['truncated'], false);
      expect(data['fullLength'], 'Hello world'.length);
      final spec = AssistantToolRegistry.byId('read_url')!;
      expect(await spec.definition.output.validate(data), isEmpty);
    });

    test('read_url keeps plain text bodies', () async {
      final http = _StubHttp(
        (_, _) async => 'Line one\r\n\r\nLine two',
        contentType: 'text/plain; charset=utf-8',
      );
      final out = await _dispatch('read_url', {
        'url': 'https://example.com/raw.txt',
      }, _context(http: http));
      final data = jsonDecode(out) as Map<String, dynamic>;
      expect(data['title'], '');
      expect(data['content'], 'Line one\n\nLine two');
    });

    test('read_url clamps maxChars and reports truncation', () async {
      final body = 'a' * 5000;
      final http = _StubHttp(
        (_, _) async => body,
        contentType: 'text/plain; charset=utf-8',
      );
      final out = await _dispatch('read_url', {
        'url': 'https://example.com/long',
        'maxChars': 10,
      }, _context(http: http));
      final data = jsonDecode(out) as Map<String, dynamic>;
      expect(data['content'], hasLength(webPageMinChars));
      expect(data['truncated'], true);
      expect(data['fullLength'], body.length);
    });

    test('read_url rejects private addresses before any request', () async {
      final http = _StubHttp((_, _) async => 'should not fetch');
      final out = await _dispatch('read_url', {
        'url': 'http://127.0.0.1/admin',
      }, _context(http: http));
      expect(out, startsWith('Failed:'));
      expect(http.calls, isEmpty);
    });

    test('both tools fail clearly when web access is not wired', () async {
      expect(
        await _dispatch('web_search', {'query': 'x'}, _context()),
        startsWith('Failed:'),
      );
      expect(
        await _dispatch('read_url', {'url': 'https://example.com'}, _context()),
        startsWith('Failed:'),
      );
    });
  });
}
