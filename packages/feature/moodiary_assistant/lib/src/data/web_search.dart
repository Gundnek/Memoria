import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:moodiary_http/moodiary_http.dart';

const Map<String, String> webBrowserHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
  'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
  'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
};

class WebSearchResult {
  const WebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
  });

  final String title;
  final String url;
  final String snippet;

  Map<String, Object?> toJson() => {
    'title': title,
    'url': url,
    'snippet': snippet,
  };
}

class WebSearchException implements Exception {
  const WebSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Key-free public search port. Swap the implementation to use a keyed backend.
abstract interface class WebSearchProvider {
  Future<List<WebSearchResult>> search(String query, {int limit = 5});
}

WebSearchProvider webSearchProviderFor(IHttpClient http) =>
    PublicWebSearchProvider(http);

/// Default provider: scrapes the public HTML results of Bing, falling back to
/// DuckDuckGo HTML. Both are key-free and may break or rate-limit at any time.
class PublicWebSearchProvider implements WebSearchProvider {
  PublicWebSearchProvider(
    this._http, {
    this.timeout = const Duration(seconds: 10),
  });

  final IHttpClient _http;
  final Duration timeout;

  @override
  Future<List<WebSearchResult>> search(String query, {int limit = 5}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final bounded = limit.clamp(1, 8);
    var anyResponded = false;
    Object? lastError;
    for (final engine in _SearchEngine.values) {
      try {
        final results = switch (engine) {
          // Bing RSS first: structured XML (stable parsing, clean target URLs,
          // stronger hits) and reachable in regions where the HTML endpoint or
          // DuckDuckGo is blocked or rewritten.
          _SearchEngine.bingRss => parseBingRss(
            await _fetch('https://www.bing.com/search', {
              'format': 'rss',
              'q': trimmed,
              'count': '$bounded',
            }),
            limit: bounded,
          ),
          _SearchEngine.bing => parseBingSearchHtml(
            await _fetch('https://www.bing.com/search', {
              'q': trimmed,
              'count': '$bounded',
            }),
            limit: bounded,
          ),
          _SearchEngine.duckDuckGo => parseDuckDuckGoHtml(
            await _fetch('https://html.duckduckgo.com/html/', {'q': trimmed}),
            limit: bounded,
          ),
        };
        anyResponded = true;
        if (results.isNotEmpty) return results;
      } catch (error) {
        lastError = error;
      }
    }
    if (!anyResponded && lastError != null) {
      throw WebSearchException('$lastError');
    }
    return const [];
  }

  Future<String> _fetch(String url, Map<String, dynamic> query) async {
    final response = await _http.get<String>(
      url,
      query: query,
      headers: webBrowserHeaders,
      timeout: timeout,
      silent: true,
      plainText: true,
    );
    return response.data ?? '';
  }
}

enum _SearchEngine { bingRss, bing, duckDuckGo }

List<WebSearchResult> parseBingSearchHtml(String source, {required int limit}) {
  final document = html.parse(source);
  final results = <WebSearchResult>[];
  final seen = <String>{};
  for (final item in document.querySelectorAll('li.b_algo')) {
    if (results.length >= limit) break;
    final anchor = item.querySelector('h2 a') ?? item.querySelector('a');
    final href = anchor?.attributes['href'];
    if (href == null) continue;
    final url = _normalizeResultUrl(href);
    if (url == null || !seen.add(url)) continue;
    final title = _cleanText(anchor?.text ?? '', maxChars: 300);
    if (title.isEmpty) continue;
    final snippetNode =
        item.querySelector('p') ?? item.querySelector('.b_caption');
    results.add(
      WebSearchResult(
        title: title,
        url: url,
        snippet: _cleanText(snippetNode?.text ?? '', maxChars: 800),
      ),
    );
  }
  return results;
}

List<WebSearchResult> parseDuckDuckGoHtml(String source, {required int limit}) {
  final document = html.parse(source);
  final results = <WebSearchResult>[];
  final seen = <String>{};
  for (final item in document.querySelectorAll('.result')) {
    if (results.length >= limit) break;
    if (item.classes.contains('result--ad')) continue;
    final anchor =
        item.querySelector('a.result__a') ??
        item.querySelector('.result__title a');
    final href = anchor?.attributes['href'];
    if (href == null) continue;
    final url = _normalizeResultUrl(href, duckDuckGo: true);
    if (url == null || !seen.add(url)) continue;
    final title = _cleanText(anchor?.text ?? '', maxChars: 300);
    if (title.isEmpty) continue;
    final snippetNode = item.querySelector('.result__snippet');
    results.add(
      WebSearchResult(
        title: title,
        url: url,
        snippet: _cleanText(snippetNode?.text ?? '', maxChars: 800),
      ),
    );
  }
  return results;
}

/// Parses Bing's RSS endpoint (`?format=rss`): each `<item>` carries a clean
/// `<link>` target (no redirect wrapper), a `<title>` and a `<description>`.
/// Structured XML, so it survives HTML redesigns that break [parseBingSearchHtml].
List<WebSearchResult> parseBingRss(String source, {required int limit}) {
  final results = <WebSearchResult>[];
  final seen = <String>{};
  for (final item in _rssItems(source)) {
    if (results.length >= limit) break;
    final url = _normalizeResultUrl(
      _unescapeXml(_firstTagBody(item, 'link') ?? ''),
    );
    if (url == null || !seen.add(url)) continue;
    final title = _cleanText(
      _unescapeXml(_firstTagBody(item, 'title') ?? ''),
      maxChars: 300,
    );
    if (title.isEmpty) continue;
    results.add(
      WebSearchResult(
        title: title,
        url: url,
        snippet: _cleanText(
          _unescapeXml(_firstTagBody(item, 'description') ?? ''),
          maxChars: 800,
        ),
      ),
    );
  }
  return results;
}

Iterable<String> _rssItems(String source) => RegExp(
  r'<item[^>]*>(.*?)</item>',
  dotAll: true,
  caseSensitive: false,
).allMatches(source).map((m) => m.group(1) ?? '');

String? _firstTagBody(String xml, String tag) {
  final match = RegExp(
    '<$tag[^>]*>(.*?)</$tag>',
    dotAll: true,
    caseSensitive: false,
  ).firstMatch(xml);
  if (match == null) return null;
  var body = match.group(1) ?? '';
  final cdata = RegExp(
    r'^<!\[CDATA\[(.*)\]\]>$',
    dotAll: true,
  ).firstMatch(body.trim());
  if (cdata != null) body = cdata.group(1) ?? '';
  return body;
}

String _unescapeXml(String raw) => raw
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String _cleanText(String text, {required int maxChars}) {
  final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (cleaned.length <= maxChars) return cleaned;
  var end = maxChars;
  if (end > 0 &&
      cleaned.codeUnitAt(end - 1) >= 0xD800 &&
      cleaned.codeUnitAt(end - 1) <= 0xDBFF) {
    end--;
  }
  return '${cleaned.substring(0, end)}…';
}

String? _normalizeResultUrl(String href, {bool duckDuckGo = false}) {
  var raw = href.trim();
  if (raw.isEmpty) return null;
  if (raw.startsWith('//')) raw = 'https:$raw';
  var uri = Uri.tryParse(raw);
  if (uri == null) return null;
  if (duckDuckGo &&
      _isHostOrSubdomain(uri.host, 'duckduckgo.com') &&
      uri.path.startsWith('/l/')) {
    final target = uri.queryParameters['uddg'];
    final parsed = target == null ? null : Uri.tryParse(target);
    if (parsed != null) uri = parsed;
  }
  if (_isHostOrSubdomain(uri.host, 'bing.com') && uri.path.startsWith('/ck/')) {
    final encoded = uri.queryParameters['u'];
    if (encoded != null && encoded.startsWith('a1')) {
      final decoded = _decodeBase64Url(encoded.substring(2));
      final parsed = decoded == null ? null : Uri.tryParse(decoded);
      if (parsed != null &&
          (parsed.scheme == 'http' || parsed.scheme == 'https')) {
        uri = parsed;
      }
    }
  }
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (uri.host.isEmpty) return null;
  return uri.toString();
}

String? _decodeBase64Url(String value) {
  try {
    return utf8.decode(base64Url.decode(base64Url.normalize(value)));
  } catch (_) {
    return null;
  }
}

bool _isHostOrSubdomain(String host, String domain) {
  final lower = host.toLowerCase();
  return lower == domain || lower.endsWith('.$domain');
}
