import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/app/notifications.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../dom.dart';
import '../icons.dart';
import '../nav.dart';
import 'title_page.dart';

class NotificationsPage extends Page {
  NotificationsPage(this.s, this.l10n, this.actions) : super(div('page notices')) {
    root.appendChild(div('notices-viewport', [_track]));
    HubNotices.items.addListener(_render);
    _render();
    _refresh();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final _track = div('notices-track');
  Set<String> _fresh = const {};
  bool _loading = true;
  bool _disposed = false;
  ElementsZone? _zone;
  List<HubNotice> _items = const [];

  @override
  List<Zone> get zones => [?_zone];

  @override
  void dispose() {
    _disposed = true;
    HubNotices.items.removeListener(_render);
  }

  Future<void> _refresh() async {
    if (s.isSignedIn) {
      await HubNotices.refresh(token: s.janus.session.accessToken, userId: s.janus.session.userId, force: true);
    }
    if (_disposed) return;
    _loading = false;
    _fresh = {for (final n in HubNotices.items.value) if (HubNotices.isUnread(n)) n.id};
    _render();
    await HubNotices.markAllRead();
  }

  static int _icon(HubNoticeKind k) => switch (k) {
        HubNoticeKind.announcement => Ic.campaign,
        HubNoticeKind.available => Ic.downloadDone,
        HubNoticeKind.episode => Ic.fiberNew,
      };

  String _kind(HubNoticeKind k) => switch (k) {
        HubNoticeKind.announcement => l10n.notificationAnnouncement,
        HubNoticeKind.available => l10n.notificationAvailable,
        HubNoticeKind.episode => l10n.notificationEpisode,
      };

  void _render() {
    final items = _items = HubNotices.items.value;
    final old = _zone;
    _track.clear();
    _track
      ..appendChild(el('h1', cls: 'headline', text: l10n.notifications))
      ..appendChild(el('p', cls: 'body notices-hint', text: l10n.notificationsHint));
    if (!_loading && items.isEmpty) _track.appendChild(el('p', cls: 'body', text: l10n.notificationsEmpty));
    final rows = <web.HTMLElement>[];
    for (final n in items) {
      final when = n.at == null ? '' : DateFormat.yMMMd(l10n.localeName).format(n.at!);
      final opens = n.itemId != null || n.tmdbId != null;
      final row = el('button', cls: 'notice${_fresh.contains(n.id) ? ' fresh' : ''}', children: [
        icon(_icon(n.kind), cls: 'notice-icon'),
        div('notice-text', [
          el('div', cls: 'notice-kind', text: [_kind(n.kind), if (when.isNotEmpty) when].join('  ·  ')),
          el('div', cls: 'notice-title', text: n.title),
          if (n.text.isNotEmpty) el('div', cls: 'notice-body', text: n.text),
        ]),
        if (opens) icon(Ic.chevronRight, cls: 'notice-chevron'),
      ])
        ..tabIndex = -1;
      rows.add(row);
      _track.appendChild(row);
    }
    final zone = _zone = ElementsZone(rows, vertical: true, onMove: _reveal, onActivate: (i) => _open(_items[i]));
    if (old != null && rows.isNotEmpty) {
      zone
        ..index = math.min(old.index, rows.length - 1)
        ..visited = old.visited;
    }
    if (current == old) current = null;
    if (active && rows.isNotEmpty) Nav.focusZone(this, zone);
  }

  void _reveal(int i) {
    final rows = _zone?.elements ?? const [];
    if (i >= rows.length) return;
    final top = rows[i].offsetTop;
    _track.moveTo(0, -math.max(0, top - 420).toDouble());
  }

  Future<void> _open(HubNotice n) async {
    if (n.itemId == null && n.tmdbId == null) return UiSounds.play(UiSound.bump);
    UiSounds.play(UiSound.select);
    try {
      final item = switch (n) {
        HubNotice(itemId: final id?) => await s.catalog.item(id),
        HubNotice(tmdbId: final id?) => await s.catalog.byTmdbId(id, series: n.tmdbType == 'tv'),
        _ => null,
      };
      if (item != null && !_disposed) actions.open(item);
    } catch (e) {
      print('[notices] open ${n.id}: $e');
    }
  }
}
