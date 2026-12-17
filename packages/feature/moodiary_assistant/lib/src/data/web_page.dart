import 'dart:io' show InternetAddress;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:moodiary_http/moodiary_http.dart';

import 'web_search.dart' show webBrowserHeaders;

const int webPageMaxChars = 50000;
const int webPageMinChars = 2000;
const int webPageLimitChars = 100000;
const int _maxTitleChars = 500;
const Duration webPageTimeout = Duration(seconds: 15);

class WebPageException implements Exception {
  const WebPageException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ReadablePage {
  const ReadablePage({
    required this.title,
    required this.text,
    required this.fullLength,
  });

  final String title;
  final String text;
  final int fullLength;
}

/// Parses and validates a user/model supplied URL: only public http(s) hosts.
Uri validatePublicWebUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) throw const WebPageException('URL is empty');
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw const WebPageException('not a valid absolute URL');
  }
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') {
    throw const WebPageException('only http and https URLs can be read');
  }
  if (uri.userInfo.isNotEmpty) {
    throw const WebPageException('URLs with credentials are not supported');
  }
  final host = uri.host
      .toLowerCase()
      .replaceAll('[', '')
      .replaceAll(']', '')
      .replaceFirst(RegExp(r'\.+$'), '');
  if (host.isEmpty) throw const WebPageException('URL has no host');
  for (final suffix in const [
    'localhost',
    'local',
    'internal',
    'localdomain',
    'home.arpa',
  ]) {
    if (host == suffix || host.endsWith('.$suffix')) {
      throw const WebPageException('local or private hosts are not allowed');
    }
  }
  final literal = InternetAddress.tryParse(host);
  if (literal != null) {
    final address = literal.rawAddress;
    final blocked = address.length == 4
        ? _isPrivateIpv4(address)
        : _isPrivateIpv6(address);
    if (blocked) {
      throw const WebPageException('local or private hosts are not allowed');
    }
    return uri;
  }
  if (_numericHost.hasMatch(host) || _alternativeIpv4Host.hasMatch(host)) {
    throw const WebPageException('local or private hosts are not allowed');
  }
  if (!host.contains('.')) {
    throw const WebPageException(
      'host must be a public domain name or address',
    );
  }
  return uri;
}

final RegExp _numericHost = RegExp(r'^[0-9.]+$');

final RegExp _alternativeIpv4Host = RegExp(
  r'^(0x[0-9a-f]+|[0-9]+)(\.(0x[0-9a-f]+|[0-9]+))+$',
);

bool _isPrivateIpv4(List<int> octets) {
  final a = octets[0];
  final b = octets[1];
  final c = octets[2];
  if (a == 0 || a == 10 || a == 127) return true;
  if (a == 100 && b >= 64 && b <= 127) return true;
  if (a == 169 && b == 254) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 192 && b == 168) return true;
  if (a == 192 && b == 0 && (c == 0 || c == 2)) return true;
  if (a == 198 && (b == 18 || b == 19)) return true;
  if (a == 198 && b == 51 && c == 100) return true;
  if (a == 203 && b == 0 && c == 113) return true;
  return a >= 224;
}

bool _isPrivateIpv6(List<int> bytes) {
  bool zero(int from, int to) {
    for (var index = from; index < to; index++) {
      if (bytes[index] != 0) return false;
    }
    return true;
  }

  // Unspecified (::) or loopback (::1).
  if (zero(0, 15) && (bytes[15] == 0 || bytes[15] == 1)) return true;
  // IPv4-mapped (::ffff:a.b.c.d) or deprecated IPv4-compatible (::a.b.c.d).
  if (zero(0, 10) && bytes[10] == 0xff && bytes[11] == 0xff) {
    return _isPrivateIpv4(bytes.sublist(12));
  }
  if (zero(0, 12)) return _isPrivateIpv4(bytes.sublist(12));
  // fc00::/7 unique local.
  if ((bytes[0] & 0xfe) == 0xfc) return true;
  // fe80::/10 link-local, fec0::/10 site-local.
  if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true;
  if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0xc0) return true;
  // ff00::/8 multicast.
  if (bytes[0] == 0xff) return true;
  // 64:ff9b::/96 NAT64 can embed a private IPv4.
  if (bytes[0] == 0x00 &&
      bytes[1] == 0x64 &&
      bytes[2] == 0xff &&
      bytes[3] == 0x9b &&
      zero(4, 12)) {
    return _isPrivateIpv4(bytes.sublist(12));
  }
  // 2002::/16 6to4 embeds an IPv4 in bytes 2..5.
  if (bytes[0] == 0x20 && bytes[1] == 0x02) {
    return _isPrivateIpv4(bytes.sublist(2, 6));
  }
  return false;
}

/// Fetches [uri] and extracts readable text. Non-HTML text responses are kept.
Future<ReadablePage> fetchReadablePage(
  IHttpClient http,
  Uri uri, {
  int maxChars = webPageMaxChars,
  Duration timeout = webPageTimeout,
}) async {
  final response = await http.get<String>(
    uri.toString(),
    headers: webBrowserHeaders,
    timeout: timeout,
    silent: true,
    plainText: true,
  );
  final body = response.data ?? '';
  final contentType = _header(response.headers, 'content-type').toLowerCase();
  final String title;
  final String text;
  final looksHtml = body.trimLeft().startsWith('<');
  if (contentType.contains('html') || contentType.contains('xml')) {
    final page = extractReadableHtml(body);
    title = page.title;
    text = page.text;
  } else if (contentType.startsWith('text/') || contentType.contains('json')) {
    title = '';
    text = _normalizePlain(body);
  } else if (contentType.isEmpty && looksHtml) {
    final page = extractReadableHtml(body);
    title = page.title;
    text = page.text;
  } else if (contentType.isEmpty) {
    title = '';
    text = _normalizePlain(body);
  } else {
    throw WebPageException('unsupported content type "$contentType"');
  }
  final fullLength = text.length;
  final truncated = fullLength > maxChars;
  return ReadablePage(
    title: title,
    text: truncated ? _truncate(text, maxChars) : text,
    fullLength: fullLength,
  );
}

String _header(Map<String, String> headers, String name) {
  final direct = headers[name];
  if (direct != null) return direct;
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == name) return entry.value;
  }
  return '';
}

ReadablePage extractReadableHtml(String source) {
  final document = html.parse(source);
  final rawTitle = (document.querySelector('title')?.text ?? '').trim();
  final ogTitle = document
      .querySelector('meta[property="og:title"]')
      ?.attributes['content'];
  final title = _truncate(
    _cleanLine(rawTitle.isNotEmpty ? rawTitle : (ogTitle ?? '')),
    _maxTitleChars,
  );
  String text = '';
  for (final root in [
    document.querySelector('article'),
    document.querySelector('main'),
    document.body,
    document.documentElement,
  ]) {
    if (root == null) continue;
    final candidate = _normalizeBlocks(_collect(root));
    if (candidate.isNotEmpty) {
      text = candidate;
      break;
    }
  }
  return ReadablePage(title: title, text: text, fullLength: text.length);
}

const Set<String> _skipTags = {
  'script',
  'style',
  'noscript',
  'template',
  'svg',
  'canvas',
  'iframe',
  'object',
  'embed',
  'form',
  'button',
  'select',
  'option',
  'textarea',
  'nav',
  'header',
  'footer',
  'aside',
  'dialog',
  'menu',
};

const Set<String> _blockTags = {
  'address',
  'article',
  'blockquote',
  'dd',
  'div',
  'dl',
  'dt',
  'fieldset',
  'figcaption',
  'figure',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'hr',
  'li',
  'main',
  'ol',
  'p',
  'pre',
  'section',
  'table',
  'tr',
  'ul',
};

String _collect(Node root) {
  final buffer = StringBuffer();
  void walk(Node node) {
    if (node is Text) {
      buffer.write(node.data);
      return;
    }
    if (node is! Element) return;
    final tag = node.localName?.toLowerCase() ?? '';
    if (_skipTags.contains(tag)) return;
    if (node.attributes['hidden'] != null ||
        node.attributes['aria-hidden'] == 'true') {
      return;
    }
    if (tag == 'br') {
      buffer.write('\n');
      return;
    }
    final block = _blockTags.contains(tag);
    if (block) buffer.write('\n');
    if (tag == 'li') buffer.write('- ');
    for (final child in node.nodes) {
      walk(child);
    }
    if (block) {
      buffer.write('\n');
    } else if (tag == 'td' || tag == 'th') {
      buffer.write(' ');
    }
  }

  walk(root);
  return buffer.toString();
}

String _cleanLine(String text) =>
    text.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

String _normalizeBlocks(String raw) {
  final lines = <String>[];
  for (final line in raw.split('\n')) {
    final cleaned = line
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'[ \t\f\v]+'), ' ')
        .trim();
    if (cleaned.isEmpty) {
      if (lines.isNotEmpty && lines.last.isNotEmpty) lines.add('');
    } else {
      lines.add(cleaned);
    }
  }
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines.join('\n').trim();
}

String _normalizePlain(String raw) {
  final lines = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\u00a0', ' ')
      .split('\n')
      .map((line) => line.trimRight())
      .toList();
  final out = <String>[];
  for (final line in lines) {
    if (line.trim().isEmpty) {
      if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
    } else {
      out.add(line.trim());
    }
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n').trim();
}

String _truncate(String text, int chars) {
  final limit = chars < 1 ? 1 : chars;
  if (text.length <= limit) return text;
  var end = limit - 1;
  if (end > 0 &&
      text.codeUnitAt(end - 1) >= 0xD800 &&
      text.codeUnitAt(end - 1) <= 0xDBFF) {
    end--;
  }
  return '${text.substring(0, end)}…';
}
