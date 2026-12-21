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
import '../tizen.dart';
import '../../../lib/playback/media3/osd_model.dart';
import '../../../lib/playback/player_backend.dart';
import '../../../lib/playback/player_settings.dart';
import '../dom.dart';
import '../pages/title_page.dart';
import 'player_page.dart';
import 'vtt.dart';

extension type AvPlay._(JSObject _) implements JSObject {
  external void open(String url);
  external void close();
  external void prepareAsync(JSFunction success, JSFunction error);
  external void play();
  external void pause();
  external void stop();
  external void seekTo(int ms, JSFunction success, JSFunction error);
  external int getDuration();
  external int getCurrentTime();
  external String getState();
  external void setDisplayRect(int x, int y, int width, int height);
  external void setDisplayMethod(String method);
  external void setListener(JSObject listener);
  external void setStreamingProperty(String type, String value);
  external void suspend();
  external void restore();
  external JSArray<AvTrack> getTotalTrackInfo();
  external void setSelectTrack(String type, int index);
  external void setSilentSubtitle(bool silent);

  static AvPlay? get instance {
    final apis = globalContext['webapis'];
    if (apis == null || apis.isUndefinedOrNull) return null;
    final player = (apis as JSObject)['avplay'];
    if (player == null || player.isUndefinedOrNull) return null;
    return player as AvPlay;
  }

  static bool get available => instance != null;
}

extension type AvTrack._(JSObject _) implements JSObject {
  external int get index;
  external String get type;
  @JS('extra_info')
  external String get extraInfo;
}

final class AvPlayBackend implements PlayerBackend {
  AvPlayBackend({required this._settings, required this.l10n, required this.actions, required this._remove});

  PlayerSettings _settings;
  final L10n l10n;
  final PageActions actions;
  final void Function(PlayerPage page) _remove;

  final AvPlay _player = AvPlay.instance!;
  final _state = ValueNotifier(const PlayerState());
  final _events = StreamController<PlayerEvent>.broadcast(sync: true);
  late final OsdModel _osd = OsdModel(
    state: _state,
    send: (name, [arg]) => _events.add(PlayerOsdEvent(name, arg)),
    togglePause: () => setPaused(!_paused),
    seekTo: seek,
    setAspect: (mode) => _safe(() => _player.setDisplayMethod(switch (mode) {
          'zoom' => 'PLAYER_DISPLAY_MODE_CROPPED_FULL',
          'fill' => 'PLAYER_DISPLAY_MODE_FULL_SCREEN',
          _ => 'PLAYER_DISPLAY_MODE_LETTER_BOX',
        })),
  )..subtitleScale = _settings.subtitleScale;

  final _surface = el('object', cls: 'player-video avplay-surface');
  PlayerPage? _page;
  JSFunction? _visibility;

  int _generation = 0;
  bool _opened = false;
  bool _prepared = false;
  bool _loaded = false;
  bool _paused = false;
  bool _buffering = false;
  bool _ended = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  final _subs = <_Sub>[];
  int _subCount = 0;
  String? _wantedSub;
  List<VttCue> _cues = const [];
  String _shownCue = '';

  final _fileTracks = <_FileTrack>[];
  bool _fileSub = false;
  bool _subPending = false;
  bool _subHold = false;
  Duration? _subArmAt;
  Timer? _subHoldTimer;
  Timer? _fileTextTimer;

  @override
  ValueListenable<PlayerState> get state => _state;

  @override
  Stream<PlayerEvent> get events => _events.stream;

  @override
  bool get selectsFileTracks => false;

  @override
  bool get streamSubtitles => false;

  @override
  bool get readsFileSubtitles => true;

  @override
  String? get textSubtitleFormat => 'vtt';

  @override
  Future<void> open() async {
    _surface.setAttribute('type', 'application/avplayer');
    web.document.documentElement?.classList.add('avplay');
    web.document.body?.classList.add('avplay');
    final visibility = _visibility = ((web.Event _) {
      if (!_opened) return;
      if (web.document.hidden) {
        if (_prepared && !_paused) setPaused(true);
        _safe(() => _player.suspend());
      } else {
        _safe(() => _player.restore());
        _push();
      }
    }).toJS;
    web.document.addEventListener('visibilitychange', visibility);
    final page = _page = PlayerPage(_osd, l10n, video: _surface, settings: _settings, actions: actions);
    actions.push(page);
  }

  JSObject _listener(int generation) {
    bool current() => generation == _generation && !_events.isClosed;
    final listener = JSObject()
      ..['onbufferingstart'] = (() {
        if (current()) _setBuffering(true);
      }).toJS
      ..['onbufferingcomplete'] = (() {
        if (current()) _setBuffering(false);
      }).toJS
      ..['oncurrentplaytime'] = ((JSNumber ms) {
        if (!current()) return;
        _position = Duration(milliseconds: ms.toDartInt);
        final armAt = _subArmAt;
        if (armAt != null && _position >= armAt) {
          _armedSwitch();
        } else if (_subPending) {
          _applyFileSub();
        }
        _renderCues();
        _push();
      }).toJS
      ..['onstreamcompleted'] = (() {
        if (!current()) return;
        _ended = true;
        _paused = true;
        _push();
      }).toJS
      ..['onerror'] = ((JSAny? type) {
        if (current()) _fail('${type ?? 'error'}');
      }).toJS
      ..['onerrormsg'] = ((JSAny? type, JSAny? message) {
        if (current()) _fail('${type ?? 'error'}: ${message ?? ''}');
      }).toJS
      ..['onevent'] = ((JSAny? type, JSAny? data) {
        if (current()) debugPrint('[avplay] event $type $data');
      }).toJS
      ..['onsubtitlechange'] = ((JSAny? duration, JSAny? text, JSAny? a, JSAny? b) {
        if (!current() || !_fileSub) return;
        if (_subArmAt != null) {
          _armedSwitch();
          return;
        }
        if (!_subHold) _showFileText(text?.dartify()?.toString() ?? '', duration?.dartify());
      }).toJS;
    return listener;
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
    final fileSource = url.path.toLowerCase().endsWith('.m3u8') ? null : source;
    final generation = ++_generation;
    _reset();
    _state.value = const PlayerState();
    try {
      _player.open(url.toString());
      _opened = true;
      _player
        ..setDisplayRect(0, 0, 1920, 1080)
        ..setDisplayMethod('PLAYER_DISPLAY_MODE_LETTER_BOX')
        ..setListener(_listener(generation));
    } catch (e) {
      _fail('$e');
      return;
    }
    _setBuffering(true);
    _player.prepareAsync(
      (() {
        if (generation != _generation || _events.isClosed) return;
        _prepared = true;
        _duration = Duration(milliseconds: _player.getDuration());
        _safe(() => _player.setSilentSubtitle(true));
        _readFileTracks(fileSource);
        _preselectFileSub(fileSource, subtitleOrdinal);
        void begin() {
          if (generation != _generation) return;
          _player.play();
          if (_fileSub) {
            _subArmAt = _position + const Duration(seconds: 1);
            _subHold = true;
            _safe(() => _player.setSilentSubtitle(false));
          }
          _paused = false;
          _setBuffering(false);
          _markLoaded();
        }

        if (start != null && start > Duration.zero) {
          _position = start;
          _player.seekTo(start.inMilliseconds, begin.toJS, ((JSAny? _) => begin()).toJS);
        } else {
          begin();
        }
      }).toJS,
      ((JSAny? error) {
        if (generation == _generation) _fail('$error');
      }).toJS,
    );
  }

  void _readFileTracks(MediaSourceInfo? source) {
    _fileTracks.clear();
    if (source == null) return;
    final List<AvTrack> all;
    try {
      all = _player.getTotalTrackInfo().toDart;
    } catch (e) {
      debugPrint('[avplay] track info: $e');
      return;
    }
    final audios = [for (final s in source.audioStreams) if (!s.isExternal) s];
    final texts = [for (final s in source.subtitleStreams) if (!s.isExternal && s.isTextSubtitleStream) s];
    final avAudio = [for (final t in all) if (t.type == 'AUDIO') t];
    final avText = [for (final t in all) if (t.type == 'TEXT') t];
    if (avAudio.length == audios.length) {
      for (final (i, t) in avAudio.indexed) {
        _fileTracks.add(_FileTrack('file-audio-${t.index}', 'audio', t.index, audios[i].index)..selected = i == 0);
      }
    }
    final matched = _matchText(avText, texts);
    for (final (t, embyIndex) in matched) {
      _fileTracks.add(_FileTrack('file-sub-${t.index}', 'sub', t.index, embyIndex));
    }
    debugPrint('[avplay] file tracks: audio ${avAudio.length}/${audios.length}, '
        'text ${avText.length}/${texts.length}, matched ${matched.length}');
  }

  void _preselectFileSub(MediaSourceInfo? source, int? ordinal) {
    if (source == null || ordinal == null) return;
    final internal = [for (final s in source.subtitleStreams) if (!s.isExternal) s];
    if (ordinal < 1 || ordinal > internal.length) return;
    final embyIndex = internal[ordinal - 1].index;
    final file = _fileTracks.where((t) => t.type == 'sub' && t.embyIndex == embyIndex).firstOrNull;
    if (file == null) return;
    file.selected = true;
    _fileSub = true;
  }

  static List<(AvTrack, int)> _matchText(List<AvTrack> avText, List<MediaStream> texts) {
    final matched = <(AvTrack, int)>[];
    final pending = <(AvTrack, int)>[];
    var e = 0;
    for (final t in avText) {
      final lang = _trackLanguage(t);
      if (lang == null) {
        if (e >= texts.length) break;
        pending.add((t, texts[e++].index));
        continue;
      }
      var j = e;
      while (j < texts.length && !_sameLanguage(lang, texts[j].language)) {
        j++;
      }
      if (j >= texts.length) {
        pending.clear();
        continue;
      }
      if (j == e) matched.addAll(pending);
      pending.clear();
      matched.add((t, texts[j].index));
      e = j + 1;
    }
    matched.addAll(pending);
    return matched;
  }

  static String? _trackLanguage(AvTrack t) {
    try {
      final info = jsonDecode(t.extraInfo);
      final lang = (info is Map ? info['track_lang'] ?? info['language'] : null)?.toString().trim().toLowerCase() ?? '';
      return lang.length < 2 || const {'un', 'und', 'notset', 'unknown'}.contains(lang) ? null : lang;
    } catch (_) {
      return null;
    }
  }

  static bool _sameLanguage(String av, String? emby) {
    if (emby == null) return false;
    final e = emby.toLowerCase();
    return av == e || (e.length >= 2 && av == e.substring(0, 2)) || _iso1[e] == av;
  }

  static const _iso1 = {
    'eng': 'en', 'ger': 'de', 'deu': 'de', 'fre': 'fr', 'fra': 'fr', 'spa': 'es', 'ita': 'it', 'por': 'pt',
    'dut': 'nl', 'nld': 'nl', 'rum': 'ro', 'ron': 'ro', 'rus': 'ru', 'pol': 'pl', 'cze': 'cs', 'ces': 'cs',
    'slo': 'sk', 'slk': 'sk', 'hun': 'hu', 'gre': 'el', 'ell': 'el', 'tur': 'tr', 'swe': 'sv', 'nor': 'no',
    'nob': 'no', 'dan': 'da', 'fin': 'fi', 'est': 'et', 'lav': 'lv', 'lit': 'lt', 'bul': 'bg', 'hrv': 'hr',
    'srp': 'sr', 'scc': 'sr', 'slv': 'sl', 'ukr': 'uk', 'ara': 'ar', 'heb': 'he', 'hin': 'hi', 'tha': 'th',
    'vie': 'vi', 'ind': 'id', 'may': 'ms', 'msa': 'ms', 'chi': 'zh', 'zho': 'zh', 'jpn': 'ja', 'kor': 'ko',
    'ice': 'is', 'isl': 'is', 'cat': 'ca', 'baq': 'eu', 'eus': 'eu', 'glg': 'gl', 'fil': 'tl', 'per': 'fa',
    'fas': 'fa', 'mac': 'mk', 'mkd': 'mk', 'alb': 'sq', 'sqi': 'sq', 'bos': 'bs',
  };

  void _showFileText(String text, Object? duration) {
    final page = _page;
    if (page == null) return;
    _fileTextTimer?.cancel();
    final clean = text.replaceAll('\r', '').replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n').replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(RegExp(r'\{[^}]*\}'), '').replaceAll(r'\N', '\n').trim();
    page.showCues(clean.isEmpty ? const [] : [web.Text(clean)]);
    final ms = duration is num ? duration.toInt() : int.tryParse('$duration') ?? 0;
    if (ms > 0) _fileTextTimer = Timer(Duration(milliseconds: ms), _clearFileText);
  }

  void _applyFileSub() {
    final file = _fileTracks.where((t) => t.type == 'sub' && t.selected).firstOrNull;
    if (file == null) return;
    final other = _fileTracks.where((t) => t.type == 'sub' && t != file).firstOrNull;
    try {
      if (other != null) _player.setSelectTrack('TEXT', other.avIndex);
      _player.setSelectTrack('TEXT', file.avIndex);
      _subPending = false;
    } catch (e) {
      debugPrint('[avplay] select subtitle: $e');
      _subPending = true;
      _holdFileText();
      return;
    }
    _releaseFileText();
  }

  void _armedSwitch() {
    _subArmAt = null;
    debugPrint('[avplay] switching subtitle at ${_position.inMilliseconds} ms');
    _applyFileSub();
  }

  void _holdFileText() {
    _subHold = true;
    _clearFileText();
    _subHoldTimer?.cancel();
    _subHoldTimer = Timer(const Duration(seconds: 4), _releaseFileText);
  }

  void _releaseFileText() {
    _subHoldTimer?.cancel();
    _subHoldTimer = null;
    _subHold = false;
  }

  void _clearFileText() {
    _fileTextTimer?.cancel();
    _fileTextTimer = null;
    _page?.showCues(const []);
  }

  @override
  void selectTrack(String type, String? id) {
    if (type == 'audio') {
      final track = _fileTracks.where((t) => t.type == 'audio' && t.id == id).firstOrNull;
      if (track == null) return;
      _safe(() => _player.setSelectTrack('AUDIO', track.avIndex));
      for (final t in _fileTracks) {
        if (t.type == 'audio') t.selected = t == track;
      }
      _push();
      return;
    }
    if (type != 'sub') return;
    final file = _fileTracks.where((t) => t.type == 'sub' && t.id == id).firstOrNull;
    for (final t in _fileTracks) {
      if (t.type == 'sub') t.selected = t == file;
    }
    _fileSub = file != null;
    _clearFileText();
    if (file != null) {
      _safe(() => _player.setSilentSubtitle(false));
      if (_subArmAt == null) _applyFileSub();
    } else {
      _subArmAt = null;
      _safe(() => _player.setSilentSubtitle(true));
    }
    _wantedSub = null;
    for (final s in _subs) {
      s.selected = s.id == id;
    }
    _cues = _subs.where((s) => s.selected).firstOrNull?.cues ?? const [];
    _renderCues(force: true);
    _push();
  }

  @override
  void addSubtitle(Uri url,
      {required String format, required String title, String? language, List<String> fonts = const []}) {
    final generation = _generation;
    final key = url.toString();
    _wantedSub = key;
    unawaited(() async {
      try {
        final res = await http.get(url).timeout(const Duration(minutes: 5));
        if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', url);
        if (generation != _generation || _events.isClosed) return;
        final sub = _Sub(id: 'ext${++_subCount}', url: key, cues: parseVtt(utf8.decode(res.bodyBytes, allowMalformed: true)));
        _subs.add(sub);
        if (_wantedSub == key) {
          selectTrack('sub', sub.id);
        } else {
          _push();
        }
      } catch (e) {
        debugPrint('[avplay] subtitle $url: $e');
        if (generation == _generation && _wantedSub == key && !_events.isClosed) {
          _wantedSub = null;
          _osd.handle('toast', l10n.subtitlesLoadFailed);
        }
      }
    }());
  }

  void _renderCues({bool force = false}) {
    final page = _page;
    if (page == null || _fileSub) return;
    final now = _position;
    final active = [for (final c in _cues) if (c.start <= now && now < c.end) c.text];
    final key = active.join('\n');
    if (!force && key == _shownCue) return;
    _shownCue = key;
    page.showCues([for (final text in active) web.Text(text)]);
  }

  @override
  void osd(String command, Object? data) => _osd.handle(command, data);

  @override
  void setPaused(bool paused) {
    if (!_prepared) return;
    _safe(() => paused ? _player.pause() : _player.play());
    _paused = paused;
    _push();
  }

  @override
  void seek(Duration position) {
    if (!_prepared) return;
    final generation = _generation;
    _setBuffering(true);
    _position = position;
    _ended = false;
    _player.seekTo(
      position.inMilliseconds,
      (() {
        if (generation != _generation) return;
        _setBuffering(false);
      }).toJS,
      ((JSAny? _) {
        if (generation == _generation) _setBuffering(false);
      }).toJS,
    );
    if (_fileSub) _clearFileText();
    _renderCues(force: true);
  }

  @override
  bool get adjustsSpeed => false;

  @override
  void setSpeed(double speed) {}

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
    final visibility = _visibility;
    if (visibility != null) web.document.removeEventListener('visibilitychange', visibility);
    web.document.documentElement?.classList.remove('avplay');
    web.document.body?.classList.remove('avplay');
    allowSystemScreenSaver(true);
    final page = _page;
    _page = null;
    if (page != null) _remove(page);
    _osd.dispose();
    await _events.close();
  }

  void _reset() {
    if (_opened) {
      _safe(() => _player.stop());
      _safe(() => _player.close());
    }
    _opened = false;
    _prepared = false;
    _loaded = false;
    _paused = false;
    _buffering = false;
    _ended = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _subs.clear();
    _wantedSub = null;
    _cues = const [];
    _shownCue = '';
    _fileTracks.clear();
    _fileSub = false;
    _subPending = false;
    _subArmAt = null;
    _releaseFileText();
    _fileTextTimer?.cancel();
    _fileTextTimer = null;
    _page?.showCues(const []);
  }

  void _markLoaded() {
    if (_loaded || _events.isClosed) return;
    _loaded = true;
    _events.add(const PlayerLoaded());
    _push();
  }

  void _fail(String message) {
    debugPrint('[avplay] $message');
    if (!_events.isClosed) _events.add(PlayerLoadError(message));
  }

  void _setBuffering(bool buffering) {
    _buffering = buffering;
    _push();
  }

  static void _safe(void Function() f) {
    try {
      f();
    } catch (e) {
      debugPrint('[avplay] $e');
    }
  }

  void _push() {
    if (_events.isClosed) return;
    allowSystemScreenSaver(!(_prepared && !_paused && !_ended));
    _state.value = PlayerState(
      position: _position,
      duration: _duration,
      paused: _paused,
      buffering: _buffering,
      ended: _ended,
      tracks: [
        for (final t in _fileTracks) PlayerTrack(id: t.id, type: t.type, ffIndex: t.embyIndex, selected: t.selected),
        for (final s in _subs) PlayerTrack(id: s.id, type: 'sub', external: true, externalUrl: s.url, selected: s.selected),
      ],
    );
  }
}

final class _FileTrack {
  _FileTrack(this.id, this.type, this.avIndex, this.embyIndex);

  final String id;
  final String type;
  final int avIndex;
  final int embyIndex;
  bool selected = false;
}

final class _Sub {
  _Sub({required this.id, required this.url, required this.cues});

  final String id;
  final String url;
  final List<VttCue> cues;
  bool selected = false;
}
