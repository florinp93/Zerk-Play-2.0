import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app/hub_link.dart';
import '../core/emby/emby_api_exception.dart';
import '../core/emby/models/emby_item.dart';
import '../core/windows/native_window.dart';
import '../core/emby/models/media_source.dart';
import '../core/host.dart';
import '../core/screen_width.dart';
import '../l10n/app_localizations.dart';
import '../ui/core/clock_format.dart';
import 'auto_crop.dart';
import 'emby_playback_api.dart';
import 'kept_display.dart';
import 'language.dart';
import 'playback_info.dart';
import 'player_backend.dart';
import 'player_settings.dart';
import 'subtitle_style.dart';
import 'sync/together_sync.dart';
import 'sync/watch_together.dart';
import 'track_labels.dart';
import 'track_memory.dart';
import 'track_policy.dart';
import 'transcode_quality.dart';
import 'trickplay.dart';
import 'versions.dart';
import 'webhook.dart';

final class PlaybackRequest {
  const PlaybackRequest(this.item,
      {this.start, this.audioIndex, this.subtitleIndex, this.mediaSourceId, this.queue = const []});

  final EmbyItem item;

  final Duration? start;
  final int? audioIndex;

  final int? subtitleIndex;
  final String? mediaSourceId;

  final List<EmbyItem> queue;
}

enum PlaybackEndReason { userExit, finished, error }

final class _Current {
  _Current({
    required this.item,
    required this.stream,
    required this.audioIndex,
    required this.subtitleIndex,
    required this.versions,
  });

  final EmbyItem item;
  ResolvedStream stream;

  final List<MediaSourceInfo> versions;
  int? audioIndex;
  int? subtitleIndex;
  bool reportedStart = false;
  bool directPlayFailedOver = false;
  bool audioDecodeTried = false;
  bool noTracksReported = false;
  Duration loadFrom = Duration.zero;
  void Function({required bool decodeAudio})? reload;

  MediaSourceInfo get source => stream.source;
}

final class PlaybackSession {
  PlaybackSession({
    required this._player,
    required this._api,
    required this._settings,
    required this.l10n,
    this.acceptInvalidCertificates = false,
    Map<String, String> versionPreferences = const {},
    this.onVersionChosen,
    this.artwork,
    this.cover,
    this.localize,
    this.together,
    this.avatarOf,
    this.fetchItem,
  }) : _versionPrefs = Map.of(versionPreferences);

  final Map<String, String> _versionPrefs;

  final void Function(String scope, String preferenceKey)? onVersionChosen;

  final ({Uri? backdrop, Uri? logo, Uri? still}) Function(EmbyItem item)? artwork;

  final Uri? Function(EmbyItem item)? cover;

  final Future<EmbyItem> Function(EmbyItem item)? localize;

  final WatchTogether? together;

  final Uri? Function(RoomMember member)? avatarOf;

  final Future<EmbyItem> Function(String id)? fetchItem;
  TogetherSync? _sync;

  bool _closedByRoom = false;

  static String _versionScope(EmbyItem item) => item.seriesId ?? item.id;

  final EmbyPlaybackApi _api;
  final PlayerSettings _settings;
  final bool acceptInvalidCertificates;
  late final _webhook = PlaybackWebhook(_settings.webhookUrl);

  final L10n l10n;

  final PlayerBackend _player;
  final _done = Completer<PlaybackEndReason>();
  final _sticky = StickyLanguages();
  String? _stickyKey;
  StreamSubscription<PlayerEvent>? _eventsSub;
  Timer? _progressTimer;
  Timer? _loadWatchdog;
  int _ticks = 0;
  int _subtitleFetch = 0;
  Duration _lastPosition = Duration.zero;

  _Current? _current;

  EmbyItem? get lastItem => _current?.item;

  ValueListenable<PlayerState> get playerState => _player.state;

  static PlaybackSession? active;

  void resume() {
    if (!_finishing) _player.setPaused(false);
  }

  void remoteTogglePause() {
    if (!_finishing) _player.setPaused(!_player.state.value.paused);
  }

  void remoteSeekBy(Duration delta) {
    if (_finishing) return;
    final s = _player.state.value;
    final to = s.position + delta;
    _player.seek(to < Duration.zero ? Duration.zero : (s.duration > Duration.zero && to > s.duration ? s.duration : to));
  }

  Future<void> stop() => _finish(PlaybackEndReason.userExit);

  EmbyItem? _nextEpisode;
  List<EmbyItem> _queue = const [];
  bool _nextCancelled = false;
  bool _loading = false;
  String? _addressItem;
  int _addressSkip = 0;
  bool _playerFellBack = false;
  bool _finishing = false;
  bool _lastPaused = false;

  static const _reconnectDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
  ];
  static const _steadyAfter = Duration(minutes: 1);
  int _reconnects = 0;
  bool _reconnecting = false;

  bool _hdrAutoEnabled = false;

  final _trickplay = <String, Future<Trickplay?>>{};

  late int _transcodeBitrate = _settings.transcodeBitrate;

  String? _videoSignature;

  late final _autoCrop = AutoCrop(startOnly: _settings.autoCropMode == AutoCropMode.start);
  CropDecision? _cropSent;

  Future<PlaybackEndReason> run(PlaybackRequest request) async {
    active = this;
    _queue = request.queue;
    _eventsSub = _player.events.listen(_onEvent);
    _player.state.addListener(_onState);
    if (together?.room != null) {
      _sync = TogetherSync(
        room: together!,
        player: _player,
        l10n: l10n,
        toast: _togetherToast,
        follow: _followRoom,
        close: () {
          _closedByRoom = true;
          unawaited(_finish(PlaybackEndReason.userExit));
        },
      )..start();
    }
    await _player.open();
    _osd('config', {
      'seekForward': _settings.seekForwardSeconds,
      'seekBack': _settings.seekBackSeconds,
      'scope': _settings.scopeScreen,
      'autoCrop': _settings.autoCrop,
      'autoCropMode': _settings.autoCropMode.name,
      'defaultAspect': _settings.defaultAspect,
      'anamorphic': _settings.anamorphic,
      'skipIntro': _settings.skipIntro.name,
      'skipCredits': _settings.skipCredits.name,
      'trickplayMode': _settings.trickplayMode.name,
      'trickplaySize': _settings.trickplaySize,
      'trickplayDistance': _settings.trickplayDistance,
      'trickplayFollow': _settings.trickplayFollow,
      'trickplayPause': _settings.trickplayPause,
      'timeRemaining': _settings.showTimeRemaining,
      'clock24': ClockFormat.uses24Hour,
      'subtitleSearch': true,
      'subLanguages': _searchLanguages(),
    });

    unawaited(_play(request));
    return _done.future;
  }

  Future<void> _play(PlaybackRequest request, {bool forceTranscode = false}) async {
    final item = request.item;
    if (!forceTranscode) _playerFellBack = false;
    final quality = _transcodeBitrate;
    final transcode = forceTranscode || quality > 0;
    final maxBitrate = quality > 0 ? quality : _settings.maxStreamingBitrate;
    _loadWatchdog?.cancel();
    _loading = true;
    _nextEpisode = null;
    _nextCancelled = false;
    _videoSignature = null;
    _autoCrop.reset();
    _cropSent = null;
    _lastPosition = Duration.zero;
    _osd('next', null);
    _osd('video', null);
    _osd('chapters', null);
    _osd('trickplay', null);
    _osdState('loading', item);

    try {
      final start = request.start ?? _sync?.startFor(item) ?? item.resumePosition;
      _sync?.opening(item, title: _titles(item).$1, start: start ?? Duration.zero);
      var info = await _api.getPlaybackInfo(
        item.id,
        mediaSourceId: request.mediaSourceId,
        start: start,
        maxBitrate: maxBitrate,
        enableDirectPlay: !transcode,
        enableDirectStream: !transcode,
      );
      final versions = item.mediaSources.length > 1
          ? item.mediaSources
          : request.mediaSourceId == null
              ? info.mediaSources
              : (_current?.item.id == item.id ? _current!.versions : info.mediaSources);
      var source = request.mediaSourceId != null
          ? info.mediaSources.firstWhere((m) => m.id == request.mediaSourceId, orElse: () => info.mediaSources.first)
          : pickVersion(info.mediaSources, preferenceKey: _versionPrefs[_versionScope(item)]);

      debugPrint('[session] playback info for "${item.name}" (${item.id}): ${info.mediaSources.length} source(s), '
          'chosen ${source.id} ${source.container} ${source.bitrate ?? '?'} b/s, direct play ${source.supportsDirectPlay}, '
          'direct stream ${source.supportsDirectStream}, transcode url ${source.transcodingUrl != null}, '
          'remote ${source.isRemote}, start $start, transcode $transcode${quality > 0 ? ' at ${mbpsLabel(quality)}' : ''}');
      await _recallTracks(item);
      final policy = TrackPolicy.choose(source, _settings, sticky: _sticky);
      final audioIndex = request.audioIndex ?? policy.audioIndex;
      final subtitleIndex = switch (request.subtitleIndex) {
        -1 => null,
        null => policy.subtitleIndex,
        final i => i,
      };

      final streamSubs = _player.streamSubtitles;
      final skipAddresses = _addressItem == item.id ? _addressSkip : 0;
      var stream = _api.resolve(item.id, info,
          mediaSourceId: source.id,
          streamSubtitles: streamSubs,
          transcode: transcode,
          audio: item.isAudio,
          skipAddresses: skipAddresses);
      final serverTracks = stream.method != PlayMethod.transcode &&
          !_player.selectsFileTracks &&
          _needsServerTracks(source, audioIndex, subtitleIndex, streamSubtitles: streamSubs);
      if (stream.method == PlayMethod.transcode || serverTracks) {
        info = await _api.getPlaybackInfo(
          item.id,
          mediaSourceId: source.id,
          start: start,
          audioStreamIndex: audioIndex,
          subtitleStreamIndex: subtitleIndex ?? -1,
          maxBitrate: maxBitrate,
          enableDirectPlay: !transcode && !serverTracks,
          enableDirectStream: !transcode && !serverTracks,
        );
        source = info.mediaSources.firstWhere((m) => m.id == source.id, orElse: () => info.mediaSources.first);
        stream = _api.resolve(item.id, info,
            mediaSourceId: source.id,
            streamSubtitles: streamSubs,
            transcode: transcode,
            audio: item.isAudio,
            skipAddresses: skipAddresses);
      }
      await _prepareHdr(VersionInfo(source).hdr != null || (Host.isWindows && !_settings.confOnly && _settings.rtxVideoHdr && !item.isAudio));
      if (_finishing) return;

      _current = _Current(
        item: item,
        stream: stream,
        audioIndex: audioIndex,
        subtitleIndex: subtitleIndex,
        versions: versions,
      );
      final v = source.video;
      debugPrint('[session] ${item.name}: ${stream.method.wire} '
          'video=${v?.codec}/${v?.profile} ${v?.width}x${v?.height} ${v?.bitDepth}bit '
          '${v?.videoRange}/${v?.extendedVideoType} '
          'audio=$audioIndex sub=$subtitleIndex start=$start url=${stream.url.path}'
          '${stream.fromRemotePath ? ' (source address on ${stream.url.host})' : ''}'
          '${stream.serverGiven ? ' (address given by the server)' : ''}');

      final audioOrdinal = _initialAudio(source, stream, audioIndex);
      final subtitleOrdinal = _initialSubtitle(source, stream, subtitleIndex);
      void startLoad({required bool decodeAudio}) {
        _current?.loadFrom = start ?? Duration.zero;
        _player.load(
          stream.url,
          start: start,
          audioOrdinal: audioOrdinal,
          subtitleOrdinal: subtitleOrdinal,
          dolbyVision: stream.copiedDolbyVision,
          source: source,
          decodeAudio: decodeAudio,
          live: item.isChannel || source.liveStreamId != null,
        );
        _armLoadWatchdog(stream.method == PlayMethod.transcode ? _transcodeLoadTimeout : _directLoadTimeout);
      }

      _current!.reload = startLoad;
      startLoad(decodeAudio: false);
      _warmUpSubtitle(item, source, stream, subtitleIndex);
      _prefetchNext(item);
    } catch (e) {
      debugPrint('[session] load failed: $e');
      final refused = e is PlaybackRefusedException && e.code == 'NotAllowed';
      if (_reconnecting && !refused && _reconnect('$e')) return;
      _loading = false;
      var message = _friendlyError(l10n, e);
      if (e is SocketException || e is TimeoutException || (e is EmbyApiException && e.statusCode >= 500)) {
        final status = await HubLink.checkStatus();
        if (status != null && !status.up) {
          message = status.message.isNotEmpty ? l10n.serverDownMessage(status.message) : l10n.serverDownKnown;
        }
      }
      _osdState('error', item, message: message);
      _reportFailure(item, e is PlaybackRefusedException ? 'Refused: ${e.code}' : '$e', kind: 'start');
    }
  }

  static bool _needsServerTracks(MediaSourceInfo source, int? audioIndex, int? subtitleIndex,
      {required bool streamSubtitles}) {
    final firstAudio = source.audioStreams.where((s) => !s.isExternal).firstOrNull;
    if (audioIndex != null && firstAudio != null && audioIndex != firstAudio.index) return true;
    final sub = subtitleIndex == null ? null : source.streamByIndex(subtitleIndex);
    return sub != null && !sub.isExternal && (streamSubtitles || !sub.isTextSubtitleStream);
  }

  int? _initialAudio(MediaSourceInfo source, ResolvedStream stream, int? audioIndex) {
    if (!stream.tracksMatchSource || audioIndex == null) return null;
    return _ordinal(source, 'audio', audioIndex);
  }

  int? _initialSubtitle(MediaSourceInfo source, ResolvedStream stream, int? subtitleIndex) {
    if (subtitleIndex == null || !stream.tracksMatchSource) return null;
    final sub = source.streamByIndex(subtitleIndex);
    if (sub == null || sub.isExternal) return null;
    return _ordinal(source, 'sub', subtitleIndex);
  }

  static int? _ordinal(MediaSourceInfo source, String type, int embyIndex) {
    final streams = (type == 'audio' ? source.audioStreams : source.subtitleStreams).where((s) => !s.isExternal).toList();
    final i = streams.indexWhere((s) => s.index == embyIndex);
    return i < 0 ? null : i + 1;
  }

  Future<void> _onFileLoaded() async {
    final cur = _current;
    if (cur == null) return;
    _loadWatchdog?.cancel();
    _loading = false;
    if (_reconnecting) {
      debugPrint('[session] live stream is back after $_reconnects attempt(s)');
      _reconnecting = false;
      _player.setPaused(false);
    }
    final firstLoad = !cur.reportedStart;
    if (firstLoad) {
      cur.reportedStart = true;
      unawaited(_report(_api.reportStart, eventName: null));
      _progressTimer?.cancel();
      _ticks = 0;
      _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) => unawaited(_tick()));
    }

    if (cur.stream.tracksMatchSource) {
      final audio = _trackFor(cur, 'audio', cur.audioIndex);
      if (audio != null && !audio.selected) _player.selectTrack('audio', audio.id);
    }
    await _applySubtitle(cur, cur.subtitleIndex, initial: true);

    final ps = _player.state.value;
    debugPrint('[session] playing "${cur.item.name}": ${cur.stream.method.wire}, duration ${ps.duration}, '
        'fps ${ps.fps}, ${ps.tracks.length} tracks, audio ${cur.audioIndex} sub ${cur.subtitleIndex}');
    _osdState('playing', cur.item);
    _sync?.loaded();
    _sendTracks();
    _sendVersions();
    _sendQuality();
    if (cur.item.isAudio) {
      final art = cover?.call(cur.item);
      if (art != null) _osd('cover', art.toString());
    } else {
      unawaited(_sendSegments(cur));
      unawaited(_sendChapters(cur));
      unawaited(_sendTrickplay(cur));
      final beam = _settings.beamSimulator;
      final match = _settings.matchRefreshRate || beam;
      final hz = match ? await _matchRefreshRate(cur, highest: beam) : null;
      if (match) debugPrint('[session] refresh rate match: ${hz == null ? 'no change' : '$hz Hz'}');
      unawaited(_sendVideo(cur, announce: true, refreshHz: hz));
      if (beam) unawaited(_startBeam(cur));
    }

    if (firstLoad) {
      _webhook.send('play', cur.item, position: ps.position, extra: {'method': cur.stream.method.wire, 'hdr': ps.videoTransfer == 'pq' || ps.videoTransfer == 'hlg'});
    }
  }

  PlayerTrack? _trackFor(_Current cur, String type, int? embyIndex) {
    if (embyIndex == null) return null;
    return TrackPolicy.playerTrack(_player.state.value.tracks, type, embyIndex,
        ordinal: _ordinal(cur.source, type, embyIndex), fromFile: cur.stream.tracksMatchSource);
  }

  Future<void> _switchAudio(int index) async {
    final cur = _current;
    if (cur == null || index == cur.audioIndex) return;
    final stream = cur.source.streamByIndex(index);
    _sticky.audio = stream?.language;
    _rememberTracks();

    final track = cur.stream.tracksMatchSource ? _trackFor(cur, 'audio', index) : null;
    if (track != null) {
      _player.selectTrack('audio', track.id);
      cur.audioIndex = index;
      _sendTracks();
      _toast(l10n.audioToast(stream == null ? '$index' : TrackLabels.title(stream, l10n)));
      unawaited(_report(_api.reportProgress, eventName: 'AudioTrackChange'));
      return;
    }
    await _renegotiate(audioIndex: index, subtitleIndex: cur.subtitleIndex);
  }

  Future<void> _switchSubtitle(int index) async {
    final cur = _current;
    if (cur == null) return;
    final target = index < 0 ? null : index;
    if (target == null) {
      _sticky.subtitlesOff = true;
      _sticky.subtitle = null;
    } else {
      final stream = cur.source.streamByIndex(target);
      _sticky.subtitlesOff = false;
      _sticky.subtitle = stream?.language;
      _sticky.subtitleForced = stream?.isForced ?? false;
    }
    _rememberTracks();
    final burned = cur.stream.method == PlayMethod.transcode &&
        cur.source.streamByIndex(cur.subtitleIndex ?? -1)?.deliveryMethod == SubtitleDeliveryMethod.encode;
    if (burned && target != cur.subtitleIndex) {
      debugPrint('[session] subtitle ${cur.subtitleIndex} is burned in by the server: asking again for $target');
      await _renegotiate(audioIndex: cur.audioIndex, subtitleIndex: target);
      return;
    }
    final ok = await _applySubtitle(cur, target);
    if (!ok) {
      await _renegotiate(audioIndex: cur.audioIndex, subtitleIndex: target);
      return;
    }
    cur.subtitleIndex = target;
    _sendTracks();
    unawaited(_report(_api.reportProgress, eventName: 'SubtitleTrackChange'));
  }

  Future<void> _recallTracks(EmbyItem item) async {
    final key = item.seriesId ?? item.id;
    if (key == _stickyKey) return;
    _stickyKey = key;
    final saved = await TrackMemory.load(key);
    if (saved == null) return;
    _sticky
      ..audio = saved.audio
      ..subtitle = saved.subtitle
      ..subtitleForced = saved.subtitleForced
      ..subtitlesOff = saved.subtitlesOff;
  }

  void _rememberTracks() {
    final key = _stickyKey;
    if (key != null) unawaited(TrackMemory.save(key, _sticky));
  }

  Future<bool> _applySubtitle(_Current cur, int? index, {bool initial = false}) async {
    final fetch = ++_subtitleFetch;
    if (index == null) {
      _player.selectTrack('sub', null);
      return true;
    }
    final stream = cur.source.streamByIndex(index);
    if (stream == null) return true;

    final embeddedTrack = cur.stream.tracksMatchSource && !stream.isExternal
        ? _trackFor(cur, 'sub', index)
        : null;
    if (embeddedTrack != null) {
      if (!embeddedTrack.selected) _player.selectTrack('sub', embeddedTrack.id);
      return true;
    }

    if (_player.streamSubtitles && !stream.isExternal && stream.isTextSubtitleStream) {
      final track = _trackFor(cur, 'sub', index);
      if (track != null) {
        if (!track.selected) _player.selectTrack('sub', track.id);
        return true;
      }
      if (!initial) return false;
    }

    if (stream.deliveryMethod == SubtitleDeliveryMethod.encode && !cur.stream.tracksMatchSource) {
      return initial;
    }

    if (stream.isExternal || stream.isTextSubtitleStream) {
      final format = _subtitleFormat(stream);
      final url = _api.subtitleUrl(cur.item.id, cur.source, stream, format: format);
      final existing = _player.state.value.tracks
          .where((t) => t.type == 'sub' && t.externalUrl == url.toString())
          .firstOrNull;
      if (existing != null) {
        _player.selectTrack('sub', existing.id);
      } else if (_player.selectsFileTracks) {
        unawaited(_addFetchedSubtitle(cur, fetch, url, format, stream));
      } else {
        _player.addSubtitle(url, format: format, title: TrackLabels.title(stream, l10n), language: stream.language);
      }
      return true;
    }
    return false;
  }

  Future<void> _addFetchedSubtitle(_Current cur, int fetch, Uri url, String format, MediaStream stream) async {
    final notice = Timer(const Duration(seconds: 2), () {
      if (_current == cur && fetch == _subtitleFetch) _toast(l10n.subtitleLoading);
    });
    final watch = Stopwatch()..start();
    final wantsFonts = (format == 'ass' || format == 'ssa') && !cur.stream.tracksMatchSource;
    final fontsFetch = wantsFonts ? _api.fontFiles(cur.item.id, cur.source).catchError((Object _) => <String>[]) : null;
    final ok = await _api.fetchSubtitle(url);
    final fonts = await fontsFetch ?? const <String>[];
    notice.cancel();
    debugPrint('[session] subtitle ${stream.index} ${ok ? 'ready' : 'failed'} after ${watch.elapsedMilliseconds} ms');
    if (_current != cur || fetch != _subtitleFetch) return;
    if (!ok) return _toast(l10n.subtitleLoadFailed);
    _player.addSubtitle(url,
        format: format, title: TrackLabels.title(stream, l10n), language: stream.language, fonts: fonts);
  }

  void _warmUpSubtitle(EmbyItem item, MediaSourceInfo source, ResolvedStream stream, int? index) {
    if (_player.selectsFileTracks || index == null) return;
    final sub = source.streamByIndex(index);
    if (sub == null || !(sub.isExternal || sub.isTextSubtitleStream)) return;
    if (_player.streamSubtitles && !sub.isExternal) return;
    if (_player.readsFileSubtitles && !sub.isExternal && stream.tracksMatchSource) return;
    if (sub.deliveryMethod == SubtitleDeliveryMethod.encode && !stream.tracksMatchSource) return;
    _api.warmUpSubtitle(_api.subtitleUrl(item.id, source, sub, format: _subtitleFormat(sub)));
  }

  String _subtitleFormat(MediaStream s) =>
      _player.textSubtitleFormat ?? (s.codecLower == 'ass' || s.codecLower == 'ssa' ? 'ass' : 'srt');

  Future<void> _renegotiate({int? audioIndex, int? subtitleIndex}) async {
    final cur = _current;
    if (cur == null) return;
    final position = _player.state.value.position;
    _progressTimer?.cancel();
    await _reportStop();
    if (cur.stream.method == PlayMethod.transcode) {
      unawaited(_api.stopTranscode(cur.stream.playSessionId));
    }
    await _play(PlaybackRequest(
      cur.item,
      start: position,
      audioIndex: audioIndex,
      subtitleIndex: subtitleIndex ?? -1,
      mediaSourceId: cur.source.id,
    ));
  }

  void _sendVersions() {
    final cur = _current;
    if (cur == null) return;
    _osd('versions', [
      if (cur.versions.length > 1)
        for (final v in cur.versions)
          {
            'id': v.id,
            'label': VersionInfo(v).label,
            'detail': versionDetail(v, cur.versions, _runtimeLabel),
            'selected': v.id == cur.source.id,
          },
    ]);
  }

  String? _runtimeLabel(Duration? d) {
    if (d == null || d.inMinutes <= 0) return null;
    final h = d.inHours, m = d.inMinutes % 60;
    return h > 0 ? (m > 0 ? l10n.runtimeHoursMinutes(h, m) : l10n.runtimeHours(h)) : l10n.runtimeMinutes(m);
  }

  String _qualityLabel() =>
      _transcodeBitrate > 0 ? l10n.qualityTranscoding(mbpsLabel(_transcodeBitrate)) : l10n.qualityDirect;

  void _sendQuality() {
    _osd('quality', {
      'label': _qualityLabel(),
      'hint': l10n.qualityTranscodeDetail,
      'options': [
        {'id': '0', 'label': l10n.qualityDirect, 'detail': l10n.qualityDirectDetail, 'selected': _transcodeBitrate == 0},
        for (final bitrate in transcodeBitrates)
          {'id': '$bitrate', 'label': mbpsLabel(bitrate), 'selected': _transcodeBitrate == bitrate},
      ],
    });
  }

  Future<void> _switchQuality(int bitrate) async {
    final cur = _current;
    final target = normalizeTranscodeBitrate(bitrate);
    if (cur == null || _loading || target == _transcodeBitrate) return;
    _transcodeBitrate = target;
    _sendQuality();
    _toast(_qualityLabel());
    await _renegotiate(audioIndex: cur.audioIndex, subtitleIndex: cur.subtitleIndex);
  }

  Future<void> _switchVersion(String mediaSourceId) async {
    final cur = _current;
    if (cur == null || cur.source.id == mediaSourceId || _loading) return;
    final target = cur.versions.where((v) => v.id == mediaSourceId).firstOrNull;
    if (target == null) return;

    final oldAudio = cur.audioIndex == null ? null : cur.source.streamByIndex(cur.audioIndex!);
    final oldSub = cur.subtitleIndex == null ? null : cur.source.streamByIndex(cur.subtitleIndex!);
    final policy = TrackPolicy.choose(target, _settings, sticky: _sticky);
    final audio = TrackMatcher.match(oldAudio, target.audioStreams)?.index ?? policy.audioIndex;
    final sub = oldSub == null ? null : (TrackMatcher.match(oldSub, target.subtitleStreams)?.index ?? policy.subtitleIndex);

    final scope = _versionScope(cur.item);
    final key = VersionInfo(target).preferenceKey;
    _versionPrefs[scope] = key;
    onVersionChosen?.call(scope, key);
    _toast(l10n.versionToast(VersionInfo(target).label));

    final position = _player.state.value.position;
    _progressTimer?.cancel();
    await _reportStop();
    if (cur.stream.method == PlayMethod.transcode) unawaited(_api.stopTranscode(cur.stream.playSessionId));
    await _play(PlaybackRequest(
      cur.item,
      start: position,
      mediaSourceId: target.id,
      audioIndex: audio,
      subtitleIndex: sub ?? -1,
    ));
  }

  void _prefetchNext(EmbyItem item) {
    if (_queue.isNotEmpty) {
      final at = _queue.indexWhere((q) => q.id == item.id);
      _nextEpisode = at >= 0 && at + 1 < _queue.length ? _queue[at + 1] : null;
      return;
    }
    if (!item.isEpisode) return;
    _api.nextEpisode(item).then((next) async {
      if (next == null) return null;
      return await localize?.call(next) ?? next;
    }).then((next) {
      if (_current?.item.id != item.id || next == null) return;
      _nextEpisode = next;
      _osd('next', {
        'title': [next.episodeCode, next.name].whereType<String>().join('  '),
        'subtitle': next.seriesName,
        'image': ?artwork?.call(next).still?.toString(),
        'autoplay': _settings.autoPlayNextEpisode,
        'countdown': 10,
      });
    }).catchError((Object e) {
      debugPrint('[session] next episode lookup failed: $e');
    });
  }

  Future<void> _playNext() async {
    final next = _nextEpisode;
    final cur = _current;
    if (next == null || cur == null || _loading) return;
    final pos = _player.state.value.position;
    final dur = _player.state.value.duration;
    _progressTimer?.cancel();
    await _reportStop();
    if (dur > Duration.zero && pos.inMilliseconds > dur.inMilliseconds * 0.8) {
      unawaited(_api.markPlayed(cur.item.id).catchError((_) {}));
    }
    if (cur.stream.method == PlayMethod.transcode) {
      unawaited(_api.stopTranscode(cur.stream.playSessionId));
    }
    await _play(PlaybackRequest(next, start: Duration.zero));
  }

  Future<void> _followRoom(String itemId) async {
    final fetch = fetchItem;
    if (fetch == null || _finishing || _current?.item.id == itemId) return;
    final EmbyItem item;
    try {
      final fetched = await fetch(itemId);
      item = await localize?.call(fetched) ?? fetched;
    } catch (e) {
      debugPrint("[session] could not load the room's item: $e");
      return;
    }
    if (_finishing) return;
    final cur = _current;
    _progressTimer?.cancel();
    await _reportStop();
    if (cur != null && cur.stream.method == PlayMethod.transcode) unawaited(_api.stopTranscode(cur.stream.playSessionId));
    await _play(PlaybackRequest(item));
  }

  void _onEvent(PlayerEvent e) {
    switch (e) {
      case PlayerLoaded():
        unawaited(_onFileLoaded());
      case PlayerLoadError(:final message):
        _onLoadError(message);
      case PlayerOsdEvent(:final name, :final arg):
        _onOsdEvent(name, arg);
      case PlayerShutdown():
        unawaited(_finish(PlaybackEndReason.error));
    }
  }

  static const _directLoadTimeout = Duration(seconds: 20);
  static const _decodedLoadTimeout = Duration(seconds: 15);
  static const _transcodeLoadTimeout = Duration(seconds: 60);

  void _armLoadWatchdog(Duration timeout) {
    _loadWatchdog?.cancel();
    _loadWatchdog = Timer(timeout, _onLoadStalled);
  }

  void _onLoadStalled() {
    final cur = _current;
    if (cur == null || _finishing || !_loading) return;
    final s = _player.state.value;
    debugPrint('[session] "${cur.item.name}" has not started: ${cur.stream.method.wire}, '
        'buffering ${s.buffering}, position ${s.position}, buffered ${s.buffered}, ${s.tracks.length} tracks');
    final reload = cur.reload;
    if (cur.stream.method != PlayMethod.transcode && !cur.stream.fromRemotePath && !cur.audioDecodeTried && _player.canDecodeAudio && reload != null) {
      cur.audioDecodeTried = true;
      debugPrint('[session] retrying with the audio decoded by the app instead of passed through');
      reload(decodeAudio: true);
      _armLoadWatchdog(_decodedLoadTimeout);
      return;
    }
    _onLoadError('timed out waiting for the player to start');
  }

  void _onLoadError(String? error) {
    _loadWatchdog?.cancel();
    final cur = _current;
    if (cur == null) return;
    debugPrint('[session] player could not open stream: $error');
    final dropped = !_loading && cur.item.isChannel && _lastPosition >= _steadyAfter;
    if ((_reconnecting || dropped) && _reconnect(error ?? 'unknown')) return;
    if (cur.stream.method == PlayMethod.directPlay && cur.stream.moreAddresses) {
      _addressSkip = _addressItem == cur.item.id ? _addressSkip + 1 : 1;
      _addressItem = cur.item.id;
      debugPrint(cur.stream.fromRemotePath
          ? "[session] retrying through the server because the source's own address did not play"
          : '[session] retrying with the next address the server offers for this file');
      unawaited(_play(PlaybackRequest(cur.item,
          start: _player.state.value.position,
          audioIndex: cur.audioIndex,
          subtitleIndex: cur.subtitleIndex ?? -1)));
      return;
    }
    if (cur.stream.method != PlayMethod.transcode && !cur.directPlayFailedOver) {
      cur.directPlayFailedOver = true;
      _playerFellBack = true;
      debugPrint('[session] falling back to a server transcode because the player could not open the original');
      unawaited(_play(
        PlaybackRequest(cur.item,
            start: _player.state.value.position,
            audioIndex: cur.audioIndex,
            subtitleIndex: cur.subtitleIndex ?? -1),
        forceTranscode: true,
      ));
      return;
    }
    _loading = false;
    _osdState('error', cur.item, message: l10n.couldNotPlayVideo(error ?? l10n.unknownError));
    _reportFailure(cur.item, error ?? 'unknown', stream: cur.stream, kind: 'open');
  }

  static void _reportFailure(EmbyItem item, String error, {ResolvedStream? stream, required String kind}) {
    final source = stream?.source;
    final video = source?.video;
    final audio = source?.audioStreams.firstOrNull;
    final reasons = stream == null
        ? const <String>[]
        : (stream.url.queryParameters['TranscodeReasons'] ?? '').split(',').where((r) => r.isNotEmpty).toList();
    final title = item.seriesName != null ? '${item.seriesName} · ${item.name}' : item.name;
    unawaited(HubLink.report({
      'kind': kind,
      'title': title,
      'itemId': item.id,
      'error': error.length > 400 ? error.substring(0, 400) : error,
      'method': ?stream?.method.wire,
      'reasons': reasons,
      'player': Host.os,
      'media': {
        'container': ?source?.container,
        'video': ?video?.codec,
        'audio': ?audio?.codec,
        'bitrate': ?source?.bitrate,
        if (video?.width != null && video?.height != null) 'resolution': '${video!.width}x${video.height}',
      },
    }));
  }

  void _onOsdEvent(String name, String? arg) {
    switch (name) {
      case 'back':
        unawaited(_finish(PlaybackEndReason.userExit));
      case 'credits':
        debugPrint('[session] credits skipped, ending as watched');
        unawaited(_finish(PlaybackEndReason.finished));
      case 'audio':
        final i = int.tryParse(arg ?? '');
        if (i != null) unawaited(_switchAudio(i));
      case 'sub':
        final i = int.tryParse(arg ?? '');
        if (i != null) unawaited(_switchSubtitle(i));
      case 'version':
        if (arg != null) unawaited(_switchVersion(arg));
      case 'quality':
        final bitrate = int.tryParse(arg ?? '');
        if (bitrate != null) unawaited(_switchQuality(bitrate));
      case 'next':
        unawaited(_playNext());
      case 'next-cancel':
        _nextCancelled = true;
      case 'subscale-preview':
        SubtitleStyle.applyScale(_player, arg);
      case 'subscale':
        SubtitleStyle.applyScale(_player, arg, save: true);
      case 'subsearch':
        if (arg != null) unawaited(_searchSubtitles(arg));
      case 'subdownload':
        if (arg != null) unawaited(_downloadSubtitle(arg));
      case 'bars':
        _onBars(arg);
      case 'time-remaining':
        final on = arg == '1';
        unawaited(PlayerSettings.load().then((p) => p.copyWith(showTimeRemaining: on).save()));
    }
  }

  void _onBars(String? arg) {
    final sample = BarSample.parse(arg);
    if (sample == null || !_settings.autoCrop || _loading) return;
    final decision = _autoCrop.add(sample, _player.state.value.position);
    if (decision == _cropSent) return;
    if (decision.crop != _cropSent?.crop) {
      debugPrint('[session] black bars: crop ${decision.crop.toStringAsFixed(3)}${_autoCrop.locked ? ' (locked)' : ''}');
    }
    _cropSent = decision;
    _osd('crop', decision.toJson());
  }

  List<Map<String, String>> _searchLanguages() {
    final preferred = normalizeLanguage(_settings.preferredSubtitleLanguage);
    final first = preferred.isNotEmpty ? preferred : normalizeLanguage(l10n.localeName);
    return [
      for (final code in {first, ...languageNames.keys})
        if (code.isNotEmpty && searchLanguageCode(code) != null) {'id': code, 'label': languageNames[code] ?? code.toUpperCase()},
    ];
  }

  String _subtitleError(Object e) => e is EmbyApiException && (e.statusCode == 401 || e.statusCode == 403)
      ? l10n.subtitleSearchDenied
      : l10n.subtitleSearchFailed;

  static String? _fileName(MediaSourceInfo source) {
    final path = source.path?.trim() ?? '';
    if (path.isEmpty || path.startsWith('http')) return source.name;
    final name = path.split(RegExp(r'[\\/]')).last;
    return name.isEmpty ? source.name : name;
  }

  Future<void> _searchSubtitles(String language) async {
    final cur = _current;
    final code = searchLanguageCode(language);
    if (cur == null || code == null) return;
    try {
      var results = await _api.searchSubtitles(cur.item.id, cur.source.id, code);
      if (results.isEmpty && identical(_current, cur)) {
        debugPrint('[session] subtitle search for $code came back empty, asking once more');
        await Future<void>.delayed(const Duration(seconds: 2));
        results = await _api.searchSubtitles(cur.item.id, cur.source.id, code);
      }
      if (!identical(_current, cur)) return;
      _osd('subsearch', {
        'file': ?_fileName(cur.source),
        'results': [
          for (final r in results.take(50))
            {
              'id': r.id,
              'label': r.name,
              'detail': [
                ?r.provider,
                ?r.format,
                if (r.downloads != null) l10n.subtitleDownloadCount(r.downloads!),
                if (r.hashMatch) l10n.subtitleExactMatch,
              ].join('  ·  '),
            },
        ],
      });
    } catch (e) {
      debugPrint('[session] subtitle search: $e');
      _osd('subsearch', {'error': _subtitleError(e)});
    }
  }

  Future<void> _downloadSubtitle(String id) async {
    final cur = _current;
    if (cur == null) return;
    final known = {for (final s in cur.source.streams) s.index};
    String signature(MediaStream s) => '${s.isExternal}|${s.codec}|${s.language}|${s.displayTitle ?? s.title}';
    final knownSignatures = <String, int>{};
    for (final s in cur.source.streams) {
      if (s.type == MediaStreamType.subtitle) knownSignatures.update(signature(s), (n) => n + 1, ifAbsent: () => 1);
    }
    _toast(l10n.subtitleDownloading);
    try {
      await _api.downloadSubtitle(cur.item.id, cur.source.id, id);
    } catch (e) {
      debugPrint('[session] subtitle download: $e');
      _toast(_subtitleError(e));
      return;
    }
    for (var attempt = 0; attempt < 90; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!identical(_current, cur) || _finishing) return;
      if (attempt == 10) unawaited(_api.refreshItem(cur.item.id));
      final streams = await _api.currentStreams(cur.item.id, cur.source.id).catchError((Object _) => null);
      if (streams == null) continue;
      final seen = <String, int>{};
      final fresh = <MediaStream>[];
      for (final s in streams) {
        if (s.type != MediaStreamType.subtitle) continue;
        final n = seen.update(signature(s), (n) => n + 1, ifAbsent: () => 1);
        if (n > (knownSignatures[signature(s)] ?? 0)) fresh.add(s);
      }
      if (fresh.isEmpty) continue;
      final shifted = fresh.any((s) => known.contains(s.index));
      debugPrint('[session] downloaded subtitle showed up after ${(attempt + 1) * 2} s: '
          '${fresh.map((s) => '#${s.index} ${s.language}').join(', ')}${shifted ? ' (stream indexes moved)' : ''}');
      cur.stream = cur.stream.withSource(cur.source.withStreams(shifted ? streams : [...cur.source.streams, ...fresh]));
      await _switchSubtitle(fresh.first.index);
      _toast(l10n.subtitleAdded);
      return;
    }
    _toast(l10n.subtitleNotPickedUp);
  }

  static const _noTracksAfter = Duration(seconds: 3);

  void _onState() {
    final s = _player.state.value;
    final cur = _current;
    if (cur != null && _loading && !_finishing && !cur.noTracksReported && !s.buffering && s.tracks.isEmpty &&
        s.position - cur.loadFrom >= _noTracksAfter) {
      cur.noTracksReported = true;
      _onLoadError('the player is running without any audio or video tracks');
      return;
    }
    if (_current == null || _loading) return;
    if (s.position > Duration.zero) _lastPosition = s.position;
    final signature = '${s.videoTransfer}|${s.dolbyVision}';
    if (s.videoTransfer != null && signature != _videoSignature) {
      _videoSignature = signature;
      unawaited(_sendVideo(_current!));
    }
    if (s.paused != _lastPaused) {
      _lastPaused = s.paused;
      _webhook.send(s.paused ? 'pause' : 'resume', _current?.item, position: s.position);
      unawaited(_report(_api.reportProgress, eventName: s.paused ? 'Pause' : 'Unpause'));
    }
    if (s.ended && !_finishing) {
      if (_current!.item.isChannel) {
        if (!_reconnect('the stream ended')) _liveLost(_current!);
      } else if (_nextEpisode != null && !_nextCancelled && (_settings.autoPlayNextEpisode || _queue.isNotEmpty)) {
        unawaited(_playNext());
      } else {
        unawaited(_finish(PlaybackEndReason.finished));
      }
    }
  }

  bool _reconnect(String why) {
    final cur = _current;
    if (cur == null || _finishing || !cur.item.isChannel) return false;
    if (!_reconnecting && _lastPosition >= _steadyAfter) _reconnects = 0;
    if (_reconnects >= _reconnectDelays.length) return false;
    final wait = _reconnectDelays[_reconnects++];
    debugPrint('[session] live stream of "${cur.item.name}" dropped at $_lastPosition ($why), '
        'reconnecting in ${wait.inSeconds} s ($_reconnects of ${_reconnectDelays.length})');
    _loading = true;
    _reconnecting = true;
    cur.noTracksReported = true;
    _loadWatchdog?.cancel();
    _progressTimer?.cancel();
    _osdState('loading', cur.item);
    unawaited(_reopen(cur, wait));
    return true;
  }

  Future<void> _reopen(_Current cur, Duration wait) async {
    final transcoded = cur.stream.method == PlayMethod.transcode;
    final pause = Future<void>.delayed(wait);
    if (cur.reportedStart) {
      final stop = _reportStop();
      cur.reportedStart = false;
      await stop.timeout(const Duration(seconds: 5), onTimeout: () {});
      if (transcoded) unawaited(_api.stopTranscode(cur.stream.playSessionId));
    }
    await pause;
    if (_finishing || !identical(cur, _current)) return;
    await _play(
      PlaybackRequest(cur.item, audioIndex: cur.audioIndex, subtitleIndex: cur.subtitleIndex ?? -1),
      forceTranscode: transcoded,
    );
  }

  void _liveLost(_Current cur) {
    debugPrint('[session] live stream of "${cur.item.name}" keeps ending, giving up');
    _loading = true;
    cur.noTracksReported = true;
    _progressTimer?.cancel();
    _osdState('error', cur.item, message: l10n.liveStreamLost);
  }

  void _osd(String command, Object? data) => _player.osd(command, data);

  void _osdState(String phase, EmbyItem item, {String? message}) {
    final (title, subtitle) = _titles(item);
    final art = artwork?.call(item);
    _osd('state', {
      'phase': phase,
      'title': title,
      'subtitle': phase == 'loading' && _reconnecting ? l10n.liveReconnecting : subtitle,
      'message': ?message,
      'backdrop': ?(phase == 'loading' ? art?.backdrop?.toString() : null),
      'logo': ?art?.logo?.toString(),
    });
  }

  (String, String) _titles(EmbyItem item) {
    if (item.isChannel) return (item.name, item.overview ?? '');
    if (item.isAudio) return (item.name, [item.albumArtist, item.album].whereType<String>().join('  ·  '));
    if (item.isEpisode) {
      final code = item.episodeCode;
      return (item.seriesName ?? item.name, [code, item.name].whereType<String>().join('  '));
    }
    return (item.name, item.productionYear?.toString() ?? '');
  }

  void _sendTracks() {
    final cur = _current;
    if (cur == null) return;
    Map<String, Object?> entry(MediaStream s, bool selected) => {
          'id': s.index,
          'label': TrackLabels.title(s, l10n),
          'detail': TrackLabels.detail(s, l10n),
          'selected': selected,
        };
    _osd('tracks', {
      'audio': [for (final s in cur.source.audioStreams) entry(s, s.index == cur.audioIndex)],
      'subs': [for (final s in cur.source.subtitleStreams) entry(s, s.index == cur.subtitleIndex)],
    });
    _sendInfo(cur);
  }

  void _sendInfo(_Current cur) {
    final source = cur.source;
    final audioIndex = cur.audioIndex ?? source.defaultAudioStreamIndex;
    final rows = PlaybackInfo.rows(
      l10n,
      source: source,
      method: cur.stream.method,
      transcodeReasons: cur.stream.url.queryParameters['TranscodeReasons'],
      playerFellBack: _playerFellBack,
      audio: audioIndex == null ? source.audioStreams.firstOrNull : source.streamByIndex(audioIndex),
      subtitle: cur.subtitleIndex == null ? null : source.streamByIndex(cur.subtitleIndex!),
    );
    _osd('info', {
      'rows': [for (final r in rows) {'id': r.id, 'label': r.label, 'detail': r.detail}],
      'transcoding': cur.stream.method == PlayMethod.transcode,
    });
  }

  Future<void> _sendSegments(_Current cur) async {
    double? secs(int? ticks) => ticks == null ? null : ticks / 1e7;
    final segments = await _api.segments(cur.item.id).catchError((Object e) {
      debugPrint('[session] media segments: $e');
      return null;
    });
    if (!identical(_current, cur)) return;
    int? marker(String type) =>
        switch (type) {
          'IntroStart' => segments?.introStart,
          'IntroEnd' => segments?.introEnd,
          'CreditsStart' => segments?.creditsStart,
          _ => null,
        } ??
        cur.source.chapters.where((c) => c.markerType == type).firstOrNull?.startTicks;
    final runtime = cur.source.runTimeTicks ?? cur.item.runTimeTicks;
    final fallback = runtime != null && runtime > 120 * 10000000 ? runtime - 30 * 10000000 : null;
    var credits = cur.item.creditsStartTicks ?? marker('CreditsStart');
    if (credits != null && runtime != null && credits < runtime ~/ 2) credits = null;
    _osd('segments', {
      'introStart': ?secs(cur.item.introStartTicks ?? marker('IntroStart')),
      'introEnd': ?secs(cur.item.introEndTicks ?? marker('IntroEnd')),
      'creditsStart': ?secs(credits ?? fallback),
    });
  }

  Future<void> _sendTrickplay(_Current cur) async {
    if (_settings.trickplayMode == TrickplayMode.off || cur.item.isChannel || cur.source.liveStreamId != null) return;
    final key = '${cur.item.id}|${cur.source.id}';
    for (final other in _trickplay.entries) {
      if (other.key != key) unawaited(other.value.then((trickplay) => trickplay?.stopPreload()));
    }
    final screen = screenPixelWidth();
    final width = (screen * _settings.trickplaySize / 100).round();
    final trickplay = await (_trickplay[key] ??= _api.trickplay(cur.item.id, cur.source.id, width: width).catchError((Object e) {
      debugPrint('[session] trickplay: $e');
      return null;
    }));
    if (!identical(_current, cur) || _finishing) return;
    debugPrint('[session] trickplay for ${cur.item.id}: '
        '${trickplay == null ? 'none' : 'every ${trickplay.interval.inMilliseconds} ms'}');
    if (trickplay == null) return;
    _osd('trickplay', trickplay);
    unawaited(trickplay.preload(_player.state.value.position));
  }

  Future<void> _sendChapters(_Current cur) async {
    final chapters = await _api.chapters(cur.item).catchError((Object e) {
      debugPrint('[session] chapters: $e');
      return const <ChapterInfo>[];
    });
    if (!identical(_current, cur) || chapters.length < 2) return;
    _osd('chapters', [
      for (final c in chapters)
        {'time': c.startTicks / 1e7, 'title': ?c.name, 'image': ?_api.chapterImage(cur.item.id, c, width: 320)?.toString()},
    ]);
  }

  void _toast(String text) => _player.osd('toast', text);

  void _togetherToast(String text, {RoomMember? who}) {
    final image = who == null ? null : avatarOf?.call(who);
    if (image == null) return _toast(text);
    _player.osd('toast', {'text': text, 'image': '$image', 'name': who!.name});
  }

  Future<double?> _matchRefreshRate(_Current cur, {bool highest = false}) async {
    final fps = _player.state.value.fps ?? cur.source.video?.frameRate;
    if (fps == null) return null;
    return _player.matchRefreshRate(fps, highest: highest);
  }

  Future<void> _startBeam(_Current cur) async {
    final fps = _player.state.value.fps ?? cur.source.video?.frameRate;
    if (fps == null) {
      debugPrint('[session] beam simulator off: frame rate unknown');
      return;
    }
    final result = await _player.startBeamSimulator(fps);
    if (_current != cur) return;
    final skipped = result.skipped;
    if (skipped != null) {
      debugPrint('[session] beam simulator off: $skipped');
      _toast(l10n.beamSimulatorOff);
      return;
    }
    debugPrint('[session] beam simulator on: ${result.phases} refreshes per frame at ${result.hz.toStringAsFixed(3)} Hz');
    _toast(l10n.beamSimulatorOn(result.hz.toStringAsFixed(2)));
  }

  Future<void> _prepareHdr(bool hdrContent) async {
    if (!hdrContent || !_settings.autoHdr || !_settings.hdrPassthrough || _hdrAutoEnabled) return;
    final status = await NativeWindow.hdrStatus();
    debugPrint('[session] HDR video; display HDR supported ${status.supported}, on ${status.enabled}');
    if (!status.supported || status.enabled) return;
    debugPrint('[session] turning Windows HDR on');
    if (!await NativeWindow.setHdr(true)) {
      debugPrint('[session] could not turn on Windows HDR');
      return;
    }
    _hdrAutoEnabled = true;
    KeptDisplay.hdrOn = true;
    await NativeWindow.waitForHdr(true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
  }

  String? _videoFormat(_Current cur) {
    final s = _player.state.value;
    final gamma = s.videoTransfer;
    if (s.dolbyVision) return 'Dolby Vision';
    final declared = VersionInfo(cur.source).hdr;
    if (gamma == null) return declared;
    if (gamma != 'pq' && gamma != 'hlg') return null;
    return declared ?? (gamma == 'hlg' ? 'HLG' : 'HDR10');
  }

  Future<void> _sendVideo(_Current cur, {bool announce = false, double? refreshHz}) async {
    final display = await _player.displayHdr();
    if (_current != cur || _finishing) return;
    final format = _videoFormat(cur);
    final hdrOutput = format != null && _settings.hdrPassthrough && display.enabled;
    _osd('video', {
      'format': ?format,
      'output': format == null ? null : (hdrOutput ? 'HDR' : 'SDR'),
      'displayHdr': display.enabled,
    });
    if (!announce) return;
    final parts = [
      ?format,
      if (format != null) hdrOutput ? l10n.hdrOn : (display.supported ? l10n.toneMappedHdrOff : l10n.toneMappedSdr),
      if (refreshHz != null) l10n.displayHz(refreshHz.toStringAsFixed(refreshHz % 1 == 0 ? 0 : 3)),
    ];
    if (parts.isNotEmpty) _toast(parts.join('  ·  '));
  }

  Future<void> _tick() async {
    final report = _snapshot('TimeUpdate');
    if (report == null) return;
    _ticks++;
    unawaited(_api.rememberPosition(report));
    try {
      await _api.reportProgress(report);
      if (_ticks % 6 == 1) debugPrint('[session] progress ${report.position} sent');
    } catch (e) {
      debugPrint('[session] progress ${report.position} failed: $e');
    }
  }

  Future<void> _reportStop() async {
    final report = _snapshot(null);
    if (report != null) await _api.reportStoppedKept(report);
  }

  Future<void> _report(Future<void> Function(PlaybackReport) send, {required String? eventName}) async {
    final report = _snapshot(eventName);
    if (report != null) await _send(send, report);
  }

  PlaybackReport? _snapshot(String? eventName, {bool atEnd = false}) {
    final cur = _current;
    if (cur == null) return null;
    final s = _player.state.value;
    final position = atEnd && s.duration > Duration.zero
        ? s.duration
        : s.position > Duration.zero || _lastPosition < const Duration(seconds: 5)
            ? s.position
            : _lastPosition;
    return PlaybackReport(
      itemId: cur.item.id,
      stream: cur.stream,
      position: position,
      isPaused: s.paused,
      isMuted: s.muted,
      volume: s.volume.round(),
      audioStreamIndex: cur.audioIndex,
      subtitleStreamIndex: cur.subtitleIndex,
      eventName: eventName,
    );
  }

  Future<void> _send(Future<void> Function(PlaybackReport) send, PlaybackReport report) async {
    try {
      await send(report);
    } catch (e) {
      debugPrint('[session] ${report.eventName ?? 'report'} at ${report.position} failed: $e');
    }
  }

  Future<void> _finish(PlaybackEndReason reason) async {
    if (_finishing) return;
    _finishing = true;
    _loadWatchdog?.cancel();
    debugPrint('[session] finishing (${reason.name}) at ${_player.state.value.position}');
    _progressTimer?.cancel();
    _sync?.dispose(stopRoom: reason == PlaybackEndReason.userExit && !_closedByRoom);
    final cur = _current;
    final stopped = cur != null && cur.reportedStart ? _snapshot(null, atEnd: reason == PlaybackEndReason.finished) : null;
    final stopping = stopped == null ? null : _api.reportStoppedKept(stopped);
    if (cur != null && cur.reportedStart) _webhook.send('stop', cur.item, position: _player.state.value.position, extra: {'reason': reason.name});
    final volume = _player.state.value.volume;
    if (volume != _settings.volume) unawaited(PlayerSettings.load().then((p) => p.copyWith(volume: volume).save()));

    await _eventsSub?.cancel();
    _player.state.removeListener(_onState);
    await _player.close();
    for (final pending in _trickplay.values) {
      unawaited(pending.then((trickplay) => trickplay?.dispose()));
    }
    _trickplay.clear();
    if (_hdrAutoEnabled) {
      if (_settings.keepHdr) {
        debugPrint('[session] leaving Windows HDR on (keep after playback)');
      } else {
        debugPrint('[session] turning Windows HDR back off');
        KeptDisplay.hdrOn = false;
        unawaited(NativeWindow.setHdr(false));
      }
    }

    if (stopping != null) {
      final saved = await stopping.timeout(const Duration(seconds: 10), onTimeout: () => false);
      debugPrint('[session] stopped at ${stopped!.position}: ${saved ? 'saved' : 'not confirmed, kept for retry'}');
    }
    if (cur != null && cur.stream.method == PlayMethod.transcode) {
      unawaited(_api.stopTranscode(cur.stream.playSessionId));
    }
    if (identical(active, this)) active = null;
    if (!_done.isCompleted) _done.complete(reason);
  }

  static String _friendlyError(L10n l10n, Object e) {
    if (e is PlaybackRefusedException) {
      return switch (e.code) {
        'NotAllowed' => l10n.playbackNotAllowed,
        'NoCompatibleStream' => l10n.playbackNoStream,
        'RateLimitExceeded' => l10n.playbackRateLimited,
        _ => l10n.playbackRefused(e.code),
      };
    }
    if (e is SocketException || e is TimeoutException) return l10n.serverUnreachable;
    return l10n.playbackFailedWith('$e');
  }
}
