import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../l10n/l10n.dart';
import '../core/playback_launcher.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../widgets/common.dart';
import '../widgets/media_row.dart' show contentLeft;
import 'hero.dart';
import 'routes.dart';

enum SpotlightKind { resume, nextUp, latest }

class SpotlightEntry {
  const SpotlightEntry(this.item, this.kind);

  final EmbyItem item;
  final SpotlightKind kind;

  String eyebrow(L10n l10n) => switch (kind) {
        SpotlightKind.resume => l10n.continueWatching,
        SpotlightKind.nextUp => [l10n.homeRowNextUp, item.episodeCode].whereType<String>().join('  ·  '),
        SpotlightKind.latest => l10n.spotlightNew,
      };

  String get title => item.isEpisode ? item.seriesName ?? item.name : item.name;

  static Future<List<SpotlightEntry>> load(AppServices s) async {
    final c = s.catalog;
    List<EmbyItem> none(Object _) => const [];
    final (resume, nextUp, latest) = await (
      c.resume(limit: 4).catchError(none),
      c.nextUp(limit: 4).catchError(none),
      c.latest(types: ['Movie', 'Series'], limit: 8).catchError(none),
    ).wait;
    final seen = <String>{};
    bool fresh(EmbyItem i) => seen.add(i.seriesId ?? i.id);
    return [
      ...resume.where((i) => !i.isEpisode && fresh(i)).take(1).map((i) => SpotlightEntry(i, SpotlightKind.resume)),
      ...[...resume.where((i) => i.isEpisode), ...nextUp].where(fresh).take(1).map((i) => SpotlightEntry(i, SpotlightKind.nextUp)),
      ...latest.where(fresh).take(3).map((i) => SpotlightEntry(i, SpotlightKind.latest)),
    ];
  }
}

class HomeSpotlight extends StatefulWidget {
  const HomeSpotlight({super.key, required this.entries, required this.onShow, this.hero});

  final List<SpotlightEntry> entries;
  final void Function(HeroInfo info) onShow;
  final ValueListenable<HeroInfo?>? hero;

  @override
  State<HomeSpotlight> createState() => _HomeSpotlightState();
}

class _HomeSpotlightState extends State<HomeSpotlight> {
  Timer? _timer;
  final _tick = ValueNotifier(0);
  int _index = 0;
  bool _focused = false;

  bool _active = false;

  int get _steps => AppServicesScope.read(context).settings.spotlightSeconds;

  SpotlightEntry get _entry => widget.entries[_index % widget.entries.length];

  bool get _showing => _focused || (widget.hero?.value?.key.startsWith('spotlight:') ?? true);

  @override
  void initState() {
    super.initState();
    widget.hero?.addListener(_heroChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void didUpdateWidget(HomeSpotlight old) {
    super.didUpdateWidget(old);
    if (old.hero != widget.hero) {
      old.hero?.removeListener(_heroChanged);
      widget.hero?.addListener(_heroChanged);
    }
  }

  void _heroChanged() {
    if (_showing != _active) _run();
  }

  @override
  void dispose() {
    widget.hero?.removeListener(_heroChanged);
    _timer?.cancel();
    _tick.dispose();
    _playNode.dispose();
    _infoNode.dispose();
    super.dispose();
  }

  void _run() {
    _timer?.cancel();
    _tick.value = 0;
    final active = mounted && _showing && widget.entries.length > 1 && _steps > 0;
    if (active != _active && mounted) setState(() => _active = active);
    if (!active) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_tick.value + 1 >= _steps) {
        _go(_index + 1);
      } else {
        _tick.value++;
      }
    });
  }

  void _show() {
    final l10n = context.l10n;
    final e = _entry;
    final info = HeroInfo.fromItem(l10n, AppServicesScope.read(context), e.item);
    widget.onShow(info.withEyebrow(e.eyebrow(l10n)));
  }

  void _go(int index) {
    if (!mounted || widget.entries.isEmpty) return;
    setState(() => _index = index % widget.entries.length);
    _show();
    _run();
  }

  void _onFocus(bool focused) {
    if (focused == _focused) return;
    setState(() => _focused = focused);
    if (focused) _show();
    _run();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || widget.entries.length < 2) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.context == null) return KeyEventResult.ignored;
    if (focus != _infoNode) return KeyEventResult.ignored;
    _go(_index + 1);
    _playNode.requestFocus();
    return KeyEventResult.handled;
  }

  final _playNode = FocusNode(debugLabel: 'spotlight:play');
  final _infoNode = FocusNode(debugLabel: 'spotlight:info');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final e = _entry;
    final item = e.item;
    final resumable = item.resumePosition != null && item.resumePosition! > Duration.zero;
    final playLabel = switch (e.kind) {
      SpotlightKind.nextUp when item.episodeCode != null =>
        resumable ? l10n.resumeEpisode(item.episodeCode!) : l10n.playEpisode(item.episodeCode!),
      _ => resumable ? l10n.resumeAction : l10n.play,
    };
    final next = widget.entries.length > 1 ? widget.entries[(_index + 1) % widget.entries.length] : null;
    return Padding(
      padding: const EdgeInsets.only(left: contentLeft, bottom: Zs.rowGap),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: _onFocus,
        onKeyEvent: _onKey,
        child: FocusZone(
          debugLabel: 'spotlight',
          autofocus: true,
          revealsTop: true,
          child: Row(children: [
            TvButton(
              focusNode: _playNode,
              label: playLabel,
              icon: Icons.play_arrow_rounded,
              primary: true,
              onSelect: () => playItem(context, item),
            ),
            const SizedBox(width: 16),
            TvButton(
              focusNode: _infoNode,
              label: item.isEpisode ? l10n.goToSeries : l10n.moreInfo,
              icon: Icons.info_outline_rounded,
              onSelect: () => openItem(context, item),
            ),
            if (widget.entries.length > 1) ...[
              const SizedBox(width: 40),
              RepaintBoundary(
                child: ValueListenableBuilder(
                  valueListenable: _tick,
                  builder: (context, tick, _) => _Dots(
                    count: widget.entries.length,
                    index: _index,
                    fill: _active ? tick / (_steps - 1) : 1,
                    onTap: _go,
                  ),
                ),
              ),
              if (next != null) ...[
                const SizedBox(width: 16),
                Flexible(
                  child: Text(l10n.spotlightNext(next.title),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.caption.copyWith(color: Zc.textMuted)),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index, required this.fill, required this.onTap});

  final int count;
  final int index;
  final double fill;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < count; i++)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: () => onTap(i),
            child: AnimatedContainer(
              duration: Zm.normal,
              curve: Zm.curve,
              width: i == index ? 64 : 24,
              height: 6,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.28), borderRadius: BorderRadius.circular(3)),
              alignment: Alignment.centerLeft,
              child: i == index
                  ? FractionallySizedBox(
                      widthFactor: fill.clamp(0.08, 1.0),
                      heightFactor: 1,
                      child: const ColoredBox(color: Colors.white),
                    )
                  : null,
            ),
          ),
        ),
    ]);
  }
}
