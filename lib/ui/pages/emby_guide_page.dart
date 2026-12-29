import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/app_services.dart';
import '../../data/emby_live_tv.dart';
import '../../l10n/l10n.dart';
import '../core/clock_format.dart';
import '../core/navigation.dart';
import '../core/playback_launcher.dart';
import '../core/input_mode.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../widgets/backdrop.dart';
import '../widgets/channel_card.dart';
import '../widgets/common.dart';
import '../widgets/live_loaders.dart';
import '../widgets/guide_timeline.dart';
import '../widgets/media_row.dart' show contentLeft;
import '../widgets/net_image.dart';
import 'channel_page.dart';

void openEmbyGuide(BuildContext context) =>
    Navigator.of(context).push(tvRoute(const EmbyGuidePage(), name: 'live-guide'));

typedef _Focused = ({TvChannel channel, TvProgram? program});

class EmbyGuidePage extends StatefulWidget {
  const EmbyGuidePage({super.key});

  @override
  State<EmbyGuidePage> createState() => _EmbyGuidePageState();
}

const _batch = 30;
const _span = Duration(hours: 25);

class _EmbyGuidePageState extends State<EmbyGuidePage> {
  List<TvChannel>? _channels;
  int _total = 0;
  Object? _error;
  bool _loadingMore = false;
  final _programs = <String, List<TvProgram>>{};
  final _batches = <int>{};
  final _focus = ValueNotifier<_Focused?>(null);
  final _art = ValueNotifier<Uri?>(null);
  Timer? _artDebounce;
  Timer? _tick;
  DateTime _now = DateTime.now();
  late final DateTime _from = _floorSlot(_now).subtract(const Duration(hours: 1));

  EmbyLiveTv get _tv => AppServicesScope.read(context).embyLiveTv;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _artDebounce?.cancel();
    _focus.dispose();
    _art.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final page = await _tv.channels(limit: 300);
      if (!mounted) return;
      setState(() {
        _channels = page.channels;
        _total = page.total;
        _error = null;
      });
    } catch (e) {
      debugPrint('[livetv] guide channels: $e');
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadMore() async {
    final have = _channels;
    if (have == null || _loadingMore || have.length >= _total) return;
    _loadingMore = true;
    try {
      final page = await _tv.channels(start: have.length);
      if (!mounted || _channels != have) return;
      setState(() {
        _channels = [...have, ...page.channels];
        _total = page.total;
      });
    } catch (e) {
      debugPrint('[livetv] guide more channels: $e');
    } finally {
      _loadingMore = false;
    }
  }

  void _ensure(int row) {
    final channels = _channels;
    if (channels == null) return;
    if (row > channels.length - 40) unawaited(_loadMore());
    final batch = row ~/ _batch;
    if (!_batches.add(batch)) return;
    final ids = [for (final c in channels.skip(batch * _batch).take(_batch)) c.id];
    if (ids.isEmpty) {
      _batches.remove(batch);
      return;
    }
    unawaited(_tv.programs(ids, from: _from, span: _span).then((found) {
      if (!mounted) return;
      setState(() => _programs.addAll(found));
      final f = _focus.value;
      if (f != null && f.program == null) _focus.value = (channel: f.channel, program: _at(f.channel, _now));
    }).catchError((Object e) {
      debugPrint('[livetv] guide programmes $ids: $e');
      _batches.remove(batch);
    }));
  }

  List<TvProgram> _guide(TvChannel c) => _programs[c.id] ?? [if (c.current != null) c.current!];

  TvProgram? _at(TvChannel c, DateTime t) => _guide(c).where((p) => p.isOn(t)).firstOrNull;

  void _onFocus() {
    _artDebounce?.cancel();
    _artDebounce = Timer(const Duration(milliseconds: 260), () {
      final p = _focus.value?.program;
      if (mounted) _art.value = p == null ? null : _tv.programArt(p);
    });
  }

  Future<void> _select(TvChannel c, TvProgram? p) async {
    if (p == null || p.isOn(DateTime.now())) {
      debugPrint('[livetv] guide playing ${c.name} (${c.id})');
      await playItem(context, c.asItem());
    } else {
      openChannel(context, c, program: p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final channels = _channels;
    if (channels == null) {
      if (_error == null) return const LiveTvLoader();
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(l10n.liveLoadFailed(l10n.serverProblem(_error!)), style: Zt.body, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FocusZone(
            child: TvButton(
              label: l10n.tryAgain,
              icon: Icons.refresh_rounded,
              autofocus: true,
              onSelect: () {
                setState(() => _error = null);
                unawaited(_load());
              },
            ),
          ),
        ]),
      );
    }
    if (channels.isEmpty) return Center(child: Text(l10n.liveNoChannels, style: Zt.body));
    return Stack(children: [
      Positioned.fill(
        child: ValueListenableBuilder(valueListenable: _art, builder: (context, art, _) => Backdrop(url: art, dim: 0.55)),
      ),
      Padding(
        padding: EdgeInsets.only(left: contentLeft, top: Phone.on ? 12 : Zs.pageTop, right: Phone.on ? Phone.side : 48),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: Phone.on ? 150 : 200,
            child: ValueListenableBuilder(
              valueListenable: _focus,
              builder: (context, f, _) {
                final c = f?.channel ?? channels.first;
                return _Preview(channel: c, program: f == null ? _at(c, _now) : f.program, now: _now);
              },
            ),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: FocusZone(
              debugLabel: 'emby-guide',
              child: _Grid(
                channels: channels,
                programs: _guide,
                version: _programs.length,
                now: _now,
                from: _from,
                ensure: _ensure,
                onFocus: (c, p) {
                  final f = _focus.value;
                  if (f?.channel.id != c.id || f?.program?.id != p?.id) _focus.value = (channel: c, program: p);
                },
                onSelect: _select,
                onMenu: (c) => openChannel(context, c),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.channel, required this.program, required this.now});

  final TvChannel channel;
  final TvProgram? program;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tv = AppServicesScope.read(context).embyLiveTv;
    final hm = ClockFormat.of(l10n.localeName);
    final p = program;
    final art = p == null ? null : tv.programArt(p, width: 640);
    final on = p != null && p.isOn(now);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(Zs.radius),
        child: SizedBox(
          width: Phone.on ? 230 : 320,
          height: Phone.on ? 130 : 180,
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: Zc.surface),
            if (art != null) NetImage(url: art, width: 320, fallback: const SizedBox.shrink()),
            if (art == null)
              Center(child: ChannelLogo(channel: channel, url: tv.logo(channel), width: Phone.on ? 130 : 180, height: Phone.on ? 80 : 110))
            else
              Positioned(left: 10, top: 10, child: ChannelLogo(channel: channel, url: tv.logo(channel), width: 80, height: 50)),
            if (on) Positioned(left: 0, right: 0, bottom: 0, child: ProgressStrip(p.progress(now), height: 5)),
          ]),
        ),
      ),
      SizedBox(width: Phone.on ? 20 : 32),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([if (channel.number != null) channel.number, channel.name].join('  ·  '),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.caption.copyWith(fontSize: 19, color: Zc.textMuted)),
          const SizedBox(height: 8),
          Text(p?.title ?? l10n.liveNoGuide, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.headline.copyWith(fontSize: Phone.on ? 28 : 38)),
          if (p != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              if (on) ...[Pill(l10n.liveOnNow, color: Zc.accent), const SizedBox(width: 14)],
              Flexible(
                child: Text(
                  [
                    if (!DateUtils.isSameDay(p.start, now)) DateFormat.E(l10n.localeName).format(p.start),
                    '${hm.format(p.start)} – ${hm.format(p.end)}',
                    ?p.episodeTitle,
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Zt.meta,
                ),
              ),
              if (p.isRecording) ...[
                const SizedBox(width: 18),
                RecordingDot(series: p.isSeriesRecording),
              ],
            ]),
            if (p.overview != null) ...[
              const SizedBox(height: 10),
              Text(p.overview!, maxLines: Phone.on ? 1 : 2, overflow: TextOverflow.ellipsis, style: Zt.caption.copyWith(fontSize: 18, color: Zc.textMuted)),
            ],
          ],
        ]),
      ),
    ]);
  }
}

const _rowHeight = 84.0;
const _headerHeight = 44.0;
double get _channelWidth => Phone.portrait ? 176 : 290;
const _slot = Duration(minutes: 30);

DateTime _floorSlot(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute - t.minute % 30);

class _Grid extends StatefulWidget {
  const _Grid({
    required this.channels,
    required this.programs,
    required this.version,
    required this.now,
    required this.from,
    required this.ensure,
    required this.onFocus,
    required this.onSelect,
    required this.onMenu,
  });

  final List<TvChannel> channels;
  final List<TvProgram> Function(TvChannel channel) programs;
  final int version;
  final DateTime now;
  final DateTime from;
  final ValueChanged<int> ensure;
  final void Function(TvChannel channel, TvProgram? program) onFocus;
  final void Function(TvChannel channel, TvProgram? program) onSelect;
  final ValueChanged<TvChannel> onMenu;

  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  final _node = FocusNode(debugLabel: 'emby-guide-grid');
  final _scroll = ScrollController();
  bool _focused = false;
  int _row = 0;
  late DateTime _cursor = widget.now;
  late DateTime _start = _floorSlot(widget.now);

  Duration get _window => guideWindowOf(AppServicesScope.read(context).settings);

  void _pan(int slots) => setState(() {
        _start = panGuide(_start, _slot * slots, earliest: _floorSlot(_earliest), latest: _floorSlot(_latest), window: _window);
        if (_cursor.isBefore(_start)) _cursor = _start;
        final end = _start.add(_window);
        if (!_cursor.isBefore(end)) _cursor = end.subtract(_slot);
      });

  DateTime get _earliest => widget.from;
  DateTime get _latest => widget.from.add(_span);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _node.requestFocus();
      _report();
    });
  }

  @override
  void didUpdateWidget(_Grid old) {
    super.didUpdateWidget(old);
    if (_cursor.isBefore(widget.now) && old.now.isBefore(widget.now)) _cursor = widget.now;
    _row = _row.clamp(0, math.max(0, widget.channels.length - 1));
    if (old.version != widget.version) WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  @override
  void dispose() {
    _node.dispose();
    _scroll.dispose();
    super.dispose();
  }

  TvProgram? _at(TvChannel c, DateTime t) => widget.programs(c).where((p) => p.isOn(t)).firstOrNull;

  TvProgram? get _current => widget.channels.isEmpty ? null : _at(widget.channels[_row], _cursor);

  void _report() {
    if (!mounted || widget.channels.isEmpty) return;
    widget.onFocus(widget.channels[_row], _current);
  }

  void _move(void Function() change) {
    setState(change);
    _reveal();
    _report();
  }

  void _reveal() {
    if (!_scroll.hasClients) return;
    final view = _scroll.position.viewportDimension;
    final top = _row * _rowHeight;
    var offset = _scroll.offset;
    if (top < offset) offset = top;
    if (top + _rowHeight > offset + view) offset = top + _rowHeight - view;
    if (offset != _scroll.offset) {
      _scroll.animateTo(offset.clamp(0, _scroll.position.maxScrollExtent), duration: Zm.fast, curve: Curves.easeOut);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || widget.channels.isEmpty) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final p = _current;
    final rows = _scroll.hasClients ? (_scroll.position.viewportDimension / _rowHeight).floor() : 6;
    if (key == LogicalKeyboardKey.arrowUp) {
      if (_row == 0) return ZoneNavigator.move(TraversalDirection.up) ? KeyEventResult.handled : KeyEventResult.ignored;
      _move(() => _row--);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      if (_row < widget.channels.length - 1) _move(() => _row++);
    } else if (key == LogicalKeyboardKey.pageUp || key == LogicalKeyboardKey.channelUp) {
      _move(() => _row = math.max(0, _row - rows));
    } else if (key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.channelDown) {
      _move(() => _row = math.min(widget.channels.length - 1, _row + rows));
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      final t = p == null ? _cursor.subtract(_slot) : p.start.subtract(const Duration(minutes: 1));
      if (t.isBefore(_earliest) || (p != null && !p.start.isAfter(_earliest))) {
        return ZoneNavigator.move(TraversalDirection.left) ? KeyEventResult.handled : KeyEventResult.ignored;
      }
      _move(() {
        _cursor = t;
        if (_cursor.isBefore(_start)) _start = _floorSlot(_cursor);
      });
    } else if (key == LogicalKeyboardKey.arrowRight) {
      final t = p == null ? _cursor.add(_slot) : p.end;
      if (!t.isBefore(_latest)) return KeyEventResult.handled;
      _move(() {
        _cursor = t.isBefore(_start) ? _start : t;
        if (!_cursor.isBefore(_start.add(_window).subtract(_slot))) _start = _floorSlot(_cursor).subtract(_slot);
      });
    } else if (key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.gameButtonA) {
      if (e is! KeyRepeatEvent) widget.onSelect(widget.channels[_row], p);
    } else if (key == LogicalKeyboardKey.contextMenu || key == LogicalKeyboardKey.info || key == LogicalKeyboardKey.gameButtonY) {
      if (e is! KeyRepeatEvent) widget.onMenu(widget.channels[_row]);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hm = ClockFormat.of(l10n.localeName);
    return Focus(
      focusNode: _node,
      onKeyEvent: _onKey,
      onFocusChange: (f) => setState(() => _focused = f && !(Phone.on && InputMode.isPointer)),
      child: GuidePan(onPan: _pan, child: LayoutBuilder(builder: (context, box) {
        AppServicesScope.of(context);
        final width = box.maxWidth - _channelWidth;
        final perMinute = width / _window.inMinutes;
        double x(DateTime t) => t.difference(_start).inSeconds / 60 * perMinute;
        final nowX = x(widget.now);
        return Stack(children: [
          Column(children: [
            SizedBox(
              height: _headerHeight,
              child: Row(children: [
                SizedBox(
                  width: _channelWidth,
                  child: GuideCorner(start: _start, onPan: _pan),
                ),
                Expanded(
                  child: Stack(clipBehavior: Clip.hardEdge, children: [
                    for (var t = _start; t.isBefore(_start.add(_window)); t = t.add(_slot))
                      Positioned(
                        left: x(t),
                        top: 0,
                        bottom: 0,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Center(
                            child: Text(hm.format(t), style: Zt.caption.copyWith(fontSize: 17, color: Zc.textMuted)),
                          ),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                itemExtent: _rowHeight,
                padding: const EdgeInsets.only(bottom: 40),
                itemCount: widget.channels.length,
                itemBuilder: (context, i) {
                  widget.ensure(i);
                  return _buildRow(context, i, width, x, hm);
                },
              ),
            ),
          ]),
          if (nowX >= 0 && nowX <= width)
            Positioned(
              left: _channelWidth + nowX - 1,
              top: _headerHeight - 8,
              bottom: 0,
              child: IgnorePointer(child: Container(width: 2, color: Zc.accent.withValues(alpha: 0.85))),
            ),
        ]);
      })),
    );
  }

  Widget _buildRow(BuildContext context, int i, double width, double Function(DateTime) x, DateFormat hm) {
    final l10n = context.l10n;
    final tv = AppServicesScope.read(context).embyLiveTv;
    final c = widget.channels[i];
    final end = _start.add(_window);
    final shown = widget.programs(c).where((p) => p.end.isAfter(_start) && p.start.isBefore(end)).toList();
    final cursorRow = i == _row;
    final current = cursorRow ? _current : null;

    Widget cell({required double left, required double right, required Widget child, required bool focused, bool on = false,
        VoidCallback? onTap}) {
      return Positioned(
        left: left,
        width: math.max(0, right - left),
        top: 0,
        bottom: 0,
        child: Padding(
          padding: const EdgeInsets.only(right: 4, bottom: 6),
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: Zm.fast,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: focused ? Colors.white : (on ? Zc.surfaceHigh : Zc.surface),
                borderRadius: BorderRadius.circular(12),
              ),
              child: DefaultTextStyle.merge(style: TextStyle(color: focused ? Zc.background : Zc.text), child: child),
            ),
          ),
        ),
      );
    }

    void tap(DateTime t) {
      _node.requestFocus();
      _move(() {
        _row = i;
        _cursor = t;
      });
      widget.onSelect(c, _current);
    }

    return Row(children: [
      SizedBox(
        width: _channelWidth,
        child: Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 6),
          child: GestureDetector(
            onTap: () => tap(widget.now),
            onLongPress: () => widget.onMenu(c),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: Phone.portrait ? 6 : 12),
              decoration: BoxDecoration(
                color: cursorRow && _focused ? Colors.white.withValues(alpha: 0.12) : Zc.background.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                if (!Phone.portrait) SizedBox(
                  width: 52,
                  child: Text(c.number ?? '', style: Zt.caption.copyWith(fontSize: 18, color: cursorRow ? Zc.text : Zc.textFaint)),
                ),
                ChannelLogo(channel: c, url: tv.logo(c), width: Phone.portrait ? 60 : 84, height: Phone.portrait ? 40 : 56),
                SizedBox(width: Phone.portrait ? 8 : 12),
                Expanded(child: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Zt.label.copyWith(fontSize: Phone.portrait ? 15 : 17))),
              ]),
            ),
          ),
        ),
      ),
      Expanded(
        child: Stack(clipBehavior: Clip.hardEdge, children: [
          if (shown.isEmpty)
            cell(
              left: 0,
              right: width,
              focused: cursorRow && _focused,
              onTap: () => tap(widget.now),
              child: Text(l10n.liveNoGuide,
                  style: Zt.caption.copyWith(fontSize: 17, color: cursorRow && _focused ? Zc.background : Zc.textMuted)),
            )
          else
            for (final p in shown)
              cell(
                left: math.max(0, x(p.start)),
                right: math.min(width, x(p.end)),
                focused: _focused && p.id == current?.id,
                on: p.isOn(widget.now),
                onTap: () => tap(p.start.isBefore(widget.now) ? widget.now : p.start),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (p.isRecording) ...[RecordingDot(series: p.isSeriesRecording), const SizedBox(width: 8)],
                    Flexible(
                      child: Text(p.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Zt.label.copyWith(fontSize: 18, color: _focused && p.id == current?.id ? Zc.background : Zc.text)),
                    ),
                  ]),
                  if (x(p.end) - math.max(0, x(p.start)) > 150)
                    Text('${hm.format(p.start)} – ${hm.format(p.end)}',
                        maxLines: 1,
                        style: Zt.caption.copyWith(
                            fontSize: 15, color: _focused && p.id == current?.id ? Colors.black54 : Zc.textFaint)),
                ]),
              ),
        ]),
      ),
    ]);
  }
}
