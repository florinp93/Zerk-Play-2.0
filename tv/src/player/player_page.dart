import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/playback/media3/osd_model.dart';
import '../../../lib/playback/player_backend.dart';
import '../../../lib/playback/player_settings.dart';
import '../../../lib/playback/subtitle_style.dart';
import '../../../lib/ui/core/clock_format.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../dom.dart';
import '../icons.dart';
import '../keys.dart';
import '../nav.dart';
import '../pages/title_page.dart';
import '../widgets.dart';

abstract final class PlayerIc {
  static const pause = 0xf0056;
  static const forward = 0xf7a1;
  static const skipNext = 0xf0192;
  static const back = 0xf572;
  static const list = 0xf85e;
  static const quality = 0xf0fc;
  static const speed = 0xf01b5;
  static const aspect = 0xf581;
  static const formatSize = 0xf798;
  static const subtitlesOutlined = 0xf3fd;
  static const fastForward = 0xf734;
  static const liveTv = 0xf860;
}

const _autoHide = Duration(seconds: 5);

class PlayerPage extends Page {
  PlayerPage(this.model, this.l10n, {required web.HTMLElement video, required PlayerSettings settings, required this.actions})
      : _settings = settings,
        super(div('page player')) {
    root
      ..appendChild(video)
      ..appendChild(_cover)
      ..appendChild(_subs)
      ..appendChild(_spinner)
      ..appendChild(_osd)
      ..appendChild(_mini)
      ..appendChild(_pill)
      ..appendChild(_nextCard)
      ..appendChild(_loading)
      ..appendChild(_error);
    _osd.appendChild(div('osd-gradient'));
    _osd.appendChild(div('osd-top', [
      _topBack,
      div('osd-titles', [_osdLogo, _title, _subtitle]),
      _badge,
      div('osd-clock', [_clock, _endsAt]),
    ]));
    _osd.appendChild(div('osd-bottom', [_seekBar.root, _buttonRow]));
    _pill
      ..appendChild(_pillFill)
      ..appendChild(icon(PlayerIc.fastForward))
      ..appendChild(_pillLabel)
      ..appendChild(_pillTime);
    _mini.appendChild(_miniClock);
    _mini.appendChild(_miniBar.root);
    applySubtitleStyle(settings);
    model
      ..addListener(_onModel)
      ..onToast = (text, {image, name}) => actions.toast(text);
    model.state.addListener(_onState);
    _onModel();
  }

  final OsdModel model;
  final L10n l10n;
  final PageActions actions;
  PlayerSettings _settings;

  final _cover = div('player-cover')..hide(true);
  final _subText = div('player-sub-text');
  late final _subs = div('player-subs', [_subText]);
  final _spinner = div('player-spinner')..hide(true);
  final _osd = div('osd')..hide(true);
  final _title = el('div', cls: 'display osd-title');
  final _osdLogo = web.HTMLImageElement()..className = 'osd-logo';
  Uri? _osdLogoUrl;
  bool _osdLogoOk = false;

  void _syncLogo() {
    final logo = model.logo;
    if (logo == _osdLogoUrl) return;
    _osdLogoUrl = logo;
    _osdLogoOk = false;
    if (logo == null) {
      _osdLogo.removeAttribute('src');
      return;
    }
    _osdLogo
      ..onload = ((web.Event _) {
        _osdLogoOk = true;
        _osd.toggle('logo-on', state.paused);
      }).toJS
      ..onerror = ((web.Event _) => _osdLogoOk = false).toJS
      ..src = logo.toString();
  }
  final _subtitle = el('div', cls: 'osd-subtitle');
  final _badge = div('osd-badge')..hide(true);
  final _clock = el('div', cls: 'osd-time');
  final _endsAt = el('div', cls: 'osd-ends');
  late final _seekBar = _SeekBar(this);
  final _buttonRow = div('osd-buttons');
  final _mini = div('osd-mini')..hide(true);
  final _miniClock = el('div', cls: 'osd-time');
  late final _miniBar = _SeekBar(this, mini: true);
  final _pill = el('button', cls: 'skip-pill')..hide(true);
  final _pillFill = div('skip-fill');
  final _pillLabel = el('span', cls: 'skip-label');
  final _pillTime = el('span', cls: 'skip-time');
  final _nextCard = div('next-card')..hide(true);
  web.HTMLElement? _nextColor;
  web.HTMLElement? _nextEdge;
  web.HTMLElement? _nextLabel;
  bool _nextFit = false;
  late final _topBack = tvButton(PlayerIc.back, l10n.back)..classList.add('compact');
  late final _topZone = ElementsZone([_topBack], onActivate: (_) => model.send('back'));
  final _loading = div('player-loading');
  final _error = div('player-error')..hide(true);

  late final _seekZone = _SeekZone(this);
  ElementsZone? _buttonZone;
  String _buttonKey = '';
  ElementsZone? _errorZone;

  bool _visible = false;
  Timer? _hideTimer;
  Timer? _clockTimer;
  Timer? _miniTimer;
  DateTime _miniUntil = DateTime(0);
  String _lastPhase = '';

  Duration? _seekTarget;
  Timer? _seekCommit;
  bool _scrubActive = false;
  bool _scrubPaused = false;

  bool _introSkipped = false;
  bool _creditsDone = false;
  bool _nextCancelled = false;
  int _nextChoice = 0;
  bool _countdownStarted = false;
  Duration _countdownElapsed = Duration.zero;
  DateTime? _countdownTick;
  Timer? _countdownTimer;
  String _nextKey = '';
  String _loadingKey = '';

  PlayerState get state => model.state.value;

  @override
  bool get hasRail => false;

  @override
  List<Zone> get zones => switch (model.phase) {
        'error' => [?_errorZone],
        'playing' when _visible => [_topZone, _seekZone, ?_buttonZone],
        _ => const [],
      };

  @override
  void resumed() => _armHide();

  @override
  void dispose() {
    _hideTimer?.cancel();
    _clockTimer?.cancel();
    _miniTimer?.cancel();
    _seekCommit?.cancel();
    _countdownTimer?.cancel();
    model.removeListener(_onModel);
    model.state.removeListener(_onState);
  }

  void applySubtitleStyle(PlayerSettings settings) {
    _settings = settings;
    _subText.style.cssText = SubtitleStyle.webCueCss(settings);
    _placeSubs();
  }

  void showCues(List<web.Node> cues) {
    _subText.clear();
    for (final (i, cue) in cues.indexed) {
      if (i > 0) _subText.appendChild(el('br'));
      _subText.appendChild(cue);
    }
  }

  void _placeSubs() {
    final mini = !_visible && DateTime.now().isBefore(_miniUntil);
    final lift = _visible ? 0.27 : (mini ? 0.12 : 0.0);
    final bottom = math.max(SubtitleStyle.webBottomFraction(_settings), lift);
    _subs.style.bottom = '${(bottom * 100).toStringAsFixed(2)}%';
  }

  void _onModel() {
    if (model.phase == 'loading' && _lastPhase != 'loading') {
      _introSkipped = false;
      _nextCancelled = false;
      _creditsDone = false;
      _nextChoice = 0;
      _stopCountdown();
      _hide();
    }
    final entered = model.phase != _lastPhase;
    _lastPhase = model.phase;
    _renderLoading();
    _renderError();
    _title.textContent = model.title;
    _syncLogo();
    _subtitle
      ..textContent = model.subtitle
      ..hide(model.subtitle.isEmpty);
    _badge
      ..textContent = model.videoFormat ?? ''
      ..hide(model.videoFormat == null);
    final cover = model.cover;
    _cover.clear();
    _cover.hide(cover == null || model.phase != 'playing');
    if (cover != null) _cover.appendChild(img(cover));
    _seekBar.setMarks(model.chapters.map((c) => c.start).toList());
    _miniBar.setMarks(model.chapters.map((c) => c.start).toList());
    _buildButtons();
    if (entered && active) {
      current = null;
      if (model.phase == 'error') Nav.focusFirst(this);
    }
    _onState();
  }

  void _renderLoading() {
    final loading = model.phase == 'loading';
    _loading.hide(!loading);
    if (!loading) return;
    final key = '${model.title}|${model.subtitle}|${model.backdrop}|${model.logo}';
    if (key == _loadingKey) return;
    _loadingKey = key;
    _loading.clear();
    final backdrop = model.backdrop, logo = model.logo;
    late final web.HTMLElement titleText = el('div', cls: 'display player-loading-title', text: model.title);
    late final web.HTMLImageElement logoImage;
    if (logo != null) {
      logoImage = img(logo, cls: 'player-loading-logo', onError: () => logoImage.replaceWith(titleText));
    }
    _loading.appendChild(div('player-loading-backdrop', [if (backdrop != null) img(backdrop)]));
    _loading.appendChild(div('player-loading-scrim'));
    _loading.appendChild(div('player-loading-info', [
      logo != null ? logoImage : titleText,
      if (model.subtitle.isNotEmpty) el('div', cls: 'player-loading-sub', text: model.subtitle),
      div('player-loading-spinner spinner'),
    ]));
  }

  void _renderError() {
    final error = model.phase == 'error';
    _error.hide(!error);
    if (!error) {
      _errorZone = null;
      return;
    }
    final back = tvButton(PlayerIc.back, l10n.back, primary: true);
    _errorZone = ElementsZone([back], onActivate: (_) => model.send('back'));
    _error
      ..clear()
      ..appendChild(div('player-error-box', [
        icon(Ic.errorOutline, cls: 'player-error-icon'),
        el('div', cls: 'headline', text: model.title),
        el('p', cls: 'body', text: model.message ?? l10n.playbackFailed),
        supportLine(l10n),
        div('actions', [back]),
      ]));
  }

  void _buildButtons() {
    final s = state;
    final specs = <(String, int, String, void Function())>[
      ('play', s.paused ? Ic.play : PlayerIc.pause, s.paused ? l10n.play : l10n.pause, _playPause),
      ('back', Ic.replay, l10n.seekBack('${model.seekBack}'), () => _seekBy(-model.seekBack)),
      ('fwd', PlayerIc.forward, l10n.seekForward('${model.seekForward}'), () => _seekBy(model.seekForward)),
      if (model.audio.isNotEmpty) ('audio', Ic.graphicEq, l10n.audio, _chooseAudio),
      if (model.subs.isNotEmpty || model.subtitleSearch) ('subs', PlayerIc.subtitlesOutlined, l10n.subtitles, _chooseSubtitles),
      if (model.chapters.length > 1) ('chapters', PlayerIc.list, l10n.chapters, _chooseChapter),
      if (model.versions.length > 1)
        ('versions', model.versionsTitle != null ? PlayerIc.liveTv : PlayerIc.quality, model.versionsTitle ?? l10n.version,
            () => _choose(model.versionsTitle ?? l10n.version, model.versions, 'version')),
      if (model.setAspect != null) ('settings', Ic.tune, l10n.settings, _chooseSettings),
      if (model.next != null) ('next', PlayerIc.skipNext, l10n.nextEpisode, _playNext),
    ];
    final key = specs.map((e) => '${e.$1}:${e.$2}:${e.$3}').join('|');
    if (key == _buttonKey) return;
    _buttonKey = key;
    final old = _buttonZone;
    final oldId = old == null ? null : _buttonIds.elementAtOrNull(old.index);
    _buttonIds = [for (final e in specs) e.$1];
    final buttons = [
      for (final (i, (_, ic, label, _)) in specs.indexed)
        i < 3 ? (tvButton(ic, label, primary: i == 0)..classList.add('compact')) : tvButton(ic, label),
    ];
    _buttonRow
      ..clear()
      ..appendChild(div('osd-buttons-row', [...buttons.take(3), div('osd-spacer'), ...buttons.skip(3)]));
    final zone = _buttonZone = ElementsZone(buttons, onActivate: (i) => specs[i].$4());
    _topZone.downZone = _seekZone;
    _seekZone.upZone = _topZone;
    zone
      ..upZone = _seekZone
      ..index = oldId == null ? 0 : math.max(0, _buttonIds.indexOf(oldId))
      ..visited = true;
    _seekZone.downZone = zone;
    if (old != null && current == old) {
      current = zone;
      zone.focused = true;
      zone.render();
      focusQuietly(zone.focusTarget);
    }
  }

  List<String> _buttonIds = const [];

  void _onState() {
    final s = state;
    final playing = model.phase == 'playing';
    if (playing && model.skipIntro == 'auto' && _inIntro(s.position) && !_introSkipped) _skipIntro();
    if (playing && model.skipCredits == 'auto' && _inCredits(s) && !_creditsDone) {
      _creditsDone = true;
      model.next != null ? _playNext() : model.send('credits');
    }
    final nextUp = _nextVisible(s);
    if (nextUp && model.next!.autoplay && !_countdownStarted) _startCountdown();
    if (!nextUp && _countdownStarted) _stopCountdown();
    _spinner.hide(!(playing && s.buffering && !s.paused));
    _osd.toggle('logo-on', s.paused && _osdLogoOk);
    final position = _seekTarget ?? s.position;
    if (_visible) {
      _seekBar.update(position, s.duration, seeking: _seekTarget != null);
      _endsAt.textContent = _endsAtText(s) ?? '';
      final play = _buttonZone?.elements.firstOrNull;
      if (play != null && play.querySelector('.label')?.textContent != (s.paused ? l10n.play : l10n.pause)) _buildButtons();
    }
    final mini = !_visible && DateTime.now().isBefore(_miniUntil) && playing;
    _mini.hide(!mini);
    if (mini) {
      _miniBar.update(position, s.duration, seeking: _seekTarget != null);
      _miniClock.textContent = ClockFormat.time(l10n.localeName, DateTime.now());
    }
    _renderPill(s);
    _renderNext(s, nextUp);
    _placeSubs();
  }

  void _renderPill(PlayerState s) {
    final intro = _introVisible(s), credits = _creditsVisible(s);
    _pill.hide(!intro && !credits);
    if (!intro && !credits) return;
    final start = intro ? model.introStart! : model.creditsStart!;
    final end = intro ? model.introEnd! : s.duration;
    final span = (end - start).inMilliseconds;
    final played = span <= 0 ? 0.0 : ((s.position - start).inMilliseconds / span).clamp(0.0, 1.0);
    final left = end - s.position;
    _pillLabel.textContent = intro ? l10n.skipIntro : l10n.skipCredits;
    _pillTime.textContent = formatClock(left.isNegative ? Duration.zero : left);
    _pillFill.style.width = '${((1 - played) * 100).toStringAsFixed(2)}%';
    _pill.toggle('lit', !_visible);
  }

  void _renderNext(PlayerState s, bool shown) {
    _nextCard.hide(!shown);
    if (!shown) {
      _nextKey = '';
      return;
    }
    final next = model.next!;
    final fill = next.autoplay ? (_countdownElapsed.inMilliseconds / (next.countdown * 1000)).clamp(0.0, 1.0) : 1.0;
    final left = next.autoplay ? (next.countdown * (1 - fill)).ceil() : 0;
    final key = '${next.title}|${next.subtitle}|${next.image}|$_nextChoice|$_visible';
    if (key != _nextKey) {
      _nextKey = key;
      _nextFit = true;
      final image = next.image;
      final lit = _visible ? -1 : _nextChoice;
      _nextColor = image == null ? null : div('next-color', [img(image)]);
      _nextEdge = image == null ? null : div('next-edge');
      _nextLabel = el('div', cls: 'next-label');
      _nextCard
        ..clear()
        ..appendChild(div('next-art', [if (image != null) ...[img(image, cls: 'next-grey'), _nextColor!, _nextEdge!]])
          ..hide(image == null))
        ..appendChild(div('next-body', [
          _nextLabel!,
          el('div', cls: 'next-title', text: next.title),
          if (next.subtitle case final sub? when sub.isNotEmpty) el('div', cls: 'next-sub', text: sub),
          div('next-buttons', [
            el('button', cls: 'next-button primary${lit == 0 ? ' lit' : ''}', children: [icon(Ic.play), span('label', l10n.playNow)]),
            el('button', cls: 'next-button${lit == 1 ? ' lit' : ''}', children: [span('label', l10n.keepWatching)]),
          ]),
        ]));
    }
    if (_nextFit) {
      _nextFit = false;
      final buttons = _nextCard.querySelectorAll('.next-button');
      for (var i = 0; i < buttons.length; i++) {
        final button = buttons.item(i) as web.HTMLElement;
        if (button.scrollWidth > button.clientWidth && button.clientWidth > 0) {
          button.style.fontSize = '${(18 * button.clientWidth / button.scrollWidth).toStringAsFixed(1)}px';
        }
      }
    }
    _nextLabel?.textContent = next.autoplay && left > 0 ? l10n.upNextIn(left) : l10n.upNext;
    final pct = '${(fill * 100).toStringAsFixed(2)}%';
    _nextColor?.style.width = pct;
    _nextEdge
      ?..style.left = pct
      ..hide(fill <= 0 || fill >= 1);
  }

  @override
  bool handleKey(Key key) {
    final playing = model.phase == 'playing';
    switch (key) {
      case Key.playPause || Key.play || Key.pause:
        if (!playing) return true;
        if (key == Key.play && !state.paused || key == Key.pause && state.paused) return true;
        _playPause();
        _flashMini();
        return true;
      case Key.stop:
        model.send('back');
        return true;
      case Key.fastForward || Key.rewind:
        if (playing && !model.zap) _seekBy(key == Key.fastForward ? model.seekForward : -model.seekBack);
        return true;
      case Key.channelUp || Key.channelDown:
        if (model.zap) model.send('channel', key == Key.channelUp ? '+1' : '-1');
        return true;
      default:
    }
    if (key == Key.back) return false;
    if (!playing) return model.phase != 'error';
    if (_visible) {
      _armHide();
      return false;
    }
    final s = state;
    if (_nextVisible(s) && (key == Key.left || key == Key.right)) {
      final choice = key == Key.right ? 1 : 0;
      if (choice != _nextChoice) {
        UiSounds.play(UiSound.move);
        _nextChoice = choice;
        _renderNext(s, true);
      }
      return true;
    }
    switch (key) {
      case Key.left || Key.right:
        _seekBy(key == Key.right ? model.seekForward : -model.seekBack);
      case Key.enter:
        if (_introVisible(s)) {
          UiSounds.play(UiSound.select);
          _skipIntro();
        } else if (_creditsVisible(s)) {
          UiSounds.play(UiSound.select);
          _skipCredits();
        } else if (_nextVisible(s)) {
          _nextChoice == 0 ? _playNext() : _cancelNext();
        } else {
          _playPause();
          _flashMini();
        }
      case Key.up || Key.down when model.zap:
        model.send('channel', key == Key.up ? '+1' : '-1');
      case Key.up || Key.down:
        _show();
      default:
    }
    return true;
  }

  @override
  bool back() {
    if (model.phase != 'playing') {
      model.send('back');
    } else if (_scrubPaused) {
      _cancelScrub();
    } else if (_visible) {
      UiSounds.play(UiSound.back);
      _hide();
    } else if (_nextVisible(state)) {
      UiSounds.play(UiSound.back);
      _cancelNext();
    } else {
      model.send('back');
    }
    return true;
  }

  void _show() {
    if (model.phase != 'playing') return;
    if (!_visible) {
      _visible = true;
      _osd.hide(false);
      root.classList.add('osd-shown');
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tickClock());
      _tickClock();
      _buildButtons();
      current = null;
      final buttons = _buttonZone;
      if (buttons != null) {
        buttons.index = 0;
        Nav.focusZone(this, buttons);
      }
      _onState();
    }
    _armHide();
  }

  void _hide() {
    _hideTimer?.cancel();
    _clockTimer?.cancel();
    if (!_visible) return;
    _visible = false;
    _osd.hide(true);
    root.classList.remove('osd-shown');
    final c = current;
    if (c != null) {
      c.focused = false;
      c.render();
    }
    current = null;
    _nextKey = '';
    _onState();
  }

  void _armHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_autoHide, () {
      if (!active || state.paused || _scrubActive || model.phase != 'playing') return _armHide();
      _hide();
    });
  }

  void _tickClock() {
    _clock.textContent = ClockFormat.time(l10n.localeName, DateTime.now());
    _endsAt.textContent = _endsAtText(state) ?? '';
  }

  String? _endsAtText(PlayerState s) {
    if (s.duration <= Duration.zero || model.zap) return null;
    final left = s.duration - (_seekTarget ?? s.position);
    if (left.isNegative) return null;
    final end = DateTime.now().add(left * (1 / (model.speed > 0 ? model.speed : 1.0)));
    return l10n.endsAt(ClockFormat.time(l10n.localeName, end));
  }

  void _flashMini() {
    _miniUntil = DateTime.now().add(const Duration(seconds: 2));
    _miniTimer?.cancel();
    _miniTimer = Timer(const Duration(milliseconds: 2050), _onState);
    _onState();
  }

  void _playPause() {
    if (_scrubPaused) return _commitScrub();
    model.togglePause();
  }

  void _beginScrub() {
    if (_scrubActive) return;
    _scrubActive = true;
    if (model.pauseWhileScrubbing && !state.paused) {
      _scrubPaused = true;
      model.togglePause();
    }
  }

  void _endScrub() {
    _scrubActive = false;
    if (!_scrubPaused) return;
    _scrubPaused = false;
    model.togglePause();
  }

  void _cancelScrub() {
    _seekCommit?.cancel();
    _seekTarget = null;
    _endScrub();
    _onState();
  }

  void _seekBy(int seconds) {
    _beginScrub();
    final s = state;
    var target = (_seekTarget ?? s.position) + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (s.duration > Duration.zero && target > s.duration) target = s.duration - const Duration(seconds: 1);
    _seekTarget = target;
    if (!_visible) _flashMini();
    _onState();
    _seekCommit?.cancel();
    if (model.pauseWhileScrubbing) return;
    _seekCommit = Timer(const Duration(milliseconds: 450), _commitScrub);
  }

  void _commitScrub() {
    final t = _seekTarget;
    if (t == null) return;
    _seekCommit?.cancel();
    model.seekTo(t);
    _endScrub();
    Timer(const Duration(milliseconds: 700), () {
      if (_scrubActive) return;
      _seekTarget = null;
      _onState();
    });
  }

  bool _inIntro(Duration p) {
    final start = model.introStart, end = model.introEnd;
    return start != null && end != null && p >= start && p < end - const Duration(seconds: 1);
  }

  void _skipIntro() {
    final end = model.introEnd;
    if (end == null) return;
    _introSkipped = true;
    model.seekTo(end);
  }

  bool _introVisible(PlayerState s) =>
      model.skipIntro == 'button' && model.phase == 'playing' && _inIntro(s.position) && !_introSkipped;

  Duration? get _creditsStart => model.skipCredits == 'off' ? null : model.creditsStart;

  bool _inCredits(PlayerState s) {
    final start = _creditsStart;
    return start != null && s.duration > Duration.zero && s.position >= start && s.position < s.duration - const Duration(seconds: 2);
  }

  bool _creditsVisible(PlayerState s) =>
      model.skipCredits == 'button' && model.next == null && !_creditsDone && model.phase == 'playing' && _inCredits(s);

  void _skipCredits() {
    _creditsDone = true;
    model.send('credits');
  }

  bool _nextVisible(PlayerState s) {
    if (model.next == null || _nextCancelled || model.phase != 'playing' || s.duration <= Duration.zero) return false;
    if (_introVisible(s)) return false;
    final from = _creditsStart ?? s.duration - const Duration(seconds: 30);
    return s.position >= from;
  }

  void _startCountdown() {
    _countdownStarted = true;
    _nextChoice = 0;
    _countdownElapsed = Duration.zero;
    _countdownTick = DateTime.now();
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = DateTime.now();
      if (!state.paused) _countdownElapsed += now.difference(_countdownTick ?? now);
      _countdownTick = now;
      final next = model.next;
      if (next == null) return _stopCountdown();
      if (_countdownElapsed.inMilliseconds >= next.countdown * 1000) {
        _playNext();
        return;
      }
      _renderNext(state, _nextVisible(state));
    });
  }

  void _stopCountdown() {
    _countdownStarted = false;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countdownElapsed = Duration.zero;
  }

  void _playNext() {
    _stopCountdown();
    UiSounds.play(UiSound.select);
    model.send('next');
  }

  void _cancelNext() {
    _stopCountdown();
    _nextCancelled = true;
    model.send('next-cancel');
    _onState();
  }

  void _panel<T>(String title, List<PanelOption<T>> options, void Function(T value) chosen) {
    UiSounds.play(UiSound.select);
    actions.push(SidePanelPage<T>(title, options, (value) {
      UiSounds.play(UiSound.select);
      actions.pop();
      chosen(value);
    }));
  }

  void _choose(String title, List<OsdChoice> choices, String event) => _panel<String>(title, [
        for (final c in choices) PanelOption(value: c.id, title: c.label, subtitle: c.detail, selected: c.selected),
      ], (id) => model.send(event, id));

  void _chooseAudio() => _choose(l10n.audio, model.audio, 'audio');

  void _chooseSubtitles() => _panel<String>(l10n.subtitles, [
        if (model.subtitleSearch) PanelOption(value: 'search', title: l10n.searchSubtitles, iconCode: Ic.search),
        PanelOption(value: 'size', title: l10n.subtitleSize, subtitle: SubtitleStyle.percent(model.subtitleScale), iconCode: PlayerIc.formatSize),
        PanelOption(value: '-1', title: l10n.subtitleOff, selected: !model.subs.any((c) => c.selected)),
        for (final c in model.subs) PanelOption(value: c.id, title: c.label, subtitle: c.detail, selected: c.selected),
      ], (chosen) {
        if (chosen == 'search') return _searchSubtitles();
        if (chosen == 'size') return _chooseSubtitleSize();
        model.send('sub', chosen);
      });

  void _chooseSubtitleSize() {
    final current = model.subtitleScale;
    _panel<double>(l10n.subtitleSize, [
      for (final scale in SubtitleStyle.scales)
        PanelOption(value: scale, title: SubtitleStyle.percent(scale), selected: (scale - current).abs() < 0.001),
    ], (scale) {
      model.subtitleScale = scale;
      model.send('subscale', scale.toStringAsFixed(2));
    });
  }

  void _searchSubtitles() {
    _panel<String>(l10n.searchSubtitles, [
      for (final c in model.subtitleLanguages) PanelOption(value: c.id, title: c.label),
    ], (language) async {
      actions.toast(l10n.subtitleSearching);
      final found = await model.searchSubtitles(language);
      if (found.error != null || found.results.isEmpty) {
        actions.toast(found.error ?? l10n.subtitleSearchEmpty);
        return;
      }
      _panel<String>(l10n.searchSubtitles, [
        for (final c in found.results) PanelOption(value: c.id, title: c.label, subtitle: c.detail),
      ], (id) => model.send('subdownload', id));
    });
  }

  void _chooseChapter() {
    final chapters = model.chapters;
    final position = state.position;
    final at = chapters.lastIndexWhere((c) => c.start <= position + const Duration(milliseconds: 500));
    _panel<Duration>(l10n.chapters, [
      for (final (i, c) in chapters.indexed)
        PanelOption(value: c.start, title: c.title ?? l10n.chapterNumber('${i + 1}'), subtitle: formatClock(c.start), selected: i == at),
    ], model.seekTo);
  }

  void _chooseSettings() => _panel<String>(l10n.settings, [
        if (model.quality.isNotEmpty)
          PanelOption(value: 'quality', title: l10n.playerQuality, subtitle: model.qualityLabel, iconCode: PlayerIc.quality),
        PanelOption(value: 'aspect', title: l10n.aspectRatio, subtitle: _aspectLabel(model.aspect), iconCode: PlayerIc.aspect),
        if (model.setSpeed != null)
          PanelOption(value: 'speed', title: l10n.playbackSpeed, subtitle: _speedLabel(model.speed), iconCode: PlayerIc.speed),
        PanelOption(value: 'info', title: l10n.playbackInfo, subtitle: l10n.playbackInfoDetail, iconCode: Ic.info),
      ], (chosen) {
        switch (chosen) {
          case 'quality':
            _panel<String>(l10n.playerQuality, [
              for (final c in model.quality) PanelOption(value: c.id, title: c.label, subtitle: c.detail, selected: c.selected),
            ], (id) {
              if (!model.quality.any((c) => c.selected && c.id == id)) model.send('quality', id);
            });
          case 'aspect':
            _panel<String>(l10n.aspectRatio, [
              for (final (mode, detail) in [('fit', l10n.aspectOriginalDetail), ('zoom', l10n.aspectZoomDetail), ('fill', l10n.aspectStretchDetail)])
                PanelOption(value: mode, title: _aspectLabel(mode), subtitle: detail, selected: model.aspect == mode),
            ], (mode) {
              model.aspect = mode;
              model.setAspect?.call(mode);
            });
          case 'speed':
            _panel<double>(l10n.playbackSpeed, [
              for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) PanelOption(value: s, title: _speedLabel(s), selected: s == model.speed),
            ], (speed) {
              model.speed = speed;
              model.setSpeed?.call(speed);
            });
          case 'info':
            unawaited(_showInfo());
        }
      });

  Future<void> _showInfo() async {
    final s = await model.stats?.call() ?? const <String, Object?>{};
    int? whole(Object? v) => v is num ? v.toInt() : null;
    final width = whole(s['width']);
    _panel<String?>(l10n.playbackInfo, [
      for (final row in model.info) PanelOption(value: null, title: row.label, subtitle: row.detail),
      if (width != null && width > 0) PanelOption(value: null, title: l10n.infoStream, subtitle: '$width×${s['height']}'),
      if (s['dropped'] != null) PanelOption(value: null, title: l10n.infoDropped, subtitle: '${s['dropped']}'),
    ], (_) {});
  }

  String _aspectLabel(String mode) => switch (mode) {
        'zoom' => l10n.aspectZoom,
        'fill' => l10n.aspectStretch,
        _ => l10n.aspectOriginal,
      };

  static String _speedLabel(double speed) => '${speed == speed.roundToDouble() ? speed.toStringAsFixed(0) : '$speed'}x';
}

String formatClock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

class _SeekBar {
  _SeekBar(this.page, {this.mini = false}) {
    root.appendChild(div('seek-row', [_elapsed, _track, _remaining]));
    _track
      ..appendChild(_marks)
      ..appendChild(_fill)
      ..appendChild(_thumb);
  }

  final PlayerPage page;
  final bool mini;
  late final root = div('seek-bar${mini ? ' mini' : ''}');
  final _track = div('seek-track');
  final _fill = div('seek-fill');
  final _thumb = div('seek-thumb');
  final _marks = div('seek-marks');
  final _elapsed = el('span', cls: 'seek-time');
  final _remaining = el('span', cls: 'seek-time end');
  List<Duration> _markTimes = const [];
  Duration _duration = Duration.zero;

  void setMarks(List<Duration> marks) {
    if (marks.length == _markTimes.length && marks.indexed.every((e) => _markTimes[e.$1] == e.$2)) return;
    _markTimes = marks;
    _renderMarks();
  }

  void _renderMarks() {
    _marks.clear();
    if (_duration <= Duration.zero) return;
    for (final m in _markTimes) {
      if (m <= Duration.zero || m >= _duration) continue;
      _marks.appendChild(div('seek-mark')..style.left = '${(m.inMilliseconds / _duration.inMilliseconds * 100).toStringAsFixed(2)}%');
    }
  }

  void update(Duration position, Duration duration, {bool seeking = false}) {
    if (duration != _duration) {
      _duration = duration;
      _renderMarks();
    }
    final f = duration <= Duration.zero ? 0.0 : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final pct = '${(f * 100).toStringAsFixed(2)}%';
    _fill.style.width = pct;
    _thumb.style.left = pct;
    root.toggle('seeking', seeking);
    _elapsed.textContent = formatClock(position);
    final remaining = duration - position;
    _remaining.textContent = duration <= Duration.zero
        ? ''
        : page.model.timeRemaining
            ? '-${formatClock(remaining.isNegative ? Duration.zero : remaining)}'
            : formatClock(duration);
  }

  void setFocused(bool focused) => root.toggle('focused', focused);
}

class _SeekZone extends Zone {
  _SeekZone(this.page);

  final PlayerPage page;

  @override
  int get count => 1;

  @override
  double centerX(int i) => 960;

  @override
  bool step(Dir d) {
    if (d != Dir.left && d != Dir.right) return false;
    page._seekBy(d == Dir.right ? page.model.seekForward : -page.model.seekBack);
    return true;
  }

  @override
  void render() => page._seekBar.setFocused(focused);

  @override
  web.HTMLElement? get focusTarget => page._seekBar.root;

  @override
  void activate() => page._scrubPaused ? page._commitScrub() : page._playPause();
}
