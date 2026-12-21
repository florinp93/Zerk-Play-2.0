import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../../../lib/core/emby/models/media_source.dart';
import '../../../lib/core/windows/native_window.dart' show DisplayHdrStatus;
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/playback/media3/osd_model.dart';
import '../../../lib/playback/player_backend.dart';
import '../../../lib/playback/player_settings.dart';
import '../../../lib/playback/web/hls_js.dart';
import '../pages/title_page.dart';
import 'player_page.dart';

final class TvVideoBackend implements PlayerBackend {
  TvVideoBackend({required this._settings, required this.l10n, required this.actions, required this._remove});

  PlayerSettings _settings;
  final L10n l10n;
  final PageActions actions;
  final void Function(PlayerPage page) _remove;

  final _state = ValueNotifier(const PlayerState());
  final _events = StreamController<PlayerEvent>.broadcast(sync: true);
  late final OsdModel _osd = OsdModel(
    state: _state,
    send: (name, [arg]) => _events.add(PlayerOsdEvent(name, arg)),
    togglePause: _togglePause,
    seekTo: (position) => _video.currentTime = position.inMilliseconds / 1000,
    setSpeed: (speed) => _video.playbackRate = speed,
    setAspect: (mode) => _video.style.objectFit = switch (mode) { 'zoom' => 'cover', 'fill' => 'fill', _ => 'contain' },
    stats: () async => {
      'width': _video.videoWidth,
      'height': _video.videoHeight,
      'dropped': _video.getVideoPlaybackQuality().droppedVideoFrames,
      'speed': _video.playbackRate,
    },
  )..subtitleScale = _settings.subtitleScale;

  final web.HTMLVideoElement _video = web.HTMLVideoElement();
  final _listeners = <(String, JSFunction)>[];
  PlayerPage? _page;

  HlsJs? _hls;
  bool _hlsRecovered = false;

  int _generation = 0;
  bool _loaded = false;
  bool _buffering = false;
  Duration? _pendingStart;
  bool _seekBeforeStart = false;

  final _subs = <_Sub>[];
  int _subCount = 0;
  final _streamSubs = <int?>[];
  int _streamSub = -1;
  String? _wantedSub;

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  Stream<PlayerEvent> get events => _events.stream;

  @override
  bool get selectsFileTracks => false;

  @override
  bool get streamSubtitles => true;

  @override
  bool get readsFileSubtitles => false;

  @override
  String? get textSubtitleFormat => 'vtt';

  @override
  Future<void> open() async {
    _video
      ..className = 'player-video'
      ..autoplay = true
      ..preload = 'auto'
      ..controls = false;
    _on('loadedmetadata', _onMetadata);
    _on('timeupdate', _push);
    _on('durationchange', _push);
    _on('play', _push);
    _on('pause', _push);
    _on('ended', _push);
    _on('waiting', () => _setBuffering(true));
    _on('seeking', () => _setBuffering(true));
    _on('playing', () => _setBuffering(false));
    _on('seeked', _onSeeked);
    _on('canplay', () => _setBuffering(false));
    _on('error', _onVideoError);
    _video.textTracks.addEventListener(
      'addtrack',
      ((web.TrackEvent e) {
        final track = e.track as web.TextTrack?;
        track?.addEventListener('cuechange', ((web.Event _) => _renderCues()).toJS);
      }).toJS,
    );
    final page = _page = PlayerPage(_osd, l10n, video: _video, settings: _settings, actions: actions);
    actions.push(page);
  }

  @override
  void load(Uri url,
      {Duration? start,
      int? audioOrdinal,
      int? subtitleOrdinal,
      String? dolbyVision,
      MediaSourceInfo? source,
      bool decodeAudio = false,
      bool live = false}) {
    final generation = ++_generation;
    _reset();
    _state.value = const PlayerState();
    final src = url.toString();
    final hls = url.path.toLowerCase().endsWith('.m3u8');
    final mse = globalContext.has('MediaSource');
    if (!hls || !mse) {
      _pendingStart = start;
      _video
        ..autoplay = true
        ..src = src;
      _play();
      return;
    }
    unawaited(_loadHls(generation, src, start));
  }

  Future<void> _loadHls(int generation, String src, Duration? start) async {
    try {
      await HlsJs.ensureLoaded();
    } catch (e) {
      if (generation == _generation) _fail(l10n.webHlsLoadFailed('$e'));
      return;
    }
    if (generation != _generation || _events.isClosed) return;
    if (!HlsJs.isSupported()) {
      _fail(l10n.webNoMse);
      return;
    }
    final resume = start != null && start > Duration.zero;
    _pendingStart = resume ? start : null;
    _seekBeforeStart = resume;
    _video.autoplay = !resume;
    final hls = _hls = HlsJs(HlsConfig(startPosition: 0, manifestLoadingTimeOut: 30000, fragLoadingTimeOut: 60000));
    hls.on(
      'hlsError',
      ((JSString _, HlsErrorData data) {
        if (generation != _generation || !data.fatal) return;
        debugPrint('[tv] hls ${data.type}: ${data.details}');
        if (data.type == 'mediaError' && !_hlsRecovered) {
          _hlsRecovered = true;
          hls.recoverMediaError();
          return;
        }
        _fail(l10n.webStreamError(data.details));
      }).toJS,
    );
    hls.on(
      'hlsSubtitleTracksUpdated',
      ((JSString _, JSObject _) {
        if (generation != _generation) return;
        _streamSubs
          ..clear()
          ..addAll([for (final t in hls.subtitleTracks.toDart) _embyIndex(t.url)]);
        hls.subtitleTrack = -1;
        _streamSub = -1;
        _push();
      }).toJS,
    );
    hls.attachMedia(_video);
    hls.loadSource(src);
    if (!resume) _play();
  }

  @override
  void selectTrack(String type, String? id) {
    if (type != 'sub') return;
    _wantedSub = null;
    final stream = id != null && id.startsWith('hls') ? int.parse(id.substring(3)) : -1;
    final hls = _hls;
    if (hls != null && _streamSubs.isNotEmpty) {
      hls
        ..subtitleTrack = stream
        ..subtitleDisplay = false;
    }
    _streamSub = stream;
    for (final s in _subs) {
      s.selected = s.id == id;
      s.element.track.mode = s.selected ? 'hidden' : 'disabled';
    }
    _renderCues();
    _push();
  }

  @override
  void addSubtitle(Uri url,
      {required String format, required String title, String? language, List<String> fonts = const []}) {
    final generation = _generation;
    final key = url.toString();
    _wantedSub = key;
    final slow = Timer(const Duration(seconds: 3), () {
      if (generation == _generation && _wantedSub == key && !_events.isClosed) _osd.handle('toast', l10n.subtitlesLoading);
    });
    unawaited(() async {
      try {
        final res = await http.get(url).timeout(const Duration(minutes: 20));
        if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', url);
        if (generation != _generation || _events.isClosed) return;
        final vtt = _toVtt(utf8.decode(res.bodyBytes, allowMalformed: true));
        _attachSubtitle(url, vtt, title: title, language: language, select: _wantedSub == key);
      } catch (e) {
        debugPrint('[tv] subtitle $url: $e');
        if (generation == _generation && _wantedSub == key && !_events.isClosed) {
          _wantedSub = null;
          _osd.handle('toast', l10n.subtitlesLoadFailed);
        }
      } finally {
        slow.cancel();
      }
    }());
  }

  void _attachSubtitle(Uri url, String vtt, {required String title, String? language, required bool select}) {
    final blob = web.Blob([vtt.toJS].toJS, web.BlobPropertyBag(type: 'text/vtt'));
    final objectUrl = web.URL.createObjectURL(blob);
    final element = web.HTMLTrackElement()
      ..kind = 'subtitles'
      ..label = title
      ..srclang = language ?? ''
      ..src = objectUrl;
    final sub = _Sub(id: 'ext${++_subCount}', url: url.toString(), objectUrl: objectUrl, element: element);
    _video.append(element);
    _subs.add(sub);
    if (select) {
      selectTrack('sub', sub.id);
    } else {
      element.track.mode = 'disabled';
      _push();
    }
  }

  void _renderCues() {
    final lines = <web.Node>[];
    final tracks = _video.textTracks;
    for (var t = 0; t < tracks.length; t++) {
      final track = tracks[t];
      if (track.mode == 'disabled') continue;
      final cues = track.activeCues;
      if (cues == null) continue;
      for (var i = 0; i < cues.length; i++) {
        lines.add((cues[i] as web.VTTCue).getCueAsHTML());
      }
    }
    _page?.showCues(lines);
  }

  static int? _embyIndex(String url) =>
      int.tryParse(RegExp(r'CurrentSubtitleStreamIndex=(\d+)').firstMatch(url)?.group(1) ?? '');

  static String _toVtt(String text) {
    final body = text.replaceFirst('﻿', '').replaceAll('\r\n', '\n');
    if (body.trimLeft().startsWith('WEBVTT')) return body;
    final srt = body.replaceAllMapped(RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})'), (m) => '${m[1]}.${m[2]}');
    return 'WEBVTT\n\n$srt';
  }

  @override
  void osd(String command, Object? data) => _osd.handle(command, data);

  @override
  void setPaused(bool paused) => paused ? _video.pause() : _play();

  @override
  void seek(Duration position) => _video.currentTime = position.inMilliseconds / 1000;

  @override
  bool get adjustsSpeed => true;

  @override
  void setSpeed(double speed) => _video.playbackRate = speed;

  @override
  void setSubtitleScale(double scale) {
    _settings = _settings.copyWith(subtitleScale: scale);
    _osd.subtitleScale = scale;
    _page?.applySubtitleStyle(_settings);
  }

  @override
  Future<double?> matchRefreshRate(double fps, {bool highest = false}) async => null;

  @override
  Future<double> outputFrameRate(double fps) async => fps;

  @override
  Future<BeamResult> startBeamSimulator(double fps) async => (phases: 0, hz: 0.0, skipped: 'not available on this device');

  @override
  bool get canDecodeAudio => false;

  @override
  Future<DisplayHdrStatus> displayHdr() async => const DisplayHdrStatus();

  @override
  Future<void> close() async {
    _generation++;
    _reset();
    for (final (type, fn) in _listeners) {
      _video.removeEventListener(type, fn);
    }
    _listeners.clear();
    final page = _page;
    _page = null;
    if (page != null) _remove(page);
    _osd.dispose();
    await _events.close();
  }

  void _on(String type, void Function() handler) {
    final fn = ((web.Event _) => handler()).toJS;
    _video.addEventListener(type, fn);
    _listeners.add((type, fn));
  }

  void _reset() {
    _hls?.destroy();
    _hls = null;
    _hlsRecovered = false;
    _loaded = false;
    _buffering = false;
    _pendingStart = null;
    _seekBeforeStart = false;
    _video.pause();
    _video.removeAttribute('src');
    _video.load();
    for (final s in _subs) {
      s.element.remove();
      web.URL.revokeObjectURL(s.objectUrl);
    }
    _subs.clear();
    _wantedSub = null;
    _streamSubs.clear();
    _streamSub = -1;
    _page?.showCues(const []);
  }

  void _play() {
    final generation = _generation;
    _video.play().toDart.catchError((Object e) {
      if (generation == _generation) debugPrint('[tv] play(): $e');
      return null;
    });
  }

  void _togglePause() => _video.paused ? _play() : _video.pause();

  void _onMetadata() {
    final start = _pendingStart;
    _pendingStart = null;
    if (start != null && start > Duration.zero) _video.currentTime = start.inMilliseconds / 1000;
    _push();
    if (_seekBeforeStart) return;
    _markLoaded();
  }

  void _onSeeked() {
    _setBuffering(false);
    if (!_seekBeforeStart) return;
    _seekBeforeStart = false;
    _play();
    _markLoaded();
  }

  void _markLoaded() {
    if (_loaded || _events.isClosed) return;
    _loaded = true;
    _events.add(const PlayerLoaded());
  }

  void _onVideoError() {
    final error = _video.error;
    if (error == null || _video.getAttribute('src') == null) return;
    _fail(switch (error.code) {
      2 => l10n.webNetworkError,
      3 => l10n.webDecodeError,
      4 => l10n.webUnsupported,
      _ => error.message,
    });
  }

  void _fail(String message) {
    debugPrint('[tv] $message');
    if (!_events.isClosed) _events.add(PlayerLoadError(message));
  }

  void _setBuffering(bool buffering) {
    _buffering = buffering;
    _push();
  }

  void _push() {
    if (_events.isClosed) return;
    final v = _video;
    Duration secs(double s) => s.isFinite && s > 0 ? Duration(milliseconds: (s * 1000).round()) : Duration.zero;
    _state.value = PlayerState(
      position: secs(v.currentTime),
      duration: secs(v.duration),
      paused: v.paused,
      buffering: _buffering,
      ended: v.ended,
      muted: v.muted,
      volume: v.volume * 100,
      tracks: [
        for (var i = 0; i < _streamSubs.length; i++)
          PlayerTrack(id: 'hls$i', type: 'sub', ffIndex: _streamSubs[i], selected: i == _streamSub),
        for (final s in _subs) PlayerTrack(id: s.id, type: 'sub', external: true, externalUrl: s.url, selected: s.selected),
      ],
    );
  }
}

final class _Sub {
  _Sub({required this.id, required this.url, required this.objectUrl, required this.element});

  final String id;
  final String url;
  final String objectUrl;
  final web.HTMLTrackElement element;
  bool selected = false;
}
