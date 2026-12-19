import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:moodiary_http/moodiary_http.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

class LlmPresetRepository {
  LlmPresetRepository(this._http);

  final IHttpClient _http;

  static const String _apiUrl = 'https://models.dev/api.json';

  static const Duration _timeout = Duration(seconds: 15);

  int get cachedAt => MoodiaryKVs.llmPresetCacheAt.get() ?? 0;

  Future<List<LlmProviderPreset>> load() async {
    final cached = cachedPresets();
    if (cached.isNotEmpty) return cached;
    return refresh();
  }

  Future<List<LlmProviderPreset>>? _inFlight;

  /// 最近一次解码结果及其来源字符串。目录缓存是一份完整的多提供方模型表，
  /// 解码开销随目录体积线性增长，而配置解析（新建/进入会话、选模型）会
  /// 反复同步读它；来源没变时直接复用，避免在 UI 线程上重复解析。
  String? _decodedSource;
  List<LlmProviderPreset>? _decodedPresets;

  List<LlmProviderPreset> cachedPresets() {
    final cached = MoodiaryKVs.llmPresetCache.get() ?? '';
    if (cached.isEmpty) {
      _decodedSource = null;
      _decodedPresets = null;
      return const [];
    }
    final reused = _decodedPresets;
    if (reused != null && _decodedSource == cached) return reused;
    try {
      final decoded = List<LlmProviderPreset>.unmodifiable(
        _decodeCache(cached),
      );
      _decodedSource = cached;
      _decodedPresets = decoded;
      return decoded;
    } catch (_) {
      _decodedSource = null;
      _decodedPresets = null;
      return const [];
    }
  }

  Future<List<LlmProviderPreset>> refresh() {
    final running = _inFlight;
    if (running != null) return running;
    final future = _refresh().whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  Future<List<LlmProviderPreset>> _refresh() async {
    final body = await _fetchBody();
    final normalized = await compute(_normalize, body);
    MoodiaryKVs.llmPresetCache.set(normalized);
    MoodiaryKVs.llmPresetCacheAt.set(DateTime.now().millisecondsSinceEpoch);
    final decoded = List<LlmProviderPreset>.unmodifiable(
      _decodeCache(normalized),
    );
    _decodedSource = normalized;
    _decodedPresets = decoded;
    return decoded;
  }

  Future<String> _fetchBody() async {
    final res = await _http.get<String>(
      _apiUrl,
      timeout: _timeout,
      silent: true,
      plainText: true,
    );
    final data = res.data;
    if (data == null || data.isEmpty) {
      throw StateError('empty response from $_apiUrl');
    }
    return data;
  }

  List<LlmProviderPreset> _decodeCache(String s) {
    final list = jsonDecode(s);
    if (list is! List) throw const FormatException('invalid preset cache');
    return [
      for (final item in list)
        if (item is Map)
          LlmProviderPreset.fromJson(item.cast<String, dynamic>()),
    ];
  }
}

String _normalize(String body) {
  return jsonEncode(
    parseModelsDevCatalog(body).map((e) => e.toJson()).toList(),
  );
}

List<LlmProviderPreset> parseModelsDevCatalog(String body) {
  final root = jsonDecode(body);
  if (root is! Map) {
    throw const FormatException('invalid models.dev api.json root');
  }
  final result = <LlmProviderPreset>[];
  root.forEach((id, value) {
    if (id is String && value is Map) {
      final preset = LlmProviderPreset.fromModelsDev(
        id,
        value.cast<String, dynamic>(),
      );
      if (preset != null) result.add(preset);
    }
  });
  result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return result;
}
