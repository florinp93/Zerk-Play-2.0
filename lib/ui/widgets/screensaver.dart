import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/app_services.dart';
import '../../app/promo.dart';
import '../../app/screensaver_rules.dart';
import '../../core/emby/models/emby_item.dart';
import '../../core/host.dart';
import '../../data/screensaver_feed.dart';
import '../../l10n/l10n.dart';
import '../../playback/playback_session.dart';
import '../../playback/player_backend.dart';
import '../../playback/trailer/trailer_player.dart';
import '../core/artwork.dart';
import '../core/effects.dart';
import '../core/gamepad.dart';
import '../core/keep_awake.dart';
import '../core/playback_launcher.dart';
import '../theme/tokens.dart';
import 'backdrop.dart';
import 'net_image.dart';
import 'remote_setup_panel.dart' show QrView;
import 'wall_clock.dart';

class ScreensaverHost extends StatefulWidget {
  const ScreensaverHost({super.key, required this.child});

  final Widget child;

  static _ScreensaverHostState? _host;

  static void debugShow({bool promoPreview = false}) => _host?._debugShow(promoPreview);

  static void debugHide() => _host?._close(instant: true);

  @override
  State<ScreensaverHost> createState() => _ScreensaverHostState();
}

class _ScreensaverHostState extends State<ScreensaverHost> with WidgetsBindingObserver {
  late final AppServices _services = AppServicesScope.read(context);
  late final IdleWatch _watch = IdleWatch(allowed: _allowed);
  final _focus = FocusNode(debugLabel: 'screensaver');
  FocusNode? _previous;
  bool _shown = false;
  bool _visible = false;
  bool _closing = false;
  bool _promoPreview = false;
  LogicalKeyboardKey? _held;
  Timer? _finish;
  Offset _moved = Offset.zero;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  bool _wasAway = false;

  Duration get _fadeOut => Effects.reduced ? Duration.zero : const Duration(milliseconds: 260);

  @override
  void initState() {
    super.initState();
    ScreensaverHost._host = this;
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    Gamepad.intercept = _onPad;
    _services.addListener(_syncSettings);
    _watch.addListener(_onWatch);
    _focus.addListener(_keepFocus);
    _syncSettings();
    _syncAwake();
  }

  @override
  void dispose() {
    if (ScreensaverHost._host == this) ScreensaverHost._host = null;
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    if (Gamepad.intercept == _onPad) Gamepad.intercept = null;
    _services.removeListener(_syncSettings);
    _finish?.cancel();
    _watch.dispose();
    _focus.dispose();
    unawaited(KeepAwake.set(false));
    super.dispose();
  }

  bool _allowed() {
    if (!_services.isSignedIn || !_services.settings.onboarded) return false;
    final session = playbackActive ? PlaybackSession.active : null;
    final state = session?.playerState.value;
    return screensaverAllowed(
      overPlayer: Host.isAndroid,
      playerOpen: playbackActive,
      audio: session?.lastItem?.isAudio ?? false,
      paused: state != null && state.paused && !state.buffering,
      trailer: TrailerPlayer.playing,
    );
  }

  void _syncSettings() => _watch.delay = screensaverDelay(_services.settings.screensaverMinutes);

  void _syncAwake() => unawaited(KeepAwake.set(_watch.holdAwake && _lifecycle == AppLifecycleState.resumed));

  void _onWatch() {
    _syncAwake();
    if (_watch.active && !_shown) {
      _open();
    } else if (!_watch.active && _shown && !_closing) {
      _close();
    }
  }

  void _open() {
    if (!mounted) return;
    _finish?.cancel();
    final current = FocusManager.instance.primaryFocus;
    if (current != _focus) _previous = current;
    _moved = Offset.zero;
    setState(() {
      _shown = true;
      _closing = false;
      _visible = Effects.reduced;
    });
    debugPrint('[screensaver] on');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_shown || _closing) return;
      _focus.requestFocus();
      if (!_visible) setState(() => _visible = true);
    });
  }

  void _close({bool instant = false, LogicalKeyboardKey? held}) {
    if (!_shown) return;
    if (_watch.active) _watch.input();
    if (_closing && !instant) return;
    _closing = true;
    _held = held;
    _finish?.cancel();
    if (instant) {
      _done();
      return;
    }
    setState(() => _visible = false);
    final wait = _fadeOut + (held == null ? Duration.zero : const Duration(milliseconds: 400));
    _finish = Timer(wait < const Duration(milliseconds: 120) ? const Duration(milliseconds: 120) : wait, _done);
  }

  void _done() {
    _finish?.cancel();
    _finish = null;
    if (!_shown) return;
    final previous = _previous;
    _previous = null;
    _held = null;
    debugPrint('[screensaver] off');
    if (mounted) {
      setState(() {
        _shown = false;
        _closing = false;
        _visible = false;
        _promoPreview = false;
      });
    }
    if (previous != null && previous.context != null && previous.canRequestFocus) previous.requestFocus();
  }

  void _keepFocus() {
    if (_focus.hasFocus || !_shown || _closing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _shown && !_closing && !_focus.hasFocus) _focus.requestFocus();
    });
  }

  bool _onAnyKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (_shown) {
      if (!_closing) _close(held: event.logicalKey);
      return false;
    }
    _watch.input();
    return false;
  }

  KeyEventResult _onScreenKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && !_closing) _close(held: event.logicalKey);
    if (event is KeyUpEvent && _closing && event.logicalKey == _held) _done();
    return KeyEventResult.handled;
  }

  bool _onPad(PadButton button) {
    if (_shown) {
      if (!_closing) _close();
      return true;
    }
    _watch.input();
    return false;
  }

  void _onPointer(PointerEvent e) {
    if (_shown) return;
    if (e is PointerHoverEvent && e.delta.distanceSquared <= 4) return;
    _watch.input();
  }

  void _onScreenPointer(PointerEvent e) {
    if (_closing) return;
    if (e is PointerHoverEvent) {
      _moved += e.delta;
      if (_moved.distance < 24) return;
    }
    _close();
  }

  void _debugShow(bool promoPreview) {
    _promoPreview = promoPreview;
    _watch.show();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _wasAway = true;
    if (state == AppLifecycleState.resumed && _wasAway) {
      _wasAway = false;
      if (Host.isAndroid) _close(instant: true);
      _watch.input();
    }
    _syncAwake();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointer,
      onPointerHover: _onPointer,
      onPointerSignal: _onPointer,
      child: Stack(textDirection: TextDirection.ltr, children: [
        TickerMode(enabled: !_shown || _closing, child: widget.child),
        if (_shown)
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onScreenPointer,
              onPointerHover: _onScreenPointer,
              onPointerSignal: _onScreenPointer,
              child: MouseRegion(
                cursor: SystemMouseCursors.none,
                child: Focus(
                  focusNode: _focus,
                  onKeyEvent: _onScreenKey,
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: _visible
                        ? (Effects.reduced ? Duration.zero : const Duration(milliseconds: 900))
                        : _fadeOut,
                    curve: Curves.easeOut,
                    child: Material(
                      type: MaterialType.transparency,
                      child: _ScreensaverView(services: _services, promoPreview: _promoPreview),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _ScreensaverView extends StatefulWidget {
  const _ScreensaverView({required this.services, required this.promoPreview});

  final AppServices services;
  final bool promoPreview;

  @override
  State<_ScreensaverView> createState() => _ScreensaverViewState();
}

class _ScreensaverViewState extends State<_ScreensaverView> {
  late final ScreensaverFeed _feed;
  EmbyItem? _item;
  Timer? _timer;
  int _slide = 0;
  bool _disposed = false;

  static const _shifts = [Offset.zero, Offset(-14, 8), Offset(12, -10), Offset(-8, -12), Offset(10, 10)];

  Duration get _interval => Effects.reduced ? const Duration(seconds: 30) : const Duration(seconds: 20);

  AppServices get _services => widget.services;

  @override
  void initState() {
    super.initState();
    final catalog = _services.catalog;
    _feed = ScreensaverFeed(
      (limit) async => (await catalog.query(
        types: const ['Movie', 'Series'],
        sortBy: 'Random',
        limit: limit,
        imageTypes: 'Backdrop',
      ))
          .items,
      usable: (item) => catalog.backdrop(item) != null,
      batch: Effects.reduced ? 12 : 24,
    );
    unawaited(_advance());
    _timer = Timer.periodic(_interval, (_) => unawaited(_advance()));
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _advance() async {
    final item = await _feed.next();
    if (_disposed || !mounted || item == null) return;
    setState(() {
      _item = item;
      _slide++;
    });
    _prefetch(_feed.upcoming);
  }

  void _prefetch(EmbyItem? item) {
    if (item == null || item.id == _item?.id) return;
    final url = _services.catalog.backdrop(item, width: _backdropWidth);
    if (url != null) unawaited(precacheImage(NetImageProvider(url, decodeWidth: 32), context, onError: (_, _) {}));
    final logo = _services.catalog.logo(item);
    if (logo != null && !Effects.reduced) {
      unawaited(precacheImage(NetImageProvider(logo, decodeWidth: 32), context, onError: (_, _) {}));
    }
  }

  int get _backdropWidth => Effects.reduced ? 1280 : 1920;

  @override
  Widget build(BuildContext context) {
    final reduced = Effects.reduced;
    final item = _item;
    final catalog = _services.catalog;
    final showPromo = widget.promoPreview ||
        (_services.promoRole == PromoRole.owner &&
            _services.promoAllows(PromoSrc.screensaver) &&
            _services.promo.budget.showsQuietly(PromoSrc.screensaver));
    final session = playbackActive ? PlaybackSession.active : null;
    return ColoredBox(
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        Backdrop(
          url: item == null ? null : catalog.backdrop(item, width: _backdropWidth),
          drift: true,
          dim: 0.12,
          fade: const Duration(milliseconds: 1600),
        ),
        TweenAnimationBuilder<Offset>(
          tween: Tween(end: _shifts[_slide % _shifts.length]),
          duration: reduced ? Duration.zero : const Duration(seconds: 3),
          curve: Curves.easeInOut,
          builder: (context, shift, child) => Transform.translate(offset: shift, child: child),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(80, 64, 80, 64),
            child: Stack(children: [
              const Align(alignment: Alignment.topRight, child: _Clock()),
              if (session != null && session.lastItem != null)
                Align(alignment: Alignment.topLeft, child: _NowPlaying(services: _services, session: session)),
              Align(
                alignment: Alignment.bottomLeft,
                child: AnimatedSwitcher(
                  duration: reduced ? Duration.zero : const Duration(milliseconds: 900),
                  child: item == null
                      ? const SizedBox.shrink()
                      : _Title(key: ValueKey(item.id), item: item, logo: catalog.logo(item)),
                ),
              ),
              if (showPromo)
                Align(alignment: Alignment.bottomRight, child: _PromoBanner(services: _services, preview: widget.promoPreview)),
            ]),
          ),
        ),
      ]),
    );
  }
}

const _shadow = [Shadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 2))];

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.l10n.localeName;
    return Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
      const WallClock(shadow: true, size: 76),
      const SizedBox(height: 4),
      Text(
        DateFormat.MMMMEEEEd(locale).format(DateTime.now()),
        style: Zt.meta.copyWith(fontSize: 24, color: Colors.white.withValues(alpha: 0.85), shadows: _shadow),
      ),
    ]);
  }
}

class _Title extends StatelessWidget {
  const _Title({super.key, required this.item, required this.logo});

  final EmbyItem item;
  final Uri? logo;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      item.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Zt.headline.copyWith(fontSize: 46, shadows: _shadow),
    );
    final year = item.productionYear;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (logo != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 150),
            child: NetImage(
              url: logo,
              width: 460,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
              fallback: title,
            ),
          )
        else
          title,
        if (year != null) ...[
          const SizedBox(height: 10),
          Text('$year', style: Zt.meta.copyWith(color: Colors.white.withValues(alpha: 0.8), shadows: _shadow)),
        ],
      ]),
    );
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.services, required this.session});

  final AppServices services;
  final PlaybackSession session;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final item = session.lastItem!;
    final art = item.isAudio
        ? services.catalog.albumCover(item, width: 220)
        : services.catalog.landscape(item, width: 260);
    final subtitle = item.isAudio
        ? [item.albumArtist, item.album].whereType<String>().join('  ·  ')
        : item.isEpisode
            ? [
                item.seriesName,
                if (item.parentIndexNumber != null && item.indexNumber != null)
                  'S${item.parentIndexNumber} E${item.indexNumber}',
              ].whereType<String>().join('  ·  ')
            : '';
    return ValueListenableBuilder<PlayerState>(
      valueListenable: session.playerState,
      builder: (context, state, _) {
        final total = state.duration.inMilliseconds;
        final progress = total <= 0 ? 0.0 : (state.position.inMilliseconds / total).clamp(0.0, 1.0);
        return Container(
          width: 520,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(Zs.radiusLarge),
          ),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Zs.radius),
              child: SizedBox(
                width: item.isAudio ? 96 : 150,
                height: 96,
                child: NetImage(
                  url: art,
                  width: item.isAudio ? 96 : 150,
                  fallback: const ColoredBox(color: Zc.surfaceHigh),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Icon(state.paused ? Icons.pause_rounded : Icons.graphic_eq_rounded, size: 20, color: Zc.accentSoft),
                  const SizedBox(width: 6),
                  Text(state.paused ? l10n.screensaverPaused : l10n.screensaverNowPlaying,
                      style: Zt.caption.copyWith(color: Zc.accentSoft)),
                ]),
                const SizedBox(height: 4),
                Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.label.copyWith(fontSize: 22)),
                if (subtitle.isNotEmpty)
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.caption.copyWith(color: Zc.textMuted)),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    color: Zc.accent,
                    backgroundColor: Colors.white24,
                  ),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

class _PromoBanner extends StatefulWidget {
  const _PromoBanner({required this.services, required this.preview});

  final AppServices services;
  final bool preview;

  @override
  State<_PromoBanner> createState() => _PromoBannerState();
}

class _PromoBannerState extends State<_PromoBanner> {
  PairSession? _session;
  Timer? _poll;
  bool _busy = false;

  Promo get _promo => widget.services.promo;

  @override
  void initState() {
    super.initState();
    if (widget.preview) {
      _session = const PairSession(pair: 'K7M2QX', url: 'https://zerk.digital/pair/K7M2QX', expires: null, src: PromoSrc.screensaver);
    } else {
      unawaited(_start());
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _start({bool fresh = false}) async {
    final services = widget.services;
    try {
      final session = services.janus.session;
      final pair = await _promo.startPair(
        src: PromoSrc.screensaver,
        serverUrl: '${session.serverUrl}',
        serverName: await services.serverName(),
        serverType: session.kind.name,
        fresh: fresh,
      );
      if (!mounted) return;
      setState(() => _session = pair);
      _poll ??= Timer.periodic(const Duration(seconds: 15), (_) => unawaited(_check()));
    } catch (e) {
      debugPrint('[screensaver] pair: $e');
    }
  }

  Future<void> _check() async {
    final session = _session;
    if (session == null || _busy || !mounted) return;
    _busy = true;
    try {
      switch (await _promo.pairStatus(session)) {
        case PairExpired():
          if (mounted) setState(() => _session = null);
          await _start(fresh: true);
        case PairLinked(:final code):
          _poll?.cancel();
          _poll = null;
          await widget.services.linkFromPair(code);
          widget.services.finishPairing();
        case PairPending() || PairFailed():
          break;
      }
    } catch (e) {
      debugPrint('[screensaver] pair status: $e');
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Container(
      width: 470,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(Zs.radiusLarge),
      ),
      child: Row(children: [
        Container(
          width: 112,
          height: 112,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Zs.radius)),
          child: QrView(data: session.url),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(l10n.promoShareTitle, maxLines: 2, style: Zt.label.copyWith(fontSize: 18)),
            const SizedBox(height: 4),
            Text(l10n.screensaverPromo, maxLines: 2, style: Zt.caption.copyWith(fontSize: 16, color: Zc.textMuted)),
            const SizedBox(height: 6),
            Text(session.pair, style: Zt.label.copyWith(fontSize: 22, letterSpacing: 4)),
            Text(l10n.promoOrGoTo(_promo.pairSite), style: Zt.caption.copyWith(fontSize: 15)),
          ]),
        ),
      ]),
    );
  }
}
