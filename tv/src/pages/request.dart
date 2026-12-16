import 'package:web/web.dart' as web;

import '../../../lib/app/app_settings.dart';
import '../../../lib/data/release_info.dart';
import '../../../lib/data/request_model.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/data/title_ratings.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';
import '../icons.dart';
import '../nav.dart';
import '../widgets.dart';
import 'title_page.dart';

class RequestPage extends TitlePage {
  RequestPage(super.s, super.l10n, SeerrMedia media, super.actions) : super(top: 173) {
    _m = RequestModel(s, media, l10n: () => l10n);
    _m.addListener(rebuild);
    RequestStatuses.changed.addListener(rebuild);
    ReleaseInfos.changed.addListener(rebuild);
    s.titleRatings(media.tmdbId, tv: media.isTv).then((r) {
      _ratings = r;
      rebuild();
    }, onError: (Object _) {});
    rebuild();
    _m.start();
    Nav.focusFirst(this);
  }

  late final RequestModel _m;
  TitleRatings? _ratings;

  @override
  List<String> get order => const ['actions', 'seasons', 'tags', 'similar'];

  @override
  void dispose() {
    RequestStatuses.changed.removeListener(rebuild);
    ReleaseInfos.changed.removeListener(rebuild);
    _m.dispose();
  }

  @override
  void fill(Put put) {
    final m = _m.media;
    showBackdrop(m.backdrop());
    final release = ReleaseInfos.of(m);
    final availability = RequestStatuses.of(m);
    put(
        'header',
        [
          m.key, m.title, m.overview, m.tagline, m.runtimeMinutes, availability, release?.stage, _ratings?.critics,
          _m.libraryItem?.id, _m.busy, _m.selectedSeasons.length, _m.canRequest, _m.qualities.length, _m.shownQuality?.profileName,
          _m.message, s.profiles.inList(_m.libraryItem ?? m),
        ].join('|'),
        _header);
    final seasons = m.seasons.where((x) => x.number > 0).toList();
    if (m.isTv && seasons.isNotEmpty) {
      put('seasons', [for (final x in seasons) '${x.number}${x.availability}${_m.selectedSeasons.contains(x.number)}'].join('|'),
          (z) => _seasons(seasons, z));
    }
    if (_m.tags.isNotEmpty) put('tags', '${_m.tags.length}', (z) => tagsRow(_m.tags, z));
    if (_m.similar.isNotEmpty) put('similar', '${_m.similar.length}', (z) => similarRow(_m.similar, z));
  }

  web.HTMLElement _header(Zones zones) {
    final m = _m.media;
    final release = ReleaseInfos.of(m);
    final (statusLabel, statusColor) = requestStatusLabel(l10n, m.availability, release: release);
    final note = releaseNote(l10n, release, requested: _m.requested);
    final r = _ratings;
    final critics = r?.critics, audience = r?.audience;
    final lib = _m.libraryItem;
    final canRequest = _m.canRequest;
    final list = _listButton(lib ?? m);
    final strip = actionStrip(zones, [
      if (lib != null) (tvButton(Ic.playCircle, l10n.openInLibrary, primary: true), () => actions.replace(lib)),
      if (canRequest)
        (
          tvButton(
              Ic.addCircleFilled,
              _m.busy
                  ? l10n.requesting
                  : m.isTv
                      ? l10n.requestSeasons(_m.selectedSeasons.length)
                      : l10n.request)
            ..classList.add('request'),
          _request,
        ),
      if (canRequest && _m.qualities.length > 1)
        (tvButton(Ic.tune, l10n.requestQuality(_m.shownQuality?.profileName ?? l10n.qualityDefault)), _chooseQuality),
      if (!canRequest && lib == null) (tvButton(Ic.schedule, statusLabel), () => UiSounds.play(UiSound.bump)),
      ?list,
    ], left: 0);
    return div('request-header', [
      div('request-poster', [netImage(m.poster(width: 500), titleArt(m.title))]),
      div('request-info', [
        div('request-status', [
          pill(statusLabel, color: statusColor, textColor: 'var(--background)'),
          if (release?.notOut ?? false) releasePill(l10n, release),
          el('span', cls: 'meta-inline', text: m.isTv ? l10n.series : l10n.movie),
        ]),
        el('div', cls: 'display request-title', text: m.title),
        metaLine([
          m.year?.toString(),
          if (m.runtimeMinutes != null) formatRuntime(l10n, Duration(minutes: m.runtimeMinutes!)),
          if (m.genres.isNotEmpty) m.genres.take(3).join(', '),
        ], leading: [
          if ((m.voteAverage ?? 0) > 0 && s.settings.showsRating(RatingSource.community)) ratingPill(m.voteAverage!),
        ])
          ..appendChild(el('span', cls: 'critic-scores', children: [
            if (critics != null) el('span', cls: 'score', children: [tomato(fresh: r!.fresh, certified: r.certified), el('span', text: '$critics%')]),
            if (audience != null) el('span', cls: 'score', children: [icon(Ic.people, cls: 'audience'), el('span', text: '$audience%')]),
          ])),
        if (note != null) div('request-note', [icon(Ic.info), el('span', text: note)]),
        if (m.tagline != null && m.tagline!.isNotEmpty) el('p', cls: 'request-tagline', text: m.tagline),
        if (m.overview != null) el('p', cls: 'request-overview', text: m.overview),
        strip,
        if (_m.message != null) el('p', cls: 'request-message${_m.messageIsError ? ' error' : ''}', text: _m.message),
      ]),
    ]);
  }

  Action? _listButton(Object item) {
    final profiles = s.profiles;
    if (profiles.profile == null || !profiles.canList(item)) return null;
    return (
      tvButton(profiles.inList(item) ? Ic.check : Ic.add, l10n.myList),
      () async {
        final listed = profiles.inList(item);
        try {
          await profiles.toggle(item);
          actions.toast(listed ? l10n.myListRemoved : l10n.myListAdded);
          rebuild();
        } catch (_) {
          UiSounds.play(UiSound.error);
          actions.toast(l10n.profileSaveFailed);
        }
      },
    );
  }

  Future<void> _request() async {
    if (!await _m.request() && _m.messageIsError) UiSounds.play(UiSound.error);
  }

  void _chooseQuality() {
    final current = _m.shownQuality;
    panel<SeerrQuality>(l10n.qualityProfile, [
      for (final q in _m.qualities)
        PanelOption(value: q, title: q.profileName, subtitle: q.is4k ? '${q.serverName}  ·  4K' : q.serverName, selected: q == current),
    ], _m.chooseQuality);
  }

  web.HTMLElement _seasons(List<SeerrSeason> seasons, Zones zones) {
    final chips = [
      for (final season in seasons)
        () {
          final locked = season.availability != Availability.none;
          final selected = _m.selectedSeasons.contains(season.number);
          final (status, color) = requestStatusLabel(l10n, season.availability);
          return el('button', cls: 'season-chip${selected ? ' selected' : ''}${locked ? ' locked' : ''}', children: [
            icon(locked ? Ic.lock : (selected ? Ic.checkBox : Ic.checkBoxBlank)),
            div('chip-text', [
              el('div', cls: 'chip-title', text: season.name ?? l10n.seasonNumber(season.number)),
              el('div',
                  cls: 'chip-sub',
                  text: locked ? status : (season.episodeCount == null ? l10n.episodes : l10n.episodeCount(season.episodeCount!)))
                ..style.color = locked ? color : '',
            ]),
          ])
            ..tabIndex = -1;
        }(),
    ];
    final zone = GridZone(chips, columns: 6, onActivate: (i) {
      final season = seasons[i];
      if (season.availability != Availability.none) {
        UiSounds.play(UiSound.bump);
        return;
      }
      UiSounds.play(UiSound.select);
      _m.toggleSeason(season.number);
    });
    zones.add(('seasons', zone));
    return div('request-seasons', [el('h2', cls: 'row-title static', text: l10n.seasons), div('season-grid', chips)]);
  }
}
