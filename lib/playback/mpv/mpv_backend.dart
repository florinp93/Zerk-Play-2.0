import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/emby/models/media_source.dart';
import '../../core/host.dart';
import '../../core/log/app_log.dart';
import '../../core/windows/native_window.dart';
import '../../core/windows/steady_frames.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/core/gamepad.dart';
import '../../ui/core/tv_scale.dart';
import '../../ui/player/player_osd.dart';
import '../../ui/widgets/net_image.dart';
import '../dialogue_downmix.dart';
import '../display_refresh.dart';
import '../interface_refresh.dart';
import '../media3/osd_model.dart';
import '../player_backend.dart';
import '../player_settings.dart';
import '../trickplay.dart';
import 'libmpv.dart' show MpvEndFileReason;
import 'mpv_options.dart';
import 'mpv_player.dart';
import 'video_host.dart';

typedef _TrickFile = ({String path, int w, int h});

final class MpvBackend implements PlayerBackend {
  MpvBackend({
    required this._navigator,
    required this._settings,
    required this.l10n,
    this.acceptInvalidCertificates = false,
  });

  final NavigatorState _navigator;
  final PlayerSettings _settings;

  final L10n l10n;
  final bool acceptInvalidCertificates;

  late final MpvPlayer _mpv;
  final _state = ValueNotifier(const PlayerState());
  final _events = StreamController<PlayerEvent>.broadcast(sync: true);
  final _osdReady = Completer<void>();
  final _refresh = DisplayRefreshMatcher();
  StreamSubscription<MpvEvent>? _sub;
  late final OsdModel _curtain = OsdModel(
    state: _state,
    send: (name, [arg]) => _events.add(PlayerOsdEvent(name, arg)),
    togglePause: () {},
    seekTo: (_) {},
  );
  Route<void>? _route;
  bool _videoShown = false;

  bool _framed = false;
  String? _softDeint;
  String? _rtxFilter;
  bool _rtxBusy = false;
  bool _confOnly = false;

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  Stream<PlayerEvent> get events => _events.stream;

  @override
  bool get selectsFileTracks => true;

  @override
  bool get streamSubtitles => false;

  @override
  bool get readsFileSubtitles => false;

  @override
  String? get textSubtitleFormat => null;

  @override
  Future<void> open() async {
    InterfaceRefresh.pause();
    SteadyFrames.pause();
    final wid = Host.isLinux ? null : await VideoHost.create();
    final logFile = _settings.detailedLog ? AppLog.sidePath('mpv') : null;
    final userConfigDir = _settings.useMpvConf ? await _userConfigDir() : null;
    _confOnly = userConfigDir != null && _settings.mpvConfOnly;
    final options = buildMpvOptions(
      userConfigDir: userConfigDir,
      wid: wid,
      settings: _settings,
      acceptInvalidCertificates: acceptInvalidCertificates,
      logFile: logFile,
      osdFontsDir: p.join(p.dirname(_osdScriptPath()), 'fonts'),
    );
    debugPrint('[mpv] options: ${[for (final e in options.entries) if (e.key != 'wid') '${e.key}=${e.value}'].join(' ')}');
    if (logFile != null) debugPrint('[mpv] detailed log: $logFile');
    _mpv = MpvPlayer.create(options: options, logLevel: _settings.detailedLog ? 'info' : 'warn');
    if (userConfigDir != null) {
      debugPrint('[mpv] loaded the user mpv.conf from $userConfigDir');
      for (final k in _appOwned) {
        _mpv.setProperty(k, options[k]!);
      }
      _mpv.setProperty('log-file', options['log-file'] ?? '');
    }
    if (Host.isLinux) await VideoHost.attach(_mpv.address);
    _sub = _mpv.events.listen(_onEvent);
    VideoHost.onInput = _mpv.commandAsync;
    _mpv.state.addListener(_onState);

    final route = PlayerOsdRoute(model: _curtain, controls: false);
    _route = route;
    unawaited(_navigator.push(route));

    final script = _osdScriptPath();
    debugPrint('[mpv] loading the OSD ${File(script).existsSync() ? '' : '(MISSING!) '}$script');
    _mpv.command(['load-script', script]);
    _mpv.setProperty('user-data/zerk/fullscreen', (await NativeWindow.isFullScreen()) ? 'yes' : 'no');
    await _osdReady.future.timeout(const Duration(seconds: 3), onTimeout: () {
      debugPrint('[mpv] the OSD script did not report ready within 3 s: the player UI will be missing');
    });
    osd('strings', _osdStrings(l10n));
    osd('ui', {
      'scale': TvScale.interface,
      'text': _navigator.mounted ? MediaQuery.textScalerOf(_navigator.context).scale(1) : 1.0,
    });
    osd('downmix', _confOnly ? null : {
      'on': _settings.stereoDownmix,
      'label': DialogueDownmix.mpvLabel,
      'af': DialogueDownmix.mpvFilter,
      'spdif': _settings.mpvSpdif,
    });
    osd('deinterlacer', {
      'filter': osdDeinterlacer(_settings, linux: Host.isLinux, confOnly: _confOnly),
      'mode': _settings.deinterlace,
    });
  }

  static Map<String, String> _osdStrings(L10n l) => {
        'back': l.back,
        'seek_back': l.seekBack('{n}'),
        'seek_forward': l.seekForward('{n}'),
        'mute': l.mute,
        'unmute': l.unmute,
        'play': l.play,
        'pause': l.pause,
        'audio': l.audio,
        'subtitles': l.subtitles,
        'chapters': l.chapters,
        'next_episode': l.nextEpisode,
        'settings': l.settings,
        'full_screen': l.fullScreen,
        'off': l.subtitleOff,
        'chapter': l.chapterNumber('{n}'),
        'version': l.version,
        'ends_at': l.endsAt('{n}'),
        'quality': l.playerQuality,
        'aspect_original': l.aspectOriginal,
        'aspect_original_detail': l.aspectOriginalDetail,
        'aspect_flat': l.aspectFlat,
        'aspect_scope': l.aspectScope,
        'aspect_zoom': l.aspectZoom,
        'aspect_zoom_detail': l.aspectZoomDetail,
        'aspect_stretch': l.aspectStretch,
        'aspect_stretch_detail': l.aspectStretchDetail,
        'aspect_ratio': l.aspectRatio,
        'aspect_toast': l.aspectToast('{n}'),
        'playback_speed': l.playbackSpeed,
        'subtitle_delay': l.subtitleDelay,
        'audio_delay': l.audioDelay,
        'subtitle_size': l.subtitleSize,
        'slider_hint': l.sliderHint,
        'search_subtitles': l.searchSubtitles,
        'searching': l.subtitleSearching,
        'no_subtitles_found': l.subtitleSearchEmpty,
        'playback_info': l.playbackInfo,
        'playback_info_detail': l.playbackInfoDetail,
        'info_stream': l.infoStream,
        'info_video_decoder': l.infoVideoDecoder,
        'info_dropped': l.infoDropped,
        'video_scaler': l.videoScaler,
        'chroma_scaler': l.chromaScaler,
        'info_shader': l.infoShader,
        'info_shader_n': l.infoShaderNumber('{n}'),
        'info_buffer_ahead': l.infoBufferAhead,
        'info_audio_output': l.infoAudioOutput,
        'info_bitstream': l.infoBitstream,
        'info_decoded': l.infoDecoded,
        'info_hardware': l.infoHardware,
        'info_software': l.infoSoftware,
        'hdr_on': l.badgeHdrOn,
        'tone_mapped': l.badgeToneMapped,
        'muted': l.muted,
        'press_back': l.pressBackToReturn,
        'skip_intro': l.skipIntro,
        'skip_credits': l.skipCredits,
        'up_next': l.upNext,
        'starts_in': l.startsIn('{n}'),
        'intro_skipped': l.introSkipped,
        'play_now': l.playNow,
        'keep_watching': l.keepWatching,
        'stereo_downmix': l.stereoDownmix,
        'stereo_downmix_detail': l.stereoDownmixDetail,
        'on': l.toggleOn,
        'deinterlace': l.deinterlace,
        'automatic': l.videoScalerAuto,
        'deinterlace_idle': l.deinterlaceIdle,
      };

  Future<void> _showVideo(bool show) async {
    if (show == _videoShown) return;
    _videoShown = show;
    debugPrint('[mpv] video window ${show ? 'shown' : 'hidden'}');
    Gamepad.playerSink = show ? (key) => _mpv.commandAsync(['keypress', key]) : null;
    await (show ? VideoHost.show() : VideoHost.hide());
  }

  @override
  bool get canDecodeAudio => false;

  @override
  void load(Uri url,
      {Duration? start, int? audioOrdinal, int? subtitleOrdinal, String? dolbyVision, MediaSourceInfo? source,
      bool decodeAudio = false,
      bool live = false}) {
    final opts = <String>[
      if (start != null && start > Duration.zero) 'start=${start.inMilliseconds / 1000}',
      'aid=${audioOrdinal ?? 'auto'}',
      'sid=${subtitleOrdinal ?? 'no'}',
      if (live) ...liveOptions,
    ];
    if (live) debugPrint('[mpv] live stream: ${liveOptions.join(' ')}');
    _mpv.command(['loadfile', url.toString(), 'replace', '-1', opts.join(',')]);
  }

  @override
  void selectTrack(String type, String? id) => _mpv.setProperty(type == 'audio' ? 'aid' : 'sid', id ?? 'no');

  @override
  void addSubtitle(Uri url,
          {required String format, required String title, String? language, List<String> fonts = const []}) =>
      _mpv.commandAsync(['sub-add', url.toString(), 'select', title, language ?? '']);

  @override
  void osd(String command, Object? data) {
    if (command == 'trickplay') return _setTrickplay(data is Trickplay ? data : null);
    if (command == 'toast' && data is Map) return unawaited(_sendPictureToast(data));
    final payload = data is String ? data : jsonEncode(data);
    if (command != 'strings' && command != 'crop') {
      debugPrint('[osd] -> $command ${payload.length > 300 ? '${payload.substring(0, 300)}...' : payload}');
    }
    _mpv.scriptMessage('zerk_osd', [command, payload]);
    if (command == 'next') unawaited(_sendNextImage(data is Map ? data['image'] as String? : null));
    if (command != 'state') return;
    _curtain.handle(command, data);
    if (_curtain.phase == 'loading') _framed = false;
    unawaited(_showVideo(_curtain.phase == 'playing' && _framed));
  }

  @override
  void setPaused(bool paused) => _mpv.setProperty('pause', paused ? 'yes' : 'no');

  @override
  void seek(Duration position) => _mpv.commandAsync(['seek', '${position.inMilliseconds / 1000}', 'absolute']);

  @override
  bool get adjustsSpeed => true;

  @override
  void setSpeed(double speed) => _mpv.setProperty('speed', '$speed');

  @override
  void setSubtitleScale(double scale) => _mpv.setProperty('sub-scale', scale.toStringAsFixed(2));

  @override
  Future<double?> matchRefreshRate(double fps, {bool highest = false}) async =>
      _refresh.matchFrameRate(fps, highest: highest)?.hz;

  @override
  Future<double> outputFrameRate(double fps) async {
    for (var i = 0; i < 30; i++) {
      final measured = double.tryParse(_mpv.getString('estimated-vf-fps') ?? '');
      if (measured != null && measured > 0) return DisplayRefreshMatcher.multipleOf(measured, fps * 2) == 1 ? fps * 2 : fps;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return fps;
  }

  @override
  Future<BeamResult> startBeamSimulator(double fps) async {
    if (!Host.isWindows) return (phases: 0, hz: 0.0, skipped: 'Windows only');
    if ((await NativeWindow.hdrStatus()).enabled) return (phases: 0, hz: 0.0, skipped: 'Windows HDR is on');
    final rate = await outputFrameRate(fps);
    final display = DisplayRefreshMatcher.currentRates();
    if (display == null) return (phases: 0, hz: 0.0, skipped: 'display rate unknown');
    final phases = DisplayRefreshMatcher.multipleOf(display.signal, rate);
    if (phases == null || phases < 2 || DisplayRefreshMatcher.multipleOf(display.desktop, rate) != phases) {
      return (phases: 0, hz: display.signal, skipped: 'the display rate is not a multiple of ${rate.toStringAsFixed(3)} fps');
    }
    final bitstream = !_settings.stereoDownmix && _settings.mpvSpdif.isNotEmpty;
    _mpv.setProperty('video-sync', bitstream ? 'display-vdrop' : 'display-resample');
    _mpv.setProperty('interpolation', 'no');
    _mpv.setProperty('glsl-shader-opts',
        'PHASES=$phases,GAIN=${_settings.beamGain.toStringAsFixed(2)},REVERSE=${_settings.beamReverse ? 1 : 0}');
    _mpv.command(['change-list', 'glsl-shaders', 'append', p.join(p.dirname(_osdScriptPath()), 'beam_simulator.glsl')]);
    return (phases: phases, hz: display.signal, skipped: null);
  }

  @override
  Future<DisplayHdrStatus> displayHdr() => NativeWindow.hdrStatus();

  @override
  Future<void> close() async {
    if (_settings.keepRefreshRate) {
      _refresh.keep();
    } else {
      _refresh.restore();
    }
    InterfaceRefresh.resume();
    SteadyFrames.resume();
    await _sub?.cancel();
    _mpv.state.removeListener(_onState);
    VideoHost.onInput = null;
    Gamepad.playerSink = null;
    await VideoHost.hide();
    if (Host.isLinux) await VideoHost.detach();
    _mpv.dispose();
    _resetTrickplay(null);
    final route = _route;
    _route = null;
    if (route != null && route.isActive) _navigator.removeRoute(route);
    _curtain.dispose();
    await _events.close();
  }

  void _matchDeinterlacer() {
    if (_confOnly || !usesD3d11Deinterlacer(_settings, linux: Host.isLinux)) return;
    final hwdec = _mpv.getString('hwdec-current') ?? '';
    if (hwdec.isEmpty) return;
    final software = hwdec == 'no';
    final want = software ? 'bwdif' : 'd3d11vpp';
    if (want == (_softDeint ?? 'd3d11vpp')) return;
    debugPrint('[mpv] ${software ? 'software decoding, deinterlacing with bwdif' : 'hardware decoding, back to d3d11vpp'}');
    _mpv.command(['vf', 'remove', '@zdeint']);
    _mpv.command(['vf', 'add', deinterlaceFilter(want, _settings.deinterlace)]);
    _softDeint = software ? want : null;
    osd('deinterlacer', {'filter': want, 'mode': _settings.deinterlace});
  }

  Future<void> _matchRtxVideo() async {
    if (_rtxBusy || !wantsRtxVideo(_settings, linux: Host.isLinux)) return;
    _rtxBusy = true;
    try {
      final hwdec = _mpv.getString('hwdec-current') ?? '';
      final params = _mpv.state.value.videoParams;
      final w = (params['w'] as num?)?.toInt() ?? 0;
      final h = (params['h'] as num?)?.toInt() ?? 0;
      final gamma = params['gamma'] as String?;
      String? want;
      String? skipped;
      if (hwdec != 'd3d11va') {
        skipped = 'needs d3d11va hardware decoding, decoder is ${hwdec.isEmpty ? 'unknown' : hwdec}';
      } else if (w > 0 && h > 0) {
        var scale = 1.0;
        if (_settings.rtxSuperResolution) {
          final screens = await NativeWindow.monitors();
          final screen = screens.where((m) => m.current).firstOrNull ?? screens.where((m) => m.primary).firstOrNull;
          if (screen != null) {
            scale = rtxUpscaleFactor(videoW: w, videoH: h, screenW: screen.width, screenH: screen.height);
          }
        }
        final sdr = gamma != 'pq' && gamma != 'hlg';
        final trueHdr = _settings.rtxVideoHdr && _settings.hdrPassthrough && sdr && (await NativeWindow.hdrStatus()).enabled;
        want = rtxVideoFilter(scale: scale, trueHdr: trueHdr);
        if (want == null) skipped = 'nothing to do for ${w}x$h ${gamma ?? ''}';
      }
      if (_route == null || want == _rtxFilter) return;
      if (_rtxFilter != null) _mpv.command(['vf', 'remove', '@zrtx']);
      if (want != null) _mpv.command(['vf', 'add', want]);
      _rtxFilter = want;
      debugPrint('[mpv] RTX Video: ${want ?? 'off ($skipped)'}');
      osd('rtx', want == null ? null : {'vsr': want.contains('scaling-mode=nvidia'), 'hdr': want.contains('nvidia-true-hdr')});
    } finally {
      _rtxBusy = false;
    }
  }

  void _onEvent(MpvEvent e) {
    switch (e) {
      case MpvFileLoaded():
        final s = _mpv.state.value;
        debugPrint('[mpv] file loaded: hwdec=${s.hwdec} video=${s.videoParams} fps=${s.containerFps}');
        _events.add(const PlayerLoaded());
      case MpvPlaybackRestart():
        if (!_framed) debugPrint('[mpv] first frame (hwdec ${_mpv.getString('hwdec-current')})');
        _framed = true;
        _matchDeinterlacer();
        unawaited(_matchRtxVideo());
        if (_curtain.phase == 'playing') unawaited(_showVideo(true));
      case MpvEndFile(:final reason, :final error) when reason == MpvEndFileReason.error:
        debugPrint('[mpv] end of file: ERROR $error');
        _events.add(PlayerLoadError(error));
      case MpvEndFile(:final reason):
        debugPrint('[mpv] end of file (reason $reason)');
      case MpvClientMessage(:final args) when args.firstOrNull == 'zerk-event':
        final name = args.elementAtOrNull(1);
        if (name != 'trick' && name != 'bars') debugPrint('[osd] event $name${args.length > 2 ? ' ${args[2]}' : ''}');
        switch (name) {
          case null:
            break;
          case 'ready':
            if (!_osdReady.isCompleted) _osdReady.complete();
          case 'trick':
            unawaited(_sendTrick(args.elementAtOrNull(2)));
          case 'fullscreen':
            unawaited(_toggleFullscreen());
          default:
            _events.add(PlayerOsdEvent(name, args.elementAtOrNull(2)));
        }
      case MpvShutdown():
        _events.add(const PlayerShutdown());
      default:
        break;
    }
  }

  void _onState() {
    final s = _mpv.state.value;
    _state.value = PlayerState(
      position: s.position,
      duration: s.duration,
      paused: s.paused,
      buffering: s.buffering,
      ended: s.eofReached,
      muted: s.muted,
      volume: s.volume,
      videoTransfer: s.videoParams['gamma'] as String?,
      dolbyVision: s.videoParams['colormatrix'] == 'dolbyvision',
      fps: s.containerFps,
      tracks: [
        for (final t in s.tracks)
          if (t.type == 'audio' || t.type == 'sub')
            PlayerTrack(
              id: '${t.id}',
              type: t.type,
              ordinal: t.external ? null : t.id,
              ffIndex: t.ffIndex,
              external: t.external,
              externalUrl: t.externalFilename,
              selected: t.selected,
            ),
      ],
    );
  }

  int _nextImageSerial = 0;

  Future<void> _sendNextImage(String? url) async {
    final serial = ++_nextImageSerial;
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null) return;
    try {
      final image = await _resolve(NetImageProvider(uri, decodeWidth: _nextImageWidth));
      final dir = Directory(p.join((await getTemporaryDirectory()).path, 'zerk_play_osd'));
      await dir.create(recursive: true);
      for (final f in dir.listSync()) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
      final files = <String, String>{};
      for (final grey in [true, false]) {
        final bytes = await _cardStill(image, grey: grey);
        final file = File(p.join(dir.path, 'next-$serial-${grey ? 'grey' : 'colour'}.bgra'));
        await file.writeAsBytes(bytes, flush: true);
        files[grey ? 'grey' : 'colour'] = file.path;
      }
      image.dispose();
      if (serial != _nextImageSerial) return;
      _mpv.scriptMessage('zerk_osd', ['next-image', jsonEncode({
        'url': url,
        ...files,
        'w': _nextImageWidth,
        'h': _nextImageWidth * 9 ~/ 16,
      })]);
    } catch (e) {
      debugPrint('[mpv] up-next still failed: $e');
    }
  }

  static const _nextImageWidth = 800;

  int _toastSerial = 0;

  Future<void> _sendPictureToast(Map data) async {
    final text = data['text'] as String? ?? '';
    final serial = ++_toastSerial;
    final uri = Uri.tryParse(data['image'] as String? ?? '');
    try {
      if (uri == null) throw const FormatException('no picture');
      final image = await _resolve(NetImageProvider(uri, decodeWidth: _toastImageSize)).timeout(const Duration(seconds: 2));
      final bytes = await _roundPicture(image);
      image.dispose();
      final dir = Directory(p.join((await getTemporaryDirectory()).path, 'zerk_play_osd_toast'));
      await dir.create(recursive: true);
      for (final f in dir.listSync()) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
      final file = File(p.join(dir.path, 'toast-$serial.bgra'));
      await file.writeAsBytes(bytes, flush: true);
      if (serial != _toastSerial) return;
      _mpv.scriptMessage('zerk_osd', ['toast-image', jsonEncode({'text': text, 'image': file.path, 'size': _toastImageSize})]);
    } catch (e) {
      debugPrint('[mpv] toast picture: $e');
      if (serial == _toastSerial) _mpv.scriptMessage('zerk_osd', ['toast', text]);
    }
  }

  static const _toastImageSize = 96;

  Trickplay? _trickplay;
  int _trickGeneration = 0;
  int _trickSerial = 0;
  final _trickFiles = <int, _TrickFile>{};
  Directory? _trickDir;

  static const _trickFileLimit = 96;

  void _setTrickplay(Trickplay? trickplay) {
    if (identical(trickplay, _trickplay)) return;
    _resetTrickplay(trickplay);
    final config = trickplay == null ? null : {'interval': trickplay.interval.inMilliseconds / 1000};
    _mpv.scriptMessage('zerk_osd', ['trickplay', jsonEncode(config)]);
  }

  void _resetTrickplay(Trickplay? trickplay) {
    _trickplay = trickplay;
    _trickGeneration++;
    unawaited(_clearTrickFiles());
  }

  Future<Directory> _trickDirectory() async {
    final dir = _trickDir ??= Directory(p.join((await getTemporaryDirectory()).path, 'zerk_play_osd_trick'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> _clearTrickFiles() async {
    _trickFiles.clear();
    final keep = 'trick-$_trickGeneration-';
    try {
      final dir = await _trickDirectory();
      for (final f in dir.listSync()) {
        if (p.basename(f.path).startsWith(keep)) continue;
        try {
          f.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _sendTrick(String? arg) async {
    final trickplay = _trickplay;
    final parts = (arg ?? '').split('|');
    final secs = double.tryParse(parts.first);
    final reach = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    if (trickplay == null || secs == null) return;
    final serial = ++_trickSerial;
    final generation = _trickGeneration;
    final center = trickplay.indexAt(Duration(milliseconds: (secs * 1000).round()));
    Future<_TrickFile?> file(int? index) async =>
        index == null ? null : _trickFiles[index] ?? await _writeTrickFile(trickplay, index, generation);
    final files = await Future.wait([for (final index in Trickplay.window(center, reach, trickplay.count)) file(index)]);
    if (serial != _trickSerial || generation != _trickGeneration || files.every((f) => f == null)) return;
    final frames = [for (final f in files) f == null ? {} : {'path': f.path, 'w': f.w, 'h': f.h}];
    _mpv.scriptMessage('zerk_osd', ['trick-image', jsonEncode({'frames': frames})]);
  }

  Future<_TrickFile?> _writeTrickFile(Trickplay trickplay, int index, int generation) async {
    final frame = await trickplay.frame(index);
    if (frame == null) return null;
    try {
      final pixels = await _framePixels(frame);
      if (generation != _trickGeneration) return null;
      final path = p.join((await _trickDirectory()).path, 'trick-$generation-$index.bgra');
      await File(path).writeAsBytes(pixels.bytes, flush: true);
      if (generation != _trickGeneration) return null;
      final file = (path: path, w: pixels.w, h: pixels.h);
      _trickFiles[index] = file;
      while (_trickFiles.length > _trickFileLimit) {
        final old = _trickFiles.remove(_trickFiles.keys.first)!;
        try {
          File(old.path).deleteSync();
        } catch (_) {}
      }
      return file;
    } catch (e) {
      debugPrint('[mpv] trickplay thumbnail: $e');
      return null;
    } finally {
      frame.dispose();
    }
  }

  static Future<({Uint8List bytes, int w, int h})> _framePixels(TrickplayFrame frame) async {
    final w = frame.source.width.round(), h = frame.source.height.round();
    final recorder = ui.PictureRecorder();
    frame.paint(Canvas(recorder), Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    return (bytes: await _bgraPixels(recorder, w, h), w: w, h: h);
  }

  static Future<Uint8List> _bgraPixels(ui.PictureRecorder recorder, int w, int h) async {
    final picture = recorder.endRecording();
    final out = await picture.toImage(w, h);
    picture.dispose();
    final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
    out.dispose();
    final px = data!.buffer.asUint8List();
    for (var i = 0; i < px.length; i += 4) {
      final red = px[i];
      px[i] = px[i + 2];
      px[i + 2] = red;
    }
    return px;
  }

  static Future<Uint8List> _roundPicture(ui.Image image) {
    const size = _toastImageSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.clipPath(Path()..addOval(const Rect.fromLTWH(0, 0, size + 0.0, size + 0.0)));
    final src = Offset.zero & Size(image.width.toDouble(), image.height.toDouble());
    final fit = applyBoxFit(BoxFit.cover, src.size, const Size(size + 0.0, size + 0.0));
    canvas.drawImageRect(image, Alignment.center.inscribe(fit.source, src), const Rect.fromLTWH(0, 0, size + 0.0, size + 0.0),
        Paint()..filterQuality = FilterQuality.medium);
    return _bgraPixels(recorder, size, size);
  }

  static Future<ui.Image> _resolve(ImageProvider provider) {
    final done = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      stream.removeListener(listener);
      done.complete(info.image.clone());
      info.dispose();
    }, onError: (e, _) {
      stream.removeListener(listener);
      done.completeError(e);
    });
    stream.addListener(listener);
    return done.future;
  }

  static Future<Uint8List> _cardStill(ui.Image image, {required bool grey}) {
    const w = _nextImageWidth, h = _nextImageWidth * 9 ~/ 16;
    const r = Radius.circular(36);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.clipRRect(RRect.fromLTRBAndCorners(0, 0, w.toDouble(), h.toDouble(), topLeft: r, topRight: r));
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (grey) {
      paint.colorFilter = const ColorFilter.matrix([
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0, 0, 0, 1, 0,
      ]);
    }
    final src = Offset.zero & Size(image.width.toDouble(), image.height.toDouble());
    final fit = applyBoxFit(BoxFit.cover, src.size, const Size(w + 0.0, h + 0.0));
    canvas.drawImageRect(image, Alignment.center.inscribe(fit.source, src), Offset.zero & const Size(w + 0.0, h + 0.0), paint);
    return _bgraPixels(recorder, w, h);
  }

  Future<void> _toggleFullscreen() async {
    final fs = await NativeWindow.toggleFullScreen();
    _mpv.setProperty('user-data/zerk/fullscreen', fs ? 'yes' : 'no');
    await VideoHost.focus();
  }

  static const _appOwned = [
    'keep-open', 'idle', 'osc', 'osd-level', 'osd-bar', 'osd-on-seek', 'msg-level',
    'input-vo-keyboard', 'input-cursor', 'cursor-autohide', 'sub-auto', 'audio-file-auto',
  ];

  static Future<String?> _userConfigDir() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return await File(p.join(dir.path, 'mpv.conf')).exists() ? dir.path : null;
    } catch (e) {
      debugPrint('[mpv] mpv.conf: $e');
      return null;
    }
  }

  static String _osdScriptPath() => p.join(
        p.dirname(Platform.resolvedExecutable),
        'data', 'flutter_assets', 'assets', 'mpv', 'zerk_osd.lua',
      );
}
