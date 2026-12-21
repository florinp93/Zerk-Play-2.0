import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../../lib/ui/core/age_rating.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/title_text.dart';
import '../../../lib/data/series_model.dart';
import '../../../lib/playback/versions.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';
import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';
import 'title_page.dart';

class SeriesPage extends TitlePage {
  SeriesPage(super.s, super.l10n, String seriesId, super.actions, {String? focusEpisodeId, String? seasonId})
      : _m = SeriesModel(s, seriesId),
        super(top: 173) {
    _m.addListener(rebuild);
    rebuild();
    _load(focusEpisodeId: focusEpisodeId, seasonId: seasonId);
  }

  final SeriesModel _m;
  EmbyItem? _opened;

  @override
  List<String> get order => const ['actions', 'seasons', 'episodes', 'cast', 'tags', 'similar'];

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _m.dispose();
  }

  Future<void> _load({String? focusEpisodeId, String? seasonId}) async {
    final episode = await _m.load(focusEpisodeId: focusEpisodeId, seasonId: seasonId);
    if (_m.series == null) return;
    final episodes = zoneMap['episodes'];
    final at = episode == null ? -1 : (_m.currentEpisodes ?? const []).indexWhere((e) => e.id == episode.id);
    if (episodes != null && at >= 0) {
      episodes
        ..index = at
        ..visited = true;
      Nav.focusZone(this, episodes);
    } else if (current == null || current!.count == 0) {
      Nav.focusFirst(this);
    }
  }

  @override
  void resumed() {
    final opened = _opened;
    if (opened == null) return;
    _opened = null;
    _load(focusEpisodeId: opened.id, seasonId: opened.seasonId);
  }

  @override
  void fill(Put put) {
    final series = _m.series;
    if (series == null) {
      final error = _m.error;
      if (error == null) {
        put('loading', '', (_) => loading());
      } else {
        put('error', '$error', (z) => errorView(z, l10n.couldNotLoadShow, error, () {
              _m.error = null;
              rebuild();
              _load();
            }));
      }
      return;
    }
    showBackdrop(s.catalog.backdrop(series, width: 1280));
    final r = _m.ratings;
    final next = _m.nextUp;
    put('title', [series.id, series.communityRating, _m.regularSeasonCount, r?.critics, r?.audience].join('|'),
        (_) => titleBlock(series, ratings: r, meta: [
              SeriesModel.years(l10n, series),
              l10n.seasonCount(_m.regularSeasonCount),
              AgeRating.local(series.officialRating, l10n.localeName),
              if (series.genres.isNotEmpty) series.genres.take(3).join(', '),
            ]));
    if (series.overview != null) put('overview', series.overview!, (_) => el('p', cls: 'details-overview series', text: series.overview));
    if (next != null) {
      put('up-next', next.id, (_) => el('p', cls: 'up-next', text: l10n.upNextEpisode('${next.episodeCode ?? ''}  ${next.name}')));
    }
    put('actions', [series.id, series.isPlayed, next?.id, next?.playbackPositionTicks, s.profiles.inList(series), _m.reportSeason].join('|'),
        (z) => _actions(series, next, z));
    if (_m.seasons.length > 1) {
      put('seasons', [_m.seasonId, s.settings.seasonPosters, for (final season in _m.seasons) '${season.id}${season.isPlayed}${season.unplayedItemCount}'].join('|'),
          _seasons);
    }
    final episodes = _m.currentEpisodes;
    if (episodes == null) {
      put('episodes-loading', '${_m.seasonId}', (_) => _skeleton());
    } else {
      put('episodes', '${_m.seasonId}|${episodes.length}|${episodes.map((e) => '${e.isPlayed}${e.playbackPositionTicks}').join()}',
          (z) => _episodes(episodes, z));
    }
    put('cast', '${series.id}|${series.people.length}', (z) => castRow(series.people, z));
    if (_m.tags.isNotEmpty) put('tags', '${_m.tags.length}', (z) => tagsRow(_m.tags, z));
    if (_m.similar.isNotEmpty) put('similar', '${_m.similar.length}', (z) => similarRow(_m.similar, z));
  }

  void _play(EmbyItem series, EmbyItem? episode, {bool fromStart = false}) {
    UiSounds.play(UiSound.select);
    final pref = s.settings.versionPreferences[series.id];
    final sources = episode?.mediaSources ?? const [];
    final source = sources.isEmpty ? null : pickVersion(sources, preferenceKey: pref);
    actions.play(episode ?? series, start: fromStart ? Duration.zero : null, mediaSourceId: source?.id).then((last) {
      if (last != null && !_disposed && last.isEpisode) _load(focusEpisodeId: last.id, seasonId: last.seasonId);
    });
  }

  web.HTMLElement _actions(EmbyItem series, EmbyItem? next, Zones zones) {
    final playLabel = next == null
        ? l10n.play
        : next.resumePosition != null
            ? l10n.resumeEpisode(next.episodeCode ?? '')
            : l10n.playEpisode(next.episodeCode ?? '');
    final target = _m.problemTarget;
    return actionStrip(zones, [
      (tvButton(Ic.play, playLabel, primary: true), () => _play(series, next)),
      if (next?.resumePosition != null) (tvButton(Ic.replay, l10n.fromBeginning, collapsed: true), () => _play(series, next, fromStart: true)),
      ?myListButton(series),
      if (overviewIsLong(series.overview)) synopsisButton(series.name, series.overview!),
      (
        tvButton(series.isPlayed ? Ic.checkCircle : Ic.checkCircleOutline, series.isPlayed ? l10n.watched : l10n.markWatched),
        () => _m.toggleWatched().then((ok) => ok ? null : UiSounds.play(UiSound.error)),
      ),
      if (canReport && target != null) (tvButton(Ic.reportProblem, l10n.reportProblem, collapsed: true), () => reportProblem(target)),
    ]);
  }

  web.HTMLElement _seasons(Zones zones) {
    final seasons = _m.seasons;
    final posters = s.settings.seasonPosters;
    web.HTMLElement mark(EmbyItem season) => season.isPlayed
        ? icon(Ic.check, cls: 'season-mark')
        : (season.unplayedItemCount ?? 0) > 0
            ? el('span', cls: 'season-mark', text: '${season.unplayedItemCount}')
            : el('span');
    final pills = [
      for (final season in seasons)
        if (posters)
          el('button', cls: 'card poster season-poster${season.id == _m.seasonId ? ' selected' : ''}', children: [
            cards.frame([
              netImage(s.catalog.poster(season, width: 132), titleArt(season.indexNumber == 0 ? l10n.specials : season.name)),
            ]),
            div('season-poster-label', [span('name', season.indexNumber == 0 ? l10n.specials : season.name), mark(season)]),
          ])
            ..tabIndex = -1
        else
          el('button', cls: 'season-pill${season.id == _m.seasonId ? ' selected' : ''}', children: [
            el('span', text: season.indexNumber == 0 ? l10n.specials : season.name),
            mark(season),
          ])
            ..tabIndex = -1,
    ];
    final track = div('strip-track', pills);
    final zone = StripZone(
      pills,
      track: track,
      left: pageLeft,
      onMove: (i) => _m.selectSeason(seasons[i].id),
      onActivate: (_) {
        if (Nav.move(this, Dir.down)) UiSounds.play(UiSound.move);
      },
    );
    zone
      ..index = math.max(0, seasons.indexWhere((x) => x.id == _m.seasonId))
      ..visited = true;
    zones.add(('seasons', zone));
    return div(posters ? 'seasons posters' : 'seasons', [track]);
  }

  web.HTMLElement _skeleton() {
    final boxes = div('skeleton-row');
    for (var i = 0; i < 6; i++) {
      boxes.appendChild(div('skeleton')
        ..px('left', pageLeft + i * (landscapeWidth + cardGap))
        ..px('width', landscapeWidth)
        ..px('height', landscapeWidth * 9 / 16));
    }
    return div('details-row episodes-skeleton', [boxes]);
  }

  web.HTMLElement _episodes(List<EmbyItem> episodes, Zones zones) => row(
      'episodes',
      MediaRowZone(
        title: _m.seasons.length == 1 ? _m.seasons.first.name : l10n.episodes,
        items: episodes,
        cardWidth: landscapeWidth,
        areaHeight: landscapeWidth * 9 / 16 + 110,
        left: pageLeft,
        build: (data, i) {
          final e = data as EmbyItem;
          return cards.landscape(
            e,
            title: episodeListTitle(l10n, e, marksSpecials: episodes.any((o) => o.parentIndexNumber != 0)),
            subtitle: [
              formatRuntime(l10n, e.runtime),
              if (e.hasVersions) l10n.versionCount(e.mediaSources.length),
              if (e.isVirtual && e.premiereDate != null) l10n.airsOn(formatDate(l10n, e.premiereDate!.toLocal())),
            ].whereType<String>().join('  ·  '),
          )..px('top', 12);
        },
        onActivateItem: (data) {
          final e = data as EmbyItem;
          if (e.isVirtual) {
            UiSounds.play(UiSound.bump);
            return;
          }
          _opened = e;
          actions.open(e);
        },
      ),
      zones);
}
