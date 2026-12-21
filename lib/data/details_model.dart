import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import '../core/emby/models/media_source.dart';
import '../playback/player_settings.dart';
import '../playback/track_policy.dart';
import '../playback/versions.dart';
import 'folders_api.dart';
import 'recommendations.dart';
import 'seerr_api.dart';
import 'title_ratings.dart';
import 'title_tags.dart';

typedef CollectionOf = ({EmbyItem collection, List<EmbyItem> films, int? total});

typedef ProblemTarget = ({String title, int tmdbId, int? season, int? tvdbId});

Future<TitleRatings?> itemRatings(AppServices s, EmbyItem item) async {
  final seriesId = item.seriesId;
  if (!item.isEpisode && !item.isSeason || seriesId == null) {
    final id = item.tmdbId;
    return id == null ? null : s.titleRatings(id, tv: item.isSeries);
  }
  final id = (await s.catalog.seriesTmdbIds({seriesId}))[seriesId];
  return id == null ? null : s.titleRatings(id, tv: true);
}

final class DetailsModel extends ChangeNotifier {
  DetailsModel(this._s, {EmbyItem? initial}) : item = initial;

  final AppServices _s;

  EmbyItem? item;
  Object? error;
  MediaSourceInfo? source;
  int? audio;
  int? subtitle;
  bool _tracksTouched = false;
  PlayerSettings player = const PlayerSettings();
  MixedItems similar = const [];
  List<TitleTag> tags = const [];
  List<EmbyItem> siblings = const [];
  List<ChapterInfo> chapters = const [];
  List<EmbyItem> specials = const [];
  TitleRatings? ratings;
  CollectionOf? collection;
  List<SeerrMedia> collectionRequestable = const [];
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<EmbyItem?> load(String id) async {
    final s = _s;
    try {
      final results = await Future.wait([s.catalog.item(id), PlayerSettings.load()]);
      final item = results[0] as EmbyItem;
      player = results[1] as PlayerSettings;
      debugPrint('[details] ${item.type} "${item.name}" (${item.id}): resume ${item.resumePosition ?? 'none'}, '
          'played ${item.isPlayed}, ${item.mediaSources.length} version(s), tmdb ${item.tmdbId ?? '-'}');
      if (_disposed) return null;
      this.item = item;
      error = null;
      selectSource(_preferredSource(item));
      _changed();
      s.playback.chapters(item, fetch: false).then((v) {
        if (this.item?.id != item.id) return;
        chapters = v;
        _changed();
      }).catchError((Object e) {
        debugPrint('[details] chapters of ${item.id}: $e');
      });
      _loadExtras(item);
      specials = const [];
      if (s.settings.foldersView && (item.isMovie || item.isSeries)) {
        specialFeatures(s, item.id).then((v) {
          if (this.item?.id != item.id) return;
          specials = v;
          _changed();
        }).catchError((Object e) {
          debugPrint('[details] special features of ${item.id}: $e');
        });
      }
      itemRatings(s, item).then((v) {
        if (this.item?.id != item.id) return;
        ratings = v;
        _changed();
      }).catchError((Object e) {
        debugPrint('[details] ratings of ${item.id}: $e');
      });
      if (item.isMovie) {
        s.catalog.collectionOf(item).then((v) {
          debugPrint('[details] collection of ${item.name}: ${v == null ? 'none' : '${v.collection.name} (${v.films.length} films)'}');
          collection = v;
          _changed();
          final cid = v?.collection.tmdbId;
          final seerr = s.seerr;
          if (v == null || cid == null || seerr == null) return;
          seerr.collectionParts(cid).then((parts) {
            final owned = {for (final f in v.films) ?f.tmdbId};
            collectionRequestable = [for (final p in parts) if (!owned.contains(p.tmdbId) && !p.availability.isOnServer) p];
            _changed();
          }).catchError((Object e) {
            debugPrint('[details] collection parts of $cid: $e');
          });
        }).catchError((Object e) {
          debugPrint('[details] collection of ${item.id}: $e');
        });
      }
      if (item.isEpisode && item.seriesId != null) {
        s.catalog.episodes(item.seriesId!, seasonId: item.seasonId).then((v) {
          siblings = s.settings.newestFirst(item.seriesId!) ? v.reversed.toList() : v;
          _changed();
        }).catchError((_) {});
      }
      return item;
    } catch (e) {
      debugPrint('[details] loading $id failed: $e');
      error = e;
      _changed();
      return null;
    }
  }

  Future<void> _loadExtras(EmbyItem item) async {
    final s = _s;
    var title = item;
    if (item.isEpisode && item.seriesId != null) {
      try {
        title = await s.catalog.item(item.seriesId!);
      } catch (_) {
        return;
      }
    }
    final type = title.isSeries ? SeerrMediaType.tv : SeerrMediaType.movie;
    final tmdbId = title.tmdbId;
    if (tmdbId != null) {
      s.titleTags?.of(tmdbId, type).then((v) {
        tags = v;
        _changed();
      });
    }
    final animated = RecommendationFilter.isAnimated(title);
    s.recommender.moreLikeThis(embyId: title.id, tmdbId: tmdbId, type: type, animated: animated).then((v) {
      similar = v;
      _changed();
    }).catchError((Object e) {
      debugPrint('[details] more like ${title.id}: $e');
    });
  }

  String _prefScope(EmbyItem i) => i.seriesId ?? i.id;

  MediaSourceInfo? _preferredSource(EmbyItem item) {
    if (item.mediaSources.isEmpty) return null;
    final pref = _s.settings.versionPreferences[_prefScope(item)];
    return pickVersion(item.mediaSources, preferenceKey: pref);
  }

  void selectSource(MediaSourceInfo? next) {
    final previous = source;
    source = next;
    if (next == null) return;
    if (previous != null && _tracksTouched) {
      final oldAudio = audio == null ? null : previous.streamByIndex(audio!);
      final oldSub = subtitle == null ? null : previous.streamByIndex(subtitle!);
      final policy = TrackPolicy.choose(next, player);
      audio = TrackMatcher.match(oldAudio, next.audioStreams)?.index ?? policy.audioIndex;
      subtitle = oldSub == null ? null : (TrackMatcher.match(oldSub, next.subtitleStreams)?.index ?? policy.subtitleIndex);
    } else {
      final policy = TrackPolicy.choose(next, player);
      audio = policy.audioIndex;
      subtitle = policy.subtitleIndex;
    }
  }

  Future<void> chooseVersion(MediaSourceInfo chosen) async {
    final item = this.item!;
    selectSource(chosen);
    _changed();
    final s = _s;
    final prefs = Map<String, String>.from(s.settings.versionPreferences)..[_prefScope(item)] = VersionInfo(chosen).preferenceKey;
    await s.updateSettings(s.settings.copyWith(versionPreferences: prefs));
  }

  void chooseAudio(int index) {
    audio = index;
    _tracksTouched = true;
    _changed();
  }

  void chooseSubtitle(int? index) {
    subtitle = index;
    _tracksTouched = true;
    _changed();
  }

  Future<bool> toggleWatched() async {
    final item = this.item!;
    try {
      await _s.catalog.setPlayed(item.id, !item.isPlayed);
      this.item = item.copyWithUserData(isPlayed: !item.isPlayed, playbackPositionTicks: 0);
      _changed();
      _s.markLibraryChanged();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> toggleFavorite() async {
    final item = this.item!;
    try {
      await _s.catalog.setFavorite(item.id, !item.isFavorite);
      this.item = item.copyWithUserData(isFavorite: !item.isFavorite);
      _changed();
      _s.markLibraryChanged();
      return true;
    } catch (_) {
      return false;
    }
  }

  bool get canReport {
    final item = this.item;
    return item != null && (item.isMovie ? item.tmdbId != null : item.isEpisode && item.parentIndexNumber != null);
  }

  Future<ProblemTarget?> problemTarget() async {
    final item = this.item!;
    if (item.isMovie) {
      final tmdb = item.tmdbId;
      return tmdb == null ? null : (title: item.name, tmdbId: tmdb, season: null, tvdbId: null);
    }
    final season = item.parentIndexNumber;
    if (item.seriesId == null || season == null) return null;
    final series = await _s.catalog.item(item.seriesId!);
    final tmdb = series.tmdbId;
    if (tmdb == null) return null;
    final tvdb = int.tryParse(series.providerIds['Tvdb'] ?? series.providerIds['tvdb'] ?? '');
    return (title: series.name, tmdbId: tmdb, season: season, tvdbId: tvdb);
  }
}
