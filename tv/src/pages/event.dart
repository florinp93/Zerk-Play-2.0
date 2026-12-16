import 'dart:async';

import 'package:web/web.dart' as web;

import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/card_style.dart';
import '../../../lib/data/season_events.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';
import '../events.dart';
import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';
import 'title_page.dart';

class EventPage extends TitlePage {
  EventPage(super.s, super.l10n, this.event, super.actions) : super(top: 1080 * 0.16) {
    s.libraryChanged.addListener(_reload);
    RequestStatuses.changed.addListener(rebuild);
    _reload();
  }

  final SeasonEvent event;
  EventContent? _content;
  Object? _error;
  bool _confirming = false;
  int? _requesting;
  int _requestTotal = 0;
  Timer? _confirmTimer;
  Timer? _backdropTimer;
  bool _disposed = false;

  @override
  List<String> get order => ['actions', for (var i = 0; i < (_content?.rows.length ?? 0); i++) 'row$i'];

  @override
  void dispose() {
    _disposed = true;
    _confirmTimer?.cancel();
    _backdropTimer?.cancel();
    s.libraryChanged.removeListener(_reload);
    RequestStatuses.changed.removeListener(rebuild);
  }

  Future<void> _reload() async {
    try {
      final content = await s.eventLoader.content(event);
      if (_disposed) return;
      final first = _content == null;
      _content = content;
      _error = null;
      showBackdrop(content.backdrop);
      rebuild();
      if (first && active) Nav.focusFirst(this);
    } catch (e) {
      if (_disposed) return;
      _error = e;
      rebuild();
    }
  }

  List<SeerrMedia> _requestable(EventContent content) => [
        for (final i in content.titles)
          if (i is SeerrMedia && RequestStatuses.of(i) == Availability.none) i,
      ];

  @override
  void fill(Put put) {
    final content = _content;
    if (content == null) {
      final error = _error;
      if (error == null) {
        put('loading', '', (_) => loading());
      } else {
        put('error', '$error', (z) => errorView(z, event.name, error, () {
              _error = null;
              rebuild();
              _reload();
            }));
      }
      return;
    }
    final requestable = s.seerr == null ? const <SeerrMedia>[] : _requestable(content);
    put('header', '${content.watched}|${content.total}', (_) => _header(content));
    put('actions', '${content.next?.id}|${requestable.length}|$_confirming|$_requesting', (z) => _actions(content, requestable, z));
    for (final (i, (row, items)) in content.rows.indexed) {
      if (items.isEmpty) continue;
      put('row$i', '${row.title}|${items.length}|${content.watched}', (z) => _row('row$i', row.title, items, z));
    }
  }

  web.HTMLElement _header(EventContent content) {
    final text = event.spotlight?.text ?? '';
    return div('event-header', [
      eventPill(event),
      el('div', cls: 'display event-title', text: content.title),
      if (text.isNotEmpty) el('p', cls: 'body event-text', text: text),
      eventStatus(l10n, content),
    ]);
  }

  web.HTMLElement _actions(EventContent content, List<SeerrMedia> requestable, Zones zones) {
    final accent = eventAccent(event);
    final next = content.next;
    final target = content.target;
    final requesting = _requesting;
    final buttons = <Action>[
      if (next != null)
        (tvButton(Ic.play, l10n.watchNextTitle(next.name), primary: true)..style.background = accent, () => actions.open(next)),
      if (target != null)
        (
          tvButton(target is EmbyItem ? Ic.movieOutlined : Ic.addCircle, target is EmbyItem ? target.name : (target as SeerrMedia).title),
          () => actions.open(target),
        ),
      if (requestable.isNotEmpty || requesting != null)
        (
          tvButton(
            _confirming ? Ic.checkCircleOutline : EventIc.playlistAdd,
            requesting != null
                ? l10n.eventRequesting(requesting, _requestTotal)
                : _confirming
                    ? l10n.eventRequestConfirm(requestable.length)
                    : l10n.eventRequestAll(requestable.length),
            primary: _confirming,
          ),
          () => _requestAll(requestable),
        ),
    ];
    if (buttons.isEmpty) return div('');
    return div('event-actions', [actionStrip(zones, buttons)]);
  }

  Future<void> _requestAll(List<SeerrMedia> items) async {
    final seerr = s.seerr;
    if (seerr == null || items.isEmpty || _requesting != null) {
      UiSounds.play(UiSound.bump);
      return;
    }
    UiSounds.play(UiSound.select);
    if (!_confirming) {
      _confirming = true;
      _confirmTimer?.cancel();
      _confirmTimer = Timer(const Duration(seconds: 5), () {
        if (_disposed) return;
        _confirming = false;
        rebuild();
      });
      rebuild();
      return;
    }
    _confirmTimer?.cancel();
    _confirming = false;
    _requesting = 0;
    _requestTotal = items.length;
    rebuild();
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
      if (_disposed) return;
      _requesting = done + failed;
      rebuild();
      if (notAllowed && done == 0) break;
    }
    _requesting = null;
    rebuild();
    if (failed > 0) UiSounds.play(UiSound.error);
    actions.toast(notAllowed && done == 0
        ? l10n.requestNotAllowed
        : failed == 0
            ? l10n.eventRequestedAll(done)
            : l10n.eventRequestedSome(done, failed));
  }

  Uri? _backdropOf(Object item) => switch (item) {
        final EmbyItem i => s.catalog.backdrop(i, width: 1280),
        final SeerrMedia m => m.backdrop(),
        _ => null,
      };

  web.HTMLElement _row(String key, String title, List<Object> items, Zones zones) {
    final zone = MediaRowZone(
      title: title,
      items: items,
      cardWidth: posterWidth,
      areaHeight: cardAreaHeight(CardStyle.poster),
      left: pageLeft,
      build: (data, i) => cards.mixed(data, CardStyle.poster, i + 1)..px('top', 12),
      onFocusItem: (data) {
        _backdropTimer?.cancel();
        _backdropTimer = Timer(const Duration(milliseconds: 260), () {
          if (!_disposed) showBackdrop(_backdropOf(data) ?? _content?.backdrop);
        });
      },
      onActivateItem: actions.open,
    );
    zone.root.querySelector('.row-title')?.appendChild(span('row-count', '  ${items.length}'));
    return row(key, zone, zones);
  }
}
