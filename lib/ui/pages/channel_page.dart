import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/app_services.dart';
import '../../data/emby_live_tv.dart';
import '../../l10n/l10n.dart';
import '../core/clock_format.dart';
import '../core/navigation.dart';
import '../core/playback_launcher.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import '../widgets/backdrop.dart';
import '../widgets/channel_card.dart';
import '../widgets/common.dart';
import '../widgets/media_row.dart' show contentLeft;

void openChannel(BuildContext context, TvChannel channel, {TvProgram? program}) =>
    Navigator.of(context).push(tvRoute(ChannelPage(channel: channel, program: program), name: 'channel:${channel.id}'));

class ChannelPage extends StatefulWidget {
  const ChannelPage({super.key, required this.channel, this.program});

  final TvChannel channel;
  final TvProgram? program;

  @override
  State<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends State<ChannelPage> {
  List<TvProgram>? _programs;
  TvProgram? _selected;
  bool _busy = false;
  Object? _error;
  Timer? _tick;

  EmbyLiveTv get _tv => AppServicesScope.read(context).embyLiveTv;

  @override
  void initState() {
    super.initState();
    _selected = widget.program ?? widget.channel.current;
    unawaited(_load());
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final now = DateTime.now();
      final programs = [for (final p in await _tv.guide(widget.channel.id, span: const Duration(hours: 48))) if (p.end.isAfter(now)) p];
      if (!mounted) return;
      setState(() {
        _programs = programs;
        _error = null;
        final keep = _selected?.id;
        _selected = programs.where((p) => p.id == keep).firstOrNull ?? programs.firstOrNull;
      });
    } catch (e) {
      debugPrint('[livetv] channel guide of ${widget.channel.name}: $e');
      if (mounted) setState(() => _error = e);
    }
  }

  void _replace(TvProgram updated) => setState(() {
        _programs = [for (final p in _programs ?? const <TvProgram>[]) p.id == updated.id ? updated : p];
        if (_selected?.id == updated.id) _selected = updated;
      });

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      debugPrint('[livetv] recording: $e');
      if (mounted) showToast(context, context.l10n.liveRecordFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleRecording(TvProgram p) => _run(() async {
        final l10n = context.l10n;
        if (p.timerId case final timer?) {
          await _tv.cancelRecording(timer);
          if (!mounted) return;
          _replace(p.withTimers(seriesTimerId: p.seriesTimerId));
          showToast(context, l10n.liveRecordingCancelled);
        } else {
          final timer = await _tv.record(p);
          if (!mounted) return;
          _replace(p.withTimers(timerId: timer, seriesTimerId: p.seriesTimerId));
          showToast(context, l10n.liveRecordingScheduled);
        }
      });

  Future<void> _toggleSeries(TvProgram p) => _run(() async {
        final l10n = context.l10n;
        if (p.seriesTimerId case final series?) {
          await _tv.cancelSeriesRecording(series);
          if (mounted) showToast(context, l10n.liveSeriesCancelled);
        } else {
          await _tv.recordSeries(p);
          if (mounted) showToast(context, l10n.liveSeriesScheduled);
        }
        await _load();
      });

  Future<void> _play() => playItem(context, widget.channel.asItem());

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tv = _tv;
    final channel = widget.channel;
    final selected = _selected;
    final now = DateTime.now();
    final hm = ClockFormat.of(l10n.localeName);
    final programs = _programs;
    return Stack(children: [
      Positioned.fill(child: Backdrop(url: selected == null ? null : tv.programArt(selected), dim: 0.2)),
      Padding(
        padding: EdgeInsets.only(left: contentLeft, top: Zs.pageTop, right: Phone.right()),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ChannelLogo(channel: channel, url: tv.logo(channel), width: 132, height: 84),
            const SizedBox(width: 22),
            Expanded(
              child: Text(
                [if (channel.number != null) channel.number, channel.name].join('  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Zt.title,
              ),
            ),
          ]),
          const SizedBox(height: 28),
          SizedBox(
            width: 1100,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(selected?.title ?? channel.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Zt.headline),
              const SizedBox(height: 12),
              if (selected != null)
                Row(children: [
                  if (selected.isOn(now)) ...[Pill(l10n.liveOnNow, color: Zc.accent), const SizedBox(width: 14)],
                  Flexible(
                    child: Text(
                      [_when(l10n, selected, hm, now), selected.episodeTitle].whereType<String>().join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Zt.meta,
                    ),
                  ),
                  if (selected.isRecording) ...[
                    const SizedBox(width: 18),
                    RecordingDot(series: selected.isSeriesRecording),
                    const SizedBox(width: 8),
                    Text(selected.isSeriesRecording ? l10n.liveSeriesRecordingBadge : l10n.liveRecordingBadge, style: Zt.meta),
                  ],
                ]),
              if (selected?.overview case final overview?) ...[
                const SizedBox(height: 16),
                Text(overview, maxLines: 3, overflow: TextOverflow.ellipsis, style: Zt.body),
              ],
            ]),
          ),
          const SizedBox(height: 30),
          FocusZone(
            debugLabel: 'channel-actions',
            child: Wrap(spacing: 20, runSpacing: 16, children: [
              TvButton(label: l10n.liveWatch, icon: Icons.play_arrow_rounded, primary: true, autofocus: true, onSelect: _play),
              if (selected != null)
                TvButton(
                  label: selected.isRecording ? l10n.liveCancelRecording : l10n.liveRecord,
                  icon: selected.isRecording ? Icons.cancel_outlined : Icons.fiber_manual_record_rounded,
                  iconColor: selected.isRecording ? null : Zc.danger,
                  onSelect: _busy ? null : () => _toggleRecording(selected),
                ),
              if (selected != null && (selected.isSeries || selected.isSeriesRecording))
                TvButton(
                  label: selected.isSeriesRecording ? l10n.liveCancelSeries : l10n.liveRecordSeries,
                  icon: selected.isSeriesRecording ? Icons.cancel_outlined : Icons.radio_button_checked_rounded,
                  iconColor: selected.isSeriesRecording ? null : Zc.danger,
                  onSelect: _busy ? null : () => _toggleSeries(selected),
                ),
            ]),
          ),
          const SizedBox(height: 34),
          Text(l10n.liveSchedule, style: Zt.title),
          const SizedBox(height: 14),
          Expanded(
            child: programs == null
                ? Align(
                    alignment: Alignment.topLeft,
                    child: _error == null
                        ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3))
                        : Text(l10n.liveLoadFailed('$_error'), style: Zt.body),
                  )
                : programs.isEmpty
                    ? Text(l10n.liveNoGuide, style: Zt.body)
                    : FocusZone(
                        debugLabel: 'channel-schedule',
                        child: ListView.builder(
                          padding: const EdgeInsets.only(bottom: 120),
                          itemCount: programs.length,
                          itemBuilder: (context, i) {
                            final p = programs[i];
                            return _ProgramRow(
                              program: p,
                              when: _when(l10n, p, hm, now),
                              selected: p.id == selected?.id,
                              onFocus: () {
                                if (_selected?.id != p.id) setState(() => _selected = p);
                              },
                              onSelect: () => p.isOn(now) ? _play() : _toggleRecording(p),
                            );
                          },
                        ),
                      ),
          ),
        ]),
      ),
    ]);
  }

  static String _when(L10n l10n, TvProgram p, DateFormat hm, DateTime now) {
    final range = '${hm.format(p.start)} - ${hm.format(p.end)}';
    final today = DateUtils.isSameDay(p.start, now);
    return today ? range : '${DateFormat.E(l10n.localeName).format(p.start)}  $range';
  }
}

class _ProgramRow extends StatelessWidget {
  const _ProgramRow({
    required this.program,
    required this.when,
    required this.selected,
    required this.onFocus,
    required this.onSelect,
  });

  final TvProgram program;
  final String when;
  final bool selected;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TvFocusable(
          onFocusChange: (f) => f ? onFocus() : null,
          onSelect: onSelect,
          builder: (context, focused) => AnimatedContainer(
            duration: Zm.fast,
            width: 1100,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            decoration: BoxDecoration(
              color: focused ? Colors.white : Zc.surface.withValues(alpha: selected ? 0.95 : 0.8),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              SizedBox(
                width: 300,
                child: Text(when, style: Zt.caption.copyWith(fontSize: 18, color: focused ? Colors.black54 : Zc.textFaint)),
              ),
              Expanded(
                child: Text(
                  program.episodeTitle == null ? program.title : '${program.title}  ·  ${program.episodeTitle}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Zt.label.copyWith(fontSize: 20, color: focused ? Zc.background : Zc.text),
                ),
              ),
              if (program.isRecording) ...[const SizedBox(width: 16), RecordingDot(series: program.isSeriesRecording)],
            ]),
          ),
        ),
      );
}
