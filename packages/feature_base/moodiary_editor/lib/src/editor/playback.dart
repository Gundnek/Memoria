part of '../moodiary_editor.dart';

// 有本地文件可读的媒体；网络地址和内联 data 没有文件头。
bool _hasFileHeader(String path) =>
    !isNetworkMedia(path) && !path.startsWith('data:');

class _MediaPlayback extends ChangeNotifier {
  _MediaPlayback(this.host, this.type, this.name, this.source, this.aspect) {
    unawaited(_initialize());
  }

  final MoodiaryEditorHost host;
  final String type, name;
  final Future<({String path, String mime})?> source;

  /// 文件头或封面量出的宽高比；播放器报不出有效尺寸时靠它排版。
  final Future<double?> aspect;
  MVideoPlaybackController? video;
  components.AudioPlaybackController? audio;
  bool disposed = false;
  int views = 0;
  bool _retained = false;

  Future<void> _initialize() async {
    final resolved = await source;
    if (disposed || resolved == null) return;
    if (type == 'audio') {
      final controller = audio = host._audioControllerFactory(resolved.path);
      controller.progress.addListener(_updated);
      notifyListeners();
      try {
        await controller.prepare();
      } catch (error, stack) {
        _log('audio metadata read failed', error: error, stack: stack);
      }
    } else {
      final path = resolved.path;
      final controller = video = MVideoPlaybackController(
        source: VideoSource.fromPath(path),
        portFactory:
            host._videoPortFactory ??
            (throw StateError('Missing video playback port factory')),
        autoPlay: false,
      );
      controller.state.addListener(_updated);
      controller.geometry.addListener(_updated);
      controller.geometry.addListener(_measured);
      controller.progress.addListener(_updated);
      notifyListeners();
      // 播放器初始化事件里的尺寸可能无效且之后不再更新，文件头量出的宽高比先顶上。
      unawaited(
        aspect.then((value) {
          if (!disposed && value != null) controller.seedAspect(value);
        }),
      );
      await controller.initialize();
      await WidgetsBinding.instance.endOfFrame;
      if (disposed) return;
      try {
        if (views > 0 && !_retained) await revealVideoFirstFrame(controller);
      } catch (error, stack) {
        _log('video preview frame failed', error: error, stack: stack);
      }
    }
  }

  // 播放器量出的宽高比比封面准，回写缓存供高度估算和首帧排版使用。
  void _measured() {
    final aspect = video?.geometry.value.naturalAspect;
    if (!disposed && aspect != null) host._recordVideoAspect(name, aspect);
  }

  void _updated() {
    if (disposed) return;
    final audioProgress = audio?.progress.value;
    final videoState = video?.state.value;
    _retained |=
        audioProgress?.playing == true ||
        (audioProgress?.position ?? Duration.zero) > Duration.zero ||
        videoState?.isPlayIntent == true ||
        videoState is VideoPaused ||
        videoState is VideoCompleted ||
        videoState is VideoSeeking && videoState.target > Duration.zero;
    notifyListeners();
  }

  Future<void> pause() async {
    if (disposed) return;
    await audio?.pause();
    if (!disposed) await video?.pause();
  }

  Future<void> resumeAt(Duration position) async {
    if (disposed || video == null) return;
    _retained = true;
    await video!.seekTo(position);
    if (!disposed) await video!.play();
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    video?.state.removeListener(_updated);
    video?.geometry.removeListener(_updated);
    video?.geometry.removeListener(_measured);
    video?.progress.removeListener(_updated);
    audio?.progress.removeListener(_updated);
    video?.dispose();
    audio?.dispose();
    super.dispose();
  }
}

extension _HostMedia on MoodiaryEditorHost {
  Future<({String path, String mime})?> _resolveMedia(
    ft.Node node, {
    bool poster = false,
  }) {
    final name = node.attrs['src'] as String? ?? '';
    final key = (name, poster), cached = _mediaSources.get((name, poster));
    if (cached != null) return Future.value(cached);
    final pending = _mediaRequests.get(key);
    if (pending != null) return pending;
    final request = _loadMedia(node, poster: poster);
    _mediaRequests.put(key, request);
    unawaited(
      request.whenComplete(() {
        if (identical(_mediaRequests.get(key), request)) {
          _mediaRequests.remove(key);
        }
      }),
    );
    return request;
  }

  Future<({String path, String mime})?> _loadMedia(
    ft.Node node, {
    required bool poster,
  }) async {
    final name = node.attrs['src'] as String? ?? '';
    final key = (name, poster);
    final generation = _generation;
    ({String path, String mime})? source;
    if (isNetworkMedia(name) ||
        node.type == 'image' && name.startsWith('data:image/')) {
      source = poster ? null : (path: name, mime: '');
    } else {
      if (!_isSafeMediaName(name)) return null;
      try {
        source = await _configuration.mediaResolver?.call(name, poster: poster);
      } catch (error, stack) {
        _log(
          'media resolve failed: $name',
          error: error,
          stack: stack,
          level: 1000,
        );
      }
    }
    if (!_disposed && generation == _generation && source != null) {
      _mediaSources.put(key, source);
    }
    return source;
  }

  void _probeDocumentImages(Map<String, List<ft.Node>> imageNodes) {
    _pendingImageProbes = [for (final nodes in imageNodes.values) nodes.first]
        .iterator;
    _imageProbeGeneration = _generation;
    _pumpImageProbes();
  }

  void _pumpImageProbes() {
    if (_disposed || _imageProbeGeneration != _generation) {
      _pendingImageProbes = null;
      return;
    }
    while (_activeImageProbes < 4) {
      final pending = _pendingImageProbes;
      if (pending == null) return;
      if (!pending.moveNext()) {
        _pendingImageProbes = null;
        return;
      }
      _activeImageProbes++;
      unawaited(
        _mediaAspect(pending.current).whenComplete(() {
          _activeImageProbes--;
          _pumpImageProbes();
        }),
      );
    }
  }

  /// 媒体的真实宽高比：图片读自身文件头，视频读视频文件头，读不出来再读封面文件头。
  ///
  /// 文档预探测和播放器初始化会同时要同一个值，按媒体名合并请求。
  Future<double?> _mediaAspect(ft.Node node) {
    final name = node.attrs['src'] as String? ?? '';
    final known = _imageRatios.get(name)?.ratio;
    if (known != null) return Future.value(known);
    final pending = _aspectProbes.get(name);
    if (pending != null) return pending;
    final request = _probeAspect(node);
    _aspectProbes.put(name, request);
    unawaited(
      request.whenComplete(() {
        if (identical(_aspectProbes.get(name), request)) {
          _aspectProbes.remove(name);
        }
      }),
    );
    return request;
  }

  Future<double?> _probeAspect(ft.Node node) async {
    final aspect = await _probeMediaAspect(node);
    // 文件头和封面都读不出宽高比：卡片只能退回 16:9。留条日志，复现时能定位断在哪
    if (aspect == null && node.type == 'video') {
      _log('video aspect unknown: ${node.attrs['src']}');
    }
    return aspect;
  }

  Future<double?> _probeMediaAspect(ft.Node node) async {
    final name = node.attrs['src'] as String? ?? '', generation = _generation;
    final video = node.type == 'video';
    try {
      // 视频文件头带着旋转角；封面可能是没转正的画面，只做兜底。
      if (video) {
        final source = await _resolveMedia(node);
        if (source != null && _hasFileHeader(source.path)) {
          final aspect = await _videoAspect(source.path);
          if (aspect != null) {
            if (!_disposed && generation == _generation) {
              _recordVideoAspect(name, aspect);
            }
            return aspect;
          }
        }
      }
      final source = await _resolveMedia(node, poster: video);
      if (source == null || !_hasFileHeader(source.path)) return null;
      final probe = await _imageProbe(filePath: source.path);
      if (probe.width <= 0 || probe.height <= 0) return null;
      final ratio = probe.width / probe.height;
      if (!_disposed && generation == _generation) {
        if (video) {
          _recordVideoCover(name, ratio);
        } else {
          _recordImageHeader(name, ratio);
        }
      }
      return ratio;
    } catch (_) {
      return null;
    }
  }

  /// 插入之前先把视频的宽高比备好，节点一出现就是最终高度，不会先横后竖跳一下。
  ///
  /// 只读文件头；读不出来就留给节点自己探测（会退回封面）。
  Future<void> prepareVideoAspect(String name) async {
    if (_disposed ||
        _imageRatios.get(name) != null ||
        isNetworkMedia(name) ||
        !_isSafeMediaName(name)) {
      return;
    }
    try {
      final source = await _configuration.mediaResolver?.call(name);
      if (_disposed || source == null || !_hasFileHeader(source.path)) return;
      final aspect = await _videoAspect(source.path);
      if (aspect != null) _recordVideoAspect(name, aspect);
    } catch (_) {
      // 备不好也不影响插入
    }
  }

  _MediaPlayback? _borrowMedia(ft.TiptapNodeView view) {
    if (_disposed ||
        !identical(editor.state.doc.nodeAt(view.position), view.node)) {
      return null;
    }
    final entry = _media.putIfAbsent(
      view.position,
      () => _MediaPlayback(
        this,
        view.node.type,
        view.node.attrs['src'] as String? ?? '',
        _resolveMedia(view.node),
        view.node.type == 'video'
            ? _mediaAspect(view.node)
            : Future<double?>.value(),
      ),
    );
    entry.views++;
    return entry;
  }

  void _returnMedia(_MediaPlayback entry) {
    if (entry.disposed) return;
    entry.views--;
    if (entry.views == 0 && !entry._retained) {
      _media.removeWhere((_, value) => identical(value, entry));
      entry.dispose();
      if (identical(_fullscreenMedia, entry)) _fullscreenMedia = null;
    }
  }

  void _syncMedia() {
    if (_media.isEmpty) return;
    final transaction = editor.lastTransaction;
    if (transaction == null || !identical(transaction.before, _lastDocument)) {
      _releaseAllMedia();
      return;
    }
    final next = <int, _MediaPlayback>{};
    for (final entry in _media.entries) {
      final mapped = transaction.mapping.mapResult(entry.key);
      final node = mapped.deleted ? null : editor.state.doc.nodeAt(mapped.pos);
      if (node?.type == entry.value.type &&
          node?.attrs['src'] == entry.value.name) {
        next[mapped.pos] = entry.value;
      } else {
        entry.value.dispose();
      }
    }
    _media
      ..clear()
      ..addAll(next);
    if (_fullscreenMedia?.disposed == true) _fullscreenMedia = null;
  }

  void _releaseAllMedia() {
    for (final entry in _media.values) {
      entry.dispose();
    }
    _media.clear();
    _fullscreenMedia = null;
  }

  Future<void> _openMediaFullscreen(_MediaPlayback entry) async {
    if (entry.disposed || entry.video == null) return;
    _fullscreenMedia = entry;
    entry.views++;
    try {
      final position = entry.video!.progress.value.position;
      await entry.video!.pause();
      if (entry.disposed) return;
      final resume = await _configuration.onVideoFullscreen?.call(
        entry.name,
        position,
      );
      if (resume != null && !entry.disposed) await entry.resumeAt(resume);
    } finally {
      _returnMedia(entry);
    }
  }
}
