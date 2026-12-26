import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_services.dart';
import '../../app/hub_link.dart';
import '../../app/promo.dart';
import '../../l10n/l10n.dart';
import '../core/effects.dart';
import '../core/input_mode.dart';
import '../core/navigation.dart';
import '../core/ui_sounds.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import '../widgets/common.dart';
import '../widgets/media_row.dart';
import '../widgets/remote_setup_panel.dart' show QrView;

void openPromo(BuildContext context, PromoSrc src) =>
    Navigator.of(context).push(tvRoute(PromoPage(src: src), name: 'promo:${src.id}'));

Duration get _motion => Effects.reduced ? Duration.zero : Zm.fast;

enum _Feature { together, profiles, myList }

enum _Phase { starting, waiting, linking, linked, expired, failed }

class PromoPage extends StatefulWidget {
  const PromoPage({super.key, required this.src, this.embedded = false});

  final PromoSrc src;
  final bool embedded;

  @override
  State<PromoPage> createState() => _PromoPageState();
}

class _PromoPageState extends State<PromoPage> {
  _Phase _phase = _Phase.starting;
  PairSession? _session;
  String? _error;
  Timer? _poll;
  bool _visible = false;
  bool _polling = false;
  bool _starting = false;
  late final AppServices _services = AppServicesScope.read(context);

  bool get _owner => _services.promoRole == PromoRole.owner;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    _sync();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _sync() {
    if (HubLink.linked) {
      _poll?.cancel();
      _poll = null;
      if (_phase != _Phase.linking) _phase = _Phase.linked;
      return;
    }
    if (!_visible || !_owner) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    if (_session == null) {
      if (_phase == _Phase.starting && !_starting) unawaited(_start());
      return;
    }
    _poll ??= Timer.periodic(const Duration(seconds: 5), (_) => _check());
  }

  Future<void> _start({bool fresh = false}) async {
    if (_starting) return;
    _starting = true;
    if (_phase != _Phase.starting) {
      setState(() {
        _phase = _Phase.starting;
        _error = null;
      });
    }
    try {
      final session = _services.janus.session;
      final name = await _services.serverName();
      final pair = await _services.promo.startPair(
        src: widget.src,
        serverUrl: '${session.serverUrl}',
        serverName: name,
        serverType: session.kind.name,
        fresh: fresh,
      );
      if (!mounted) return;
      setState(() {
        _session = pair;
        _phase = _Phase.waiting;
      });
      _sync();
    } catch (e) {
      debugPrint('[promo] pair: $e');
      if (mounted) setState(() => _phase = _Phase.failed);
    } finally {
      _starting = false;
    }
  }

  Future<void> _check() async {
    final session = _session;
    if (session == null || _polling || !mounted) return;
    _polling = true;
    try {
      final status = await _services.promo.pairStatus(session);
      if (!mounted || session != _session) return;
      switch (status) {
        case PairPending():
          if (_phase != _Phase.waiting) setState(() => _phase = _Phase.waiting);
        case PairExpired():
          _poll?.cancel();
          _poll = null;
          setState(() {
            _session = null;
            _phase = _Phase.expired;
          });
        case PairFailed(:final reason):
          debugPrint('[promo] pair status: $reason');
        case PairLinked(:final code):
          _poll?.cancel();
          _poll = null;
          setState(() => _phase = _Phase.linking);
          await _link(code);
      }
    } finally {
      _polling = false;
    }
  }

  Future<void> _link(String code) async {
    try {
      await _services.linkFromPair(code);
      UiSounds.play(UiSound.select);
      if (mounted) setState(() => _phase = _Phase.linked);
    } catch (e) {
      UiSounds.play(UiSound.error);
      if (mounted) {
        setState(() {
          _session = null;
          _phase = _Phase.failed;
          _error = e is HubLinkException ? e.message : null;
        });
      }
    }
  }

  void _newCode() {
    _poll?.cancel();
    _poll = null;
    _session = null;
    unawaited(_start(fresh: true));
  }

  void _finish() {
    _services.finishPairing();
    if (!widget.embedded && Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  _Feature get _first => switch (widget.src) {
        PromoSrc.lockedProfiles => _Feature.profiles,
        PromoSrc.lockedMyList => _Feature.myList,
        _ => _Feature.together,
      };

  String _title(L10n l10n) => switch (widget.src) {
        PromoSrc.lockedTogether => l10n.watchTogether,
        PromoSrc.lockedProfiles => l10n.promoProfilesTitle,
        PromoSrc.lockedMyList => l10n.myList,
        _ => l10n.promoShareTitle,
      };

  @override
  Widget build(BuildContext context) {
    final services = AppServicesScope.of(context);
    final l10n = context.l10n;
    final linked = HubLink.linked || _phase == _Phase.linked;
    final role = services.promoRole;
    final features = [_first, ..._Feature.values.where((f) => f != _first)];
    return Padding(
      padding: EdgeInsets.only(left: widget.embedded ? contentLeft : 120, top: Phone.top(90), right: Phone.right()),
      child: FocusZone(
        debugLabel: 'promo',
        autofocus: !widget.embedded,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 120),
          child: linked
              ? _success(l10n)
              : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_title(l10n), style: Zt.headline),
                      const SizedBox(height: 18),
                      Text(role == PromoRole.owner ? l10n.promoOwnerIntro : l10n.promoViewerBody,
                          style: Zt.body.copyWith(color: Zc.text)),
                      const SizedBox(height: 28),
                      for (final f in features) _FeatureBlock(feature: f),
                      if (role == PromoRole.owner) ...[
                        const SizedBox(height: 10),
                        Text(l10n.promoExtras, style: Zt.body),
                        const SizedBox(height: 24),
                        _pricing(l10n, services.promo),
                      ],
                      if (!widget.embedded) ...[
                        const SizedBox(height: 30),
                        TvButton(label: l10n.promoClose, icon: Icons.close_rounded, onSelect: _finish),
                      ],
                    ]),
                  ),
                  if (role == PromoRole.owner) ...[
                    const SizedBox(width: 60),
                    _pairPanel(l10n, services.promo),
                  ],
                ]),
        ),
      ),
    );
  }

  Widget _pricing(L10n l10n, Promo promo) {
    final offer = promo.offer;
    final plan = switch (offer?.plan) {
      'yearly' => l10n.promoPlanYearly,
      'monthly' => l10n.promoPlanMonthly,
      'lifetime' => l10n.promoPlanLifetime,
      _ => null,
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (promo.config.trialDays > 0)
        Text(l10n.promoTrial(promo.config.trialDays), style: Zt.label.copyWith(fontSize: 24, color: Zc.accentSoft)),
      if (offer != null) ...[
        const SizedBox(height: 8),
        Text(
          [
            plan == null ? l10n.promoOfferAny(offer.percent, offer.until) : l10n.promoOffer(offer.percent, plan, offer.until),
            if (offer.code != null) l10n.promoOfferCode(offer.code!),
          ].join(' · '),
          style: Zt.body.copyWith(color: Zc.request),
        ),
      ],
    ]);
  }

  Widget _pairPanel(L10n l10n, Promo promo) {
    final session = _session;
    final (status, color) = switch (_phase) {
      _Phase.starting => (l10n.promoPreparing, Zc.textFaint),
      _Phase.waiting => (l10n.promoWaiting, Zc.textFaint),
      _Phase.linking => (l10n.promoLinking, Zc.accentSoft),
      _Phase.linked => (l10n.promoLinkedTitle, Zc.success),
      _Phase.expired => (l10n.promoExpired, Zc.textMuted),
      _Phase.failed => (_error ?? l10n.promoUnreachable(promo.pairSite.split('/').first), Zc.danger),
    };
    final showCode = session != null && (_phase == _Phase.waiting || _phase == _Phase.linking);
    return SizedBox(
      width: 340,
      child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Container(
          width: 300,
          height: 300,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: showCode ? Colors.white : Zc.surface,
            borderRadius: BorderRadius.circular(Zs.radiusLarge),
          ),
          child: showCode
              ? QrView(data: session.url)
              : Center(
                  child: _phase == _Phase.starting
                      ? CircularProgressIndicator(color: Zc.accent)
                      : const Icon(Icons.qr_code_2_rounded, size: 120, color: Zc.textFaint),
                ),
        ),
        const SizedBox(height: 22),
        if (showCode) ...[
          Text(session.pair, style: Zt.display.copyWith(fontSize: 58, letterSpacing: 10)),
          const SizedBox(height: 6),
          Text(l10n.promoOrGoTo(promo.pairSite), style: Zt.body, textAlign: TextAlign.center),
          const SizedBox(height: 18),
        ],
        AnimatedSwitcher(
          duration: _motion,
          child: Text(status, key: ValueKey(status), style: Zt.body.copyWith(color: color), textAlign: TextAlign.center),
        ),
        if (_phase == _Phase.expired || _phase == _Phase.failed) ...[
          const SizedBox(height: 20),
          TvButton(label: l10n.promoNewCode, icon: Icons.refresh_rounded, primary: true, onSelect: _newCode),
        ],
      ]),
    );
  }

  Widget _success(L10n l10n) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.check_circle_rounded, size: 56, color: Zc.success),
          const SizedBox(width: 20),
          Text(l10n.promoLinkedTitle, style: Zt.headline),
        ]),
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Text(l10n.promoLinkedBody, style: Zt.body),
        ),
        const SizedBox(height: 36),
        TvButton(label: l10n.promoContinue, icon: Icons.arrow_forward_rounded, primary: true, autofocus: true, onSelect: _finish),
      ]);
}

class _FeatureBlock extends StatelessWidget {
  const _FeatureBlock({required this.feature});

  final _Feature feature;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (icon, title, body) = switch (feature) {
      _Feature.together => (Icons.groups_rounded, l10n.watchTogether, l10n.promoTogetherBody),
      _Feature.profiles => (Icons.account_circle_rounded, l10n.promoProfilesTitle, l10n.promoProfilesBody),
      _Feature.myList => (Icons.bookmarks_rounded, l10n.myList, l10n.promoMyListBody),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TvFocusable(
        builder: (context, focused) => AnimatedContainer(
          duration: _motion,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
          decoration: BoxDecoration(
            color: focused ? Colors.white : Zc.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 34, color: focused ? Zc.background : Zc.accentSoft),
            const SizedBox(width: 20),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Zt.label.copyWith(fontSize: 23, color: focused ? Zc.background : Zc.text)),
                const SizedBox(height: 6),
                Text(body, style: Zt.body.copyWith(fontSize: 20, color: focused ? Colors.black87 : Zc.textMuted)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class PromoSettingsCard extends StatelessWidget {
  const PromoSettingsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TvFocusable(
        onSelect: () => openPromo(context, PromoSrc.settingsCard),
        builder: (context, focused) => AnimatedContainer(
          duration: _motion,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
          decoration: BoxDecoration(
            color: focused ? Colors.white : Zc.accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: focused ? Colors.white : Zc.accent.withValues(alpha: 0.5)),
          ),
          child: Row(children: [
            Icon(Icons.family_restroom_rounded, size: 34, color: focused ? Zc.background : Zc.accentSoft),
            const SizedBox(width: 22),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l10n.promoShareTitle, style: Zt.label.copyWith(fontSize: 23, color: focused ? Zc.background : Zc.text)),
                const SizedBox(height: 6),
                Text(l10n.promoSettingsBody,
                    style: Zt.caption.copyWith(color: focused ? Colors.black54 : Zc.textMuted)),
              ]),
            ),
            const SizedBox(width: 24),
            Icon(Icons.chevron_right_rounded, size: 32, color: focused ? Zc.background : Zc.textMuted),
          ]),
        ),
      ),
    );
  }
}

class PromoHomeCard extends StatelessWidget {
  const PromoHomeCard({super.key, required this.onDone});

  final VoidCallback onDone;

  void _leave() {
    if (!ZoneNavigator.move(TraversalDirection.up)) ZoneNavigator.move(TraversalDirection.down);
    onDone();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final promo = AppServicesScope.read(context).promo;
    final text = Row(children: [
      Icon(Icons.family_restroom_rounded, size: 48, color: Zc.accentSoft),
      SizedBox(width: Phone.portrait ? 20 : 28),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l10n.promoShareTitle, style: Zt.title.copyWith(fontSize: 26)),
          const SizedBox(height: 6),
          Text(l10n.promoHomeBody, style: Zt.body.copyWith(fontSize: 20)),
        ]),
      ),
    ]);
    final buttons = [
      TvButton(
        label: l10n.promoShowMe,
        primary: true,
        onSelect: () {
          openPromo(context, PromoSrc.homeCard);
          _leave();
        },
      ),
      TvButton(
        label: l10n.promoNotNow,
        onSelect: () {
          promo.notNow(PromoSrc.homeCard);
          _leave();
        },
      ),
      TvButton(
        label: l10n.promoNeverAgain,
        onSelect: () {
          promo.neverAgain(PromoSrc.homeCard);
          _leave();
        },
      ),
    ];
    return Padding(
      padding: EdgeInsets.only(left: contentLeft, right: Phone.right(), bottom: Zs.rowGap),
      child: FocusZone(
        debugLabel: 'promo-home',
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: Phone.portrait ? 24 : 34, vertical: 28),
          decoration: BoxDecoration(
            color: Zc.surface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(Zs.radiusLarge),
            border: Border.all(color: Zc.outline),
          ),
          child: Phone.portrait
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  text,
                  for (final b in buttons) Padding(padding: const EdgeInsets.only(top: 14), child: b),
                ])
              : Row(children: [
                  Expanded(child: text),
                  const SizedBox(width: 28),
                  for (final (i, b) in buttons.indexed) Padding(padding: EdgeInsets.only(left: i == 0 ? 0 : 14), child: b),
                ]),
        ),
      ),
    );
  }
}

void showPromoMoment(BuildContext context, String text, {required VoidCallback onShow, required VoidCallback onIgnored}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  var closed = false;
  void close(bool show) {
    if (closed) return;
    closed = true;
    entry.remove();
    show ? onShow() : onIgnored();
  }
  entry = OverlayEntry(builder: (_) => _MomentToast(text: text, onClose: close));
  overlay.insert(entry);
}

class _MomentToast extends StatefulWidget {
  const _MomentToast({required this.text, required this.onClose});

  final String text;
  final void Function(bool show) onClose;

  @override
  State<_MomentToast> createState() => _MomentToastState();
}

class _MomentToastState extends State<_MomentToast> {
  final _button = FocusNode(debugLabel: 'promo-moment');
  FocusNode? _previous;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 10), () => _close(false));
    if (!InputMode.isPointer) {
      _previous = FocusManager.instance.primaryFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _button.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _button.dispose();
    super.dispose();
  }

  void _close(bool show) {
    _timer?.cancel();
    final previous = _previous;
    if (_button.hasFocus && previous != null && previous.context != null && previous.canRequestFocus) {
      previous.requestFocus();
    }
    widget.onClose(show);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final away = {
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    };
    if (!away.contains(event.logicalKey)) return KeyEventResult.ignored;
    _close(false);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 60,
      left: 0,
      right: 0,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Effects.reduced ? Duration.zero : Zm.normal,
          builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, -16 * (1 - t)), child: child)),
          child: BackHandler(
            onBack: () {
              _close(false);
              return true;
            },
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _onKey,
              child: Material(
                color: Zc.surfaceTop,
                borderRadius: BorderRadius.circular(40),
                elevation: 12,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(32, 10, 10, 10),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Text(widget.text, style: Zt.label.copyWith(fontSize: 22)),
                    ),
                    const SizedBox(width: 24),
                    TvButton(
                      label: context.l10n.promoShowMe,
                      primary: true,
                      focusNode: _button,
                      onSelect: () => _close(true),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
