import 'dart:async';

import 'package:web/web.dart' as web;

import '../../../lib/ui/core/age_rating.dart';
import '../../../lib/app/app_services.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/collection_model.dart';
import '../../../lib/data/release_info.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';
import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';
import 'title_page.dart';

const double _cardW = 223;

class CollectionPage extends Page {
  CollectionPage(this.s, this.l10n, EmbyItem collection, this.actions)
      : _m = CollectionModel(s, collection),
        _cards = Cards(s, l10n),
        super(div('page collection-page')) {
    final logo = s.catalog.logo(collection);
    final name = el('div', cls: 'display', text: collection.name);
    root
      ..appendChild(_backdrop)
      ..appendChild(div('collection-header', [
        el('div', cls: 'eyebrow', text: l10n.collectionLabel),
        logo == null ? name : netImage(logo, name, cls: 'collection-logo'),
        _meta,
      ]))
      ..appendChild(_panel)
      ..appendChild(_actionsHost)
      ..appendChild(_timelineHost);
    _showBackdrop(s.catalog.backdrop(collection, width: 1280));
    _m.addListener(_build);
    RequestStatuses.changed.addListener(_buildActions);
    _m.load().then((_) {
      final stops = _m.stops;
      if (stops != null && stops.isNotEmpty) _show(stops.first);
      final timeline = _timeline;
      if (timeline != null) Nav.focusZone(this, timeline);
    });
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final CollectionModel _m;
  final Cards _cards;
  final _backdrop = div('details-backdrop');
  final _meta = div('meta');
  final _panel = div('collection-focus');
  final _actionsHost = div('collection-actions');
  final _timelineHost = div('collection-timeline');
  ElementsZone? _actions;
  MediaRowZone? _timeline;
  Timer? _focusTimer;
  CollectionStop? _shown;
  Uri? _backdropUrl;

  @override
  List<Zone> get zones => [?_actions, ?_timeline];

  @override
  bool get hasRail => false;

  @override
  void dispose() {
    _focusTimer?.cancel();
    RequestStatuses.changed.removeListener(_buildActions);
    _m.dispose();
  }

  void _showBackdrop(Uri? url) {
    if (url == null || url == _backdropUrl) return;
    _backdropUrl = url;
    _backdrop.clear();
    _backdrop
      ..appendChild(img(url, cls: 'drift'))
      ..appendChild(div('scrim dim'));
  }

  void _build() {
    _meta.clear();
    _meta.appendChild(metaLine([l10n.filmsInLibrary(_m.owned), _m.years]));
    _buildActions();
    final stops = _m.stops;
    if (stops == null || _timeline != null) return;
    final timeline = _timeline = MediaRowZone(
      title: '',
      items: stops,
      cardWidth: _cardW,
      gap: 30,
      areaHeight: _cardW * 1.5 + 140,
      left: pageLeft,
      anchor: pageLeft + 260,
      build: (data, i) => _stop(stops, i),
      onFocusItem: (data) {
        _focusTimer?.cancel();
        _focusTimer = Timer(const Duration(milliseconds: 180), () => _show(data as CollectionStop));
      },
      onActivateItem: (data) {
        final stop = data as CollectionStop;
        actions.open(stop.item ?? stop.media!);
      },
    )..live = true;
    _timelineHost.appendChild(timeline.root);
  }

  web.HTMLElement _stop(List<CollectionStop> stops, int i) {
    final stop = stops[i];
    final card = stop.item != null ? _cards.poster(stop.item!, width: _cardW) : _cards.requestPoster(stop.media!, width: _cardW);
    final showYear = i == 0 || stops[i - 1].year != stop.year;
    final line = div('timeline-line');
    if (i == stops.length - 1) line.px('right', _cardW / 2);
    card
      ..appendChild(div('timeline-head', [
        line,
        div('timeline-dot${stop.item == null ? ' missing' : ''}'),
        if (showYear) el('div', cls: 'timeline-year', text: stop.year == 9999 ? l10n.tba : '${stop.year}'),
      ]))
      ..px('top', 70);
    return card;
  }

  void _buildActions() {
    final hadFocus = _actions != null && current == _actions;
    final index = _actions?.index ?? 0;
    _actionsHost.clear();
    final buttons = <web.HTMLElement>[tvButton(Ic.play, l10n.watchInOrder, primary: true)];
    if (s.seerr != null && _m.hasMissing) {
      final missing = _m.requestable.length;
      buttons.add(tvButton(
        missing == 0 && !_m.requesting ? Ic.check : Ic.add,
        _m.requesting
            ? l10n.requesting
            : missing == 0
                ? l10n.statusRequested
                : l10n.requestAllMissing(missing),
      )..classList.add('request'));
    }
    for (final b in buttons) {
      _actionsHost.appendChild(b);
    }
    final zone = _actions = ElementsZone(buttons, onActivate: (i) => i == 0 ? _playInOrder() : _requestAll());
    zone
      ..index = index.clamp(0, buttons.length - 1)
      ..visited = true;
    if (hadFocus) {
      current = null;
      Nav.focusZone(this, zone);
    }
  }

  void _playInOrder() {
    final first = _m.firstToPlay;
    if (first == null) {
      UiSounds.play(UiSound.bump);
      return;
    }
    UiSounds.play(UiSound.select);
    actions.play(first);
  }

  Future<void> _requestAll() async {
    if (_m.requestable.isEmpty) {
      UiSounds.play(UiSound.bump);
      return;
    }
    final r = await _m.requestAll();
    if (r == null) return;
    final e = r.error;
    final error = e == null ? null : e is SeerrException ? (e.status == 403 ? l10n.requestNotAllowed : e.message) : '$e';
    UiSounds.play(error == null ? UiSound.select : UiSound.error);
    final result = error == null ? l10n.requestedAllMessage(r.done) : l10n.requestedSomeMessage(r.done, r.total, error);
    actions.toast(r.waiting == 0 ? result : '$result ${l10n.requestedNotOut(r.waiting)}');
  }

  void _show(CollectionStop stop) {
    if (stop == _shown) return;
    _shown = stop;
    final item = stop.item;
    final media = stop.media;
    _showBackdrop(item != null ? (s.catalog.backdrop(item, width: 1280) ?? _backdropUrl) : media?.backdrop() ?? _backdropUrl);
    final rating = item?.communityRating ?? media?.voteAverage ?? 0;
    final overview = item?.overview ?? media?.overview;
    _panel.clear();
    _panel.appendChild(div('collection-film', [
      if (media != null) _requestState(media),
      el('div', cls: 'headline single', text: item?.name ?? media!.title),
      metaLine([
        stop.year == 9999 ? l10n.tba : '${stop.year}',
        if (item != null) formatRuntime(l10n, item.runtime),
        AgeRating.local(item?.officialRating, l10n.localeName),
        if (item != null && item.isPlayed) l10n.watched,
      ], leading: [if (rating > 0 && s.settings.showsRating(RatingSource.community)) ratingPill(rating)]),
      if (overview != null) el('p', cls: 'collection-overview', text: overview),
    ]));
  }

  web.HTMLElement _requestState(SeerrMedia media) {
    final availability = RequestStatuses.of(media);
    final release = ReleaseInfos.of(media);
    final requested = availability == Availability.pending || availability == Availability.processing;
    final note = releaseNote(l10n, release, requested: requested);
    final (label, color) = requestStatusLabel(l10n, availability, release: release);
    return div('collection-request', [
      div('', [
        requested
            ? pill(label, color: color, textColor: 'var(--background)')
            : pill(l10n.notInLibraryBadge, color: 'var(--request)', textColor: 'var(--background)'),
        if (release?.notOut ?? false) releasePill(l10n, release),
      ]),
      if (note != null) el('div', cls: 'release-note', text: note),
    ]);
  }
}
