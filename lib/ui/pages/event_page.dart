import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/season_events.dart';
import '../../data/seerr_api.dart';
import '../../l10n/l10n.dart';
import '../core/artwork.dart';
import '../core/navigation.dart';
import '../core/ui_sounds.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../widgets/backdrop.dart';
import '../widgets/common.dart';
import '../widgets/event_panel.dart';
import '../widgets/media_row.dart';
import '../widgets/mixed_cards.dart';
import '../widgets/rows_scroll_view.dart';
import 'details_parts.dart';
import 'routes.dart';

Route<void> eventRoute(SeasonEvent event) => tvRoute(EventPage(event: event), name: 'event:${event.id}');

class EventPage extends StatefulWidget {
  const EventPage({super.key, required this.event});

  final SeasonEvent event;

  @override
  State<EventPage> createState() => _EventPageState();
}

class _EventPageState extends State<EventPage> {
  late final AppServices _services = AppServicesScope.read(context);
  late Future<EventContent> _load = _services.eventLoader.content(widget.event);
  final _backdrop = ValueNotifier<Uri?>(null);
  bool _confirming = false;
  int? _requesting;
  int _requestTotal = 0;
  Timer? _confirmTimer;

  @override
  void initState() {
    super.initState();
    _services.libraryChanged.addListener(_reload);
  }

  @override
  void dispose() {
    _services.libraryChanged.removeListener(_reload);
    _backdrop.dispose();
    _confirmTimer?.cancel();
    super.dispose();
  }

  List<SeerrMedia> _requestable(EventContent content) => [
        for (final i in content.titles)
          if (i is SeerrMedia && RequestStatuses.of(i) == Availability.none) i,
      ];

  Future<void> _requestAll(List<SeerrMedia> items) async {
    final seerr = _services.seerr;
    if (seerr == null || items.isEmpty || _requesting != null) return;
    if (!_confirming) {
      setState(() => _confirming = true);
      _confirmTimer?.cancel();
      _confirmTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _confirming = false);
      });
      return;
    }
    _confirmTimer?.cancel();
    setState(() {
      _confirming = false;
      _requesting = 0;
      _requestTotal = items.length;
    });
    var done = 0, failed = 0;
    var notAllowed = false;
    for (final m in items) {
      try {
        await seerr.request(m);
        RequestStatuses.record(m, Availability.pending);
        done++;
      } on SeerrException catch (e) {
        failed++;
        if (e.status == 403) notAllowed = true;
      } catch (_) {
        failed++;
      }
      if (!mounted) return;
      setState(() => _requesting = done + failed);
      if (notAllowed && done == 0) break;
    }
    if (!mounted) return;
    setState(() => _requesting = null);
    final l10n = context.l10n;
    if (failed > 0) UiSounds.play(UiSound.error);
    showToast(
      context,
      notAllowed && done == 0
          ? l10n.requestNotAllowed
          : failed == 0
              ? l10n.eventRequestedAll(done)
              : l10n.eventRequestedSome(done, failed),
      duration: const Duration(seconds: 5),
    );
  }

  void _reload() {
    if (mounted) setState(() => _load = _services.eventLoader.content(widget.event));
  }

  Uri? _backdropOf(Object item) => switch (item) {
        final EmbyItem i => _services.catalog.backdrop(i),
        final SeerrMedia m => m.backdrop(),
        _ => null,
      };

  void _open(Object item) => switch (item) {
        final EmbyItem i => openItem(context, i),
        final SeerrMedia m => openRequest(context, m),
        _ => null,
      };

  Widget _actions(List<Widget> children) => Phone.portrait
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, c) in children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 14), child: c),
        ])
      : Wrap(spacing: 16, runSpacing: 16, children: children);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<EventContent>(
      future: _load,
      builder: (context, snap) {
        final content = snap.data;
        if (content == null) {
          return snap.hasError
              ? Center(child: Text('${snap.error}', style: Zt.body))
              : Center(child: CircularProgressIndicator(color: Zc.accent));
        }
        final accent = eventAccent(content.event);
        final next = content.next;
        final target = content.target;
        final text = content.event.spotlight?.text ?? '';
        final requestable = _services.seerr == null ? const <SeerrMedia>[] : _requestable(content);
        final requesting = _requesting;
        return Stack(children: [
          Positioned.fill(
            child: ValueListenableBuilder(
              valueListenable: _backdrop,
              builder: (_, url, _) => Backdrop(url: url ?? content.backdrop, dim: 0.15),
            ),
          ),
          PageScrollView(
            padding: EdgeInsets.only(top: math.max(MediaQuery.sizeOf(context).height * 0.16, Zs.pageTop), bottom: 120),
            children: [
              Padding(
                padding: EdgeInsets.only(left: pageLeft, right: Phone.right(700)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Pill(content.event.name.toUpperCase(), color: accent, textColor: Colors.white),
                  const SizedBox(height: 14),
                  Text(content.title, style: Zt.display),
                  if (text.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(text, style: Zt.body),
                  ],
                  const SizedBox(height: 22),
                  EventStatus(content: content, barWidth: Phone.portrait ? double.infinity : 320),
                  const SizedBox(height: 30),
                  FocusZone(
                    debugLabel: 'event-page-actions',
                    revealsTop: true,
                    child: _actions([
                      if (next != null)
                        TvButton(
                          label: l10n.watchNextTitle(next.name),
                          icon: Icons.play_arrow_rounded,
                          primary: true,
                          accent: accent,
                          autofocus: true,
                          onSelect: () => openItem(context, next),
                        ),
                      if (target != null)
                        TvButton(
                          label: target is EmbyItem ? target.name : (target as SeerrMedia).title,
                          icon: target is EmbyItem ? Icons.movie_outlined : Icons.add_circle_outline_rounded,
                          autofocus: next == null,
                          onSelect: () => _open(target),
                        ),
                      if (requestable.isNotEmpty || requesting != null)
                        TvButton(
                          label: requesting != null
                              ? l10n.eventRequesting(requesting, _requestTotal)
                              : _confirming
                                  ? l10n.eventRequestConfirm(requestable.length)
                                  : l10n.eventRequestAll(requestable.length),
                          icon: _confirming ? Icons.check_circle_outline_rounded : Icons.playlist_add_rounded,
                          primary: _confirming,
                          accent: accent,
                          autofocus: next == null && target == null,
                          onSelect: () => _requestAll(requestable),
                        ),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 50),
              for (final (row, items) in content.rows)
                if (items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Zs.rowGap),
                    child: MediaRow(
                      left: pageLeft,
                      title: row.title,
                      trailingTitle: Text('${items.length}', style: Zt.meta.copyWith(color: Zc.textFaint)),
                      height: cardAreaHeight(CardStyle.poster),
                      itemCount: items.length,
                      itemBuilder: (context, i) => Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: mixedCard(
                          context,
                          items[i],
                          style: CardStyle.poster,
                          onFocus: () => _backdrop.value = _backdropOf(items[i]),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ]);
      },
    );
  }
}
