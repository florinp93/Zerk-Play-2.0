import 'package:flutter/foundation.dart';

import '../core/emby/models/emby_item.dart';
import 'catalog_api.dart' show ServerLibrary;
import 'libraries.dart';

enum AnimeVerdict { yes, no, unclear }

final class AnimeCandidate {
  const AnimeCandidate({
    required this.id,
    required this.series,
    this.genres = const {},
    this.tags = const {},
    this.providers = const {},
    this.countries = const {},
    this.tmdbId,
    this.inAnimeLibrary = false,
  });

  final String id;
  final bool series;
  final Set<String> genres;
  final Set<String> tags;
  final Set<String> providers;
  final Set<String> countries;
  final int? tmdbId;
  final bool inAnimeLibrary;

  String? get tmdbKey => tmdbId == null ? null : '${series ? 'tv' : 'movie'}:$tmdbId';

  static Set<String> _names(Object? raw) => {
        if (raw is List)
          for (final e in raw)
            if ((e is Map ? e['Name'] : e) case final String name when name.trim().isNotEmpty) name.trim().toLowerCase(),
      };

  static AnimeCandidate? fromJson(Object? raw, {bool inAnimeLibrary = false}) {
    if (raw is! Map || raw['Id'] is! String) return null;
    final type = raw['Type'];
    if (type != 'Series' && type != 'Movie') return null;
    final ids = raw['ProviderIds'] is Map ? raw['ProviderIds'] as Map : const {};
    final providers = <String, String>{
      for (final e in ids.entries)
        if ('${e.value ?? ''}'.trim().isNotEmpty) '${e.key}'.toLowerCase(): '${e.value}'.trim(),
    };
    return AnimeCandidate(
      id: raw['Id'] as String,
      series: type == 'Series',
      genres: {..._names(raw['Genres']), ..._names(raw['GenreItems'])},
      tags: {..._names(raw['Tags']), ..._names(raw['TagItems'])},
      providers: providers.keys.toSet(),
      countries: _names(raw['ProductionLocations']),
      tmdbId: int.tryParse(providers['tmdb'] ?? ''),
      inAnimeLibrary: inAnimeLibrary || AnimeRules.folderNamed(raw['Path'] is String ? raw['Path'] as String : null),
    );
  }
}

abstract final class AnimeRules {
  static const yesTag = 'anime';
  static const noTag = 'not-anime';
  static const tmdbKeyword = 210024;

  static const _animeGenres = {'anime', 'animé', 'アニメ'};

  static const _animation = {'zeichentrick', 'анимация', 'мультфильм', 'アニメーション', '动画', '動畫', '애니메이션'};

  static bool isAnimation(String genre) => genre.startsWith('anim') || _animation.contains(genre);

  static bool isAnimeGenre(String genre) => _animeGenres.contains(genre);

  static const _providers = {'anidb', 'anilist', 'myanimelist', 'mal', 'kitsu', 'anisearch', 'animeplanet', 'livechart'};

  static const _japan = {'japan', 'jp', 'jpn', 'japonia', 'japón', 'japon', 'giappone', 'japão', 'japao', 'япония', '日本'};

  static final _libraryName = RegExp(r'anim[eé]s?(?![a-z])|アニメ', caseSensitive: false);

  static final _year = RegExp(r'\b(19|20)\d\d\b');

  static bool libraryNamed(String name) => _libraryName.hasMatch(name);

  static bool folderNamed(String? path) {
    if (path == null) return false;
    final parts = path.split(RegExp(r'[\\/]+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return false;
    return parts.take(parts.length - 1).any((p) => libraryNamed(p) && !_year.hasMatch(p));
  }

  static AnimeVerdict judge(AnimeCandidate c) {
    if (c.tags.contains(noTag)) return AnimeVerdict.no;
    if (c.tags.contains(yesTag) || c.inAnimeLibrary) return AnimeVerdict.yes;
    if (c.genres.any(isAnimeGenre) || c.providers.any(_providers.contains)) return AnimeVerdict.yes;
    if (!c.genres.any(isAnimation)) return AnimeVerdict.no;
    if (!c.countries.any(_japan.contains)) return c.countries.isEmpty ? AnimeVerdict.unclear : AnimeVerdict.no;
    return c.countries.every(_japan.contains) ? AnimeVerdict.yes : AnimeVerdict.unclear;
  }

  static bool tmdbSays(Map<String, dynamic> details) {
    final keywords = details['keywords'] is Map ? details['keywords'] as Map : const {};
    final listed = (keywords['results'] ?? keywords['keywords']) as List? ?? const [];
    if (listed.any((k) => k is Map && k['id'] == tmdbKeyword)) return true;
    final animated = (details['genres'] as List? ?? const []).any((g) => g is Map && g['id'] == 16);
    if (!animated) return false;
    if (details['original_language'] == 'ja') return true;
    return (details['origin_country'] as List? ?? const []).contains('JP') && details['original_language'] == null;
  }
}

final class AnimeIndex {
  const AnimeIndex({this.series = const {}, this.movies = const {}});

  static const empty = AnimeIndex();
  static const minTitles = 5;

  final Set<String> series;
  final Set<String> movies;

  int get total => series.length + movies.length;

  bool get shown => total >= minTitles;

  List<String> get ids => [...series, ...movies];

  bool has(EmbyItem item) =>
      series.contains(item.id) || movies.contains(item.id) || (item.seriesId != null && series.contains(item.seriesId));

  Map<String, Object> toJson() => {'series': series.toList(), 'movies': movies.toList()};

  static AnimeIndex fromJson(Object? raw) {
    if (raw is! Map) return empty;
    Set<String> ids(Object? v) => {if (v is List) for (final e in v) if (e is String) e};
    return AnimeIndex(series: ids(raw['series']), movies: ids(raw['movies']));
  }

  @override
  bool operator ==(Object other) =>
      other is AnimeIndex && setEquals(other.series, series) && setEquals(other.movies, movies);

  @override
  int get hashCode => Object.hash(series.length, movies.length);
}

final class AnimeFinder {
  AnimeFinder({required this.scan, this.tmdbDetails, Map<String, bool>? known, this.width = 6}) : known = known ?? {};

  final Future<List<Map<String, dynamic>>> Function(String libraryId) scan;

  final Future<Map<String, dynamic>?> Function(bool series, int tmdbId)? tmdbDetails;

  final Map<String, bool> known;

  final int width;

  int looked = 0;

  Future<AnimeIndex> find(List<ServerLibrary> libraries) async {
    final scanned = [for (final l in libraries) if (Libraries.hasLatest(l)) l];
    final lists = await Future.wait([
      for (final l in scanned)
        scan(l.id).then((items) {
          final named = AnimeRules.libraryNamed(l.name);
          return [for (final raw in items) ?AnimeCandidate.fromJson(raw, inAnimeLibrary: named)];
        }),
    ]);
    final verdicts = <String, AnimeVerdict>{};
    final byId = <String, AnimeCandidate>{};
    for (final c in lists.expand((l) => l)) {
      final verdict = AnimeRules.judge(c);
      final before = verdicts[c.id];
      if (before == AnimeVerdict.yes && !c.tags.contains(AnimeRules.noTag)) continue;
      verdicts[c.id] = verdict;
      byId[c.id] = c;
    }
    final unclear = [for (final e in verdicts.entries) if (e.value == AnimeVerdict.unclear) byId[e.key]!];
    final fetch = tmdbDetails;
    final pending = <AnimeCandidate>[];
    for (final c in unclear) {
      final key = c.tmdbKey;
      if (key == null) continue;
      final cached = known[key];
      if (cached != null) {
        verdicts[c.id] = cached ? AnimeVerdict.yes : AnimeVerdict.no;
      } else if (fetch != null) {
        pending.add(c);
      }
    }
    var next = 0;
    Future<void> worker() async {
      while (next < pending.length) {
        final c = pending[next++];
        try {
          final details = await fetch!(c.series, c.tmdbId!);
          looked++;
          final anime = details != null && AnimeRules.tmdbSays(details);
          known[c.tmdbKey!] = anime;
          verdicts[c.id] = anime ? AnimeVerdict.yes : AnimeVerdict.no;
        } catch (e) {
          debugPrint('[anime] tmdb ${c.tmdbKey}: $e');
        }
      }
    }

    await Future.wait([for (var i = 0; i < width && i < pending.length; i++) worker()]);
    return AnimeIndex(
      series: {for (final e in verdicts.entries) if (e.value == AnimeVerdict.yes && byId[e.key]!.series) e.key},
      movies: {for (final e in verdicts.entries) if (e.value == AnimeVerdict.yes && !byId[e.key]!.series) e.key},
    );
  }
}
