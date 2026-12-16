import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';
import 'details_model.dart';
import 'recommendations.dart';
import 'seerr_api.dart';
import 'title_ratings.dart';
import 'title_tags.dart';

final class SeriesModel extends ChangeNotifier {
  SeriesModel(this._s, this.seriesId);

  final AppServices _s;
  final String seriesId;

  EmbyItem? series;
  List<EmbyItem> seasons = const [];
  final episodes = <String, List<EmbyItem>>{};
  String? seasonId;
  EmbyItem? nextUp;
  MixedItems similar = const [];
  List<TitleTag> tags = const [];
  TitleRatings? ratings;
  Object? error;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  List<EmbyItem>? get currentEpisodes => seasonId == null ? null : episodes[seasonId];

  int get regularSeasonCount => seasons.where((s) => (s.indexNumber ?? 1) > 0).length;

  int? get reportSeason => seasons.where((s) => s.id == seasonId).firstOrNull?.indexNumber;

  EmbyItem? get selectedSeason => seasons.where((s) => s.id == seasonId).firstOrNull;

  Future<EmbyItem?> load({String? focusEpisodeId, String? seasonId}) async {
    final c = _s.catalog;
    try {
      final results = await Future.wait([
        c.item(seriesId),
        c.seasons(seriesId),
        c.seriesNext(seriesId),
      ]);
      if (_disposed) return null;
      final series = results[0] as EmbyItem;
      final seasons = orderSeasons(results[1] as List<EmbyItem>);
      final nextUp = results[2] as EmbyItem?;

      String? focusSeason = seasonId;
      EmbyItem? focusEpisode;
      if (focusEpisodeId != null) {
        focusEpisode = await c.item(focusEpisodeId);
        focusSeason ??= focusEpisode.seasonId;
      }
      focusSeason ??= nextUp?.seasonId ??
          seasons.where((s) => (s.unplayedItemCount ?? 0) > 0 && (s.indexNumber ?? 0) > 0).firstOrNull?.id ??
          seasons.firstOrNull?.id;

      this.series = series;
      this.seasons = seasons;
      this.nextUp = nextUp;
      this.seasonId = focusSeason;
      error = null;
      episodes.clear();
      _changed();
      if (focusSeason != null) await loadEpisodes(focusSeason);
      if (_disposed) return null;
      final tmdbId = series.tmdbId;
      if (tmdbId != null) {
        _s.titleTags?.of(tmdbId, SeerrMediaType.tv).then((v) {
          tags = v;
          _changed();
        });
      }
      itemRatings(_s, series).then((v) {
        ratings = v;
        _changed();
      }).catchError((Object e) {
        debugPrint('[series] ratings of ${series.id}: $e');
      });
      final animated = RecommendationFilter.isAnimated(series);
      _s.recommender.moreLikeThis(embyId: series.id, tmdbId: tmdbId, type: SeerrMediaType.tv, animated: animated).then((v) {
        similar = v;
        _changed();
      }).catchError((Object e) {
        debugPrint('[series] more like ${series.id}: $e');
      });
      return focusEpisode;
    } catch (e) {
      error = e;
      _changed();
      return null;
    }
  }

  static List<EmbyItem> orderSeasons(List<EmbyItem> seasons) {
    final regular = seasons.where((s) => (s.indexNumber ?? 1) > 0).toList()
      ..sort((a, b) => (a.indexNumber ?? 0).compareTo(b.indexNumber ?? 0));
    return [...regular, ...seasons.where((s) => s.indexNumber == 0)];
  }

  Future<void> loadEpisodes(String seasonId) async {
    if (episodes.containsKey(seasonId)) return;
    final eps = await _s.catalog.episodes(seriesId, seasonId: seasonId);
    episodes[seasonId] = eps;
    _changed();
  }

  void selectSeason(String id) {
    if (id == seasonId) return;
    seasonId = id;
    _changed();
    loadEpisodes(id);
  }

  Future<EmbyItem?> mainEpisode() async {
    final next = nextUp;
    if (next != null) return next;
    final first = seasons.firstOrNull;
    if (first == null) return null;
    await loadEpisodes(first.id);
    return episodes[first.id]?.where((e) => e.isPlayable).firstOrNull;
  }

  Future<bool> toggleWatched() async {
    final series = this.series!;
    try {
      await _s.catalog.setPlayed(series.id, !series.isPlayed);
      _s.markLibraryChanged();
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> toggleFavorite() async {
    final series = this.series!;
    try {
      await _s.catalog.setFavorite(series.id, !series.isFavorite);
      this.series = series.copyWithUserData(isFavorite: !series.isFavorite);
      _s.markLibraryChanged();
      _changed();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> toggleSeasonWatched() async {
    final season = selectedSeason;
    if (season == null) return false;
    try {
      await _s.catalog.setPlayed(season.id, !season.isPlayed);
      _s.markLibraryChanged();
      episodes.remove(season.id);
      await load(seasonId: season.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  ProblemTarget? get problemTarget {
    final series = this.series;
    final tmdb = series?.tmdbId;
    final season = reportSeason;
    if (series == null || tmdb == null || season == null) return null;
    final tvdb = int.tryParse(series.providerIds['Tvdb'] ?? series.providerIds['tvdb'] ?? '');
    return (title: series.name, tmdbId: tmdb, season: season, tvdbId: tvdb);
  }

  static String? years(L10n l10n, EmbyItem s) {
    final start = s.productionYear;
    if (start == null) return null;
    if (s.status == 'Continuing') return l10n.yearsToPresent(start);
    final end = s.endDate?.year;
    return end == null || end == start ? '$start' : '$start – $end';
  }
}
