import 'dart:math';

import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';
import '../ui/core/age_rating.dart';
import '../ui/pages/hero.dart';
import 'anime.dart';
import 'catalog_api.dart';
import 'recommendations.dart';
import 'seerr_api.dart';

final class AnimeGenreRow {
  const AnimeGenreRow(this.genre, this.items);

  final String genre;
  final List<EmbyItem> items;
}

final class AnimeFilter {
  const AnimeFilter({this.airing = false, this.studio, this.year});

  final bool airing;
  final String? studio;
  final int? year;

  bool matches(EmbyItem i) =>
      (!airing || (i.isSeries && i.status == 'Continuing')) &&
      (studio == null || i.studios.contains(studio)) &&
      (year == null || i.productionYear == year);

  String get key => '$airing|$studio|$year';
}

final class AnimeGroup {
  const AnimeGroup(this.name, this.items);

  final String name;
  final List<EmbyItem> items;
}

final class AnimeShelf {
  AnimeShelf(this._s) : index = _s.anime;

  final AppServices _s;
  final AnimeIndex index;

  static const rowSize = 30;

  static const fields = '${CatalogApi.cardFields},DateCreated,DateLastMediaAdded,Studios';

  late final Future<List<EmbyItem>> all = _s.catalog.byIds(index.ids, types: const ['Movie', 'Series'], fields: fields);

  Future<MixedItems> continueWatching() async =>
      [for (final i in await _s.catalog.continueWatching(limit: 60)) if (index.has(i)) i];

  Future<MixedItems> newEpisodes({int limit = 24}) async {
    if (index.series.isEmpty) return const [];
    final page = await _s.catalog.query(
      types: const ['Episode'],
      sortBy: 'DateCreated',
      descending: true,
      limit: 300,
      fields: '${CatalogApi.cardFields},LocationType',
    );
    return latestPerSeries(page.items, index).take(limit).toList();
  }

  static List<EmbyItem> latestPerSeries(List<EmbyItem> episodes, AnimeIndex index) {
    final seen = <String>{};
    return [
      for (final e in episodes)
        if (!e.isVirtual && e.seriesId != null && index.series.contains(e.seriesId) && seen.add(e.seriesId!)) e,
    ];
  }

  static List<EmbyItem> recentlyAdded(List<EmbyItem> all) =>
      ([...all]..sort((a, b) => (b.dateCreated ?? DateTime(1900)).compareTo(a.dateCreated ?? DateTime(1900))))
          .take(rowSize)
          .toList();

  static List<EmbyItem> airing(List<EmbyItem> all) => ([
        for (final i in all)
          if (i.isSeries && i.status == 'Continuing') i,
      ]..sort((a, b) => (b.premiereDate ?? DateTime(1900)).compareTo(a.premiereDate ?? DateTime(1900))))
          .take(rowSize)
          .toList();

  static List<EmbyItem> films(List<EmbyItem> all) => ([
        for (final i in all)
          if (i.isMovie) i,
      ]..sort((a, b) => (b.premiereDate ?? DateTime(1900)).compareTo(a.premiereDate ?? DateTime(1900))))
          .take(rowSize)
          .toList();

  static List<EmbyItem> topRated(List<EmbyItem> all) => ([
        for (final i in all)
          if ((i.communityRating ?? 0) >= 7.5) i,
      ]..sort((a, b) => b.communityRating!.compareTo(a.communityRating!)))
          .take(rowSize)
          .toList();

  static List<EmbyItem> unseen(List<EmbyItem> all, {Random? random}) => ([
        for (final i in all)
          if (!i.isPlayed && (i.playedPercentage ?? 0) == 0) i,
      ]..shuffle(random))
          .take(rowSize)
          .toList();

  static List<AnimeGenreRow> genreRows(List<EmbyItem> all, {int rows = 3, int minTitles = 6, Random? random}) {
    final byGenre = <String, List<EmbyItem>>{};
    for (final i in all) {
      for (final g in i.genres) {
        if (!AnimeRules.isAnimation(g.toLowerCase()) && !AnimeRules.isAnimeGenre(g.toLowerCase())) (byGenre[g] ??= []).add(i);
      }
    }
    final ranked = [
      for (final e in byGenre.entries)
        if (e.value.length >= minTitles && e.value.length < all.length) e,
    ]..sort((a, b) {
        final bySize = b.value.length.compareTo(a.value.length);
        return bySize != 0 ? bySize : a.key.compareTo(b.key);
      });
    return [
      for (final e in ranked.take(rows)) AnimeGenreRow(e.key, ([...e.value]..shuffle(random)).take(rowSize).toList()),
    ];
  }

  static List<AnimeGroup> studioRows(List<EmbyItem> all, {int rows = 2, int minTitles = 3, Random? random}) {
    final by = <String, List<EmbyItem>>{};
    for (final i in all) {
      for (final s in i.studios) {
        (by[s] ??= []).add(i);
      }
    }
    final ranked = [
      for (final e in by.entries)
        if (e.value.length >= minTitles && e.value.length < all.length) e,
    ]..sort((a, b) {
        final bySize = b.value.length.compareTo(a.value.length);
        return bySize != 0 ? bySize : a.key.compareTo(b.key);
      });
    return [
      for (final e in ranked.take(rows))
        AnimeGroup(e.key, ([...e.value]..sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0))).take(rowSize).toList()),
    ];
  }

  static List<AnimeGroup> yearRows(List<EmbyItem> all, {int rows = 2, int minTitles = 3}) {
    final by = <int, List<EmbyItem>>{};
    for (final i in all) {
      final y = i.productionYear;
      if (y != null) (by[y] ??= []).add(i);
    }
    final years = [for (final e in by.entries) if (e.value.length >= minTitles) e.key]..sort((a, b) => b.compareTo(a));
    return [for (final y in years.take(rows)) AnimeGroup('$y', by[y]!.take(rowSize).toList())];
  }

  static List<String> studiosOf(List<EmbyItem> items) {
    final count = <String, int>{};
    for (final i in items) {
      for (final s in i.studios) {
        count[s] = (count[s] ?? 0) + 1;
      }
    }
    return count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!) != 0 ? count[b]!.compareTo(count[a]!) : a.compareTo(b));
  }

  static List<int> yearsOf(List<EmbyItem> items) =>
      ({for (final i in items) ?i.productionYear}.toList()..sort((a, b) => b.compareTo(a)));

  static String? chipFor(L10n l10n, EmbyItem i) {
    if (i.isEpisode) return i.indexNumber == null ? null : 'E${i.indexNumber}';
    if (i.isMovie) return formatRuntime(l10n, i.runtime);
    if (!i.isSeries) return null;
    if (i.status == 'Continuing') return l10n.animeChipAiring;
    final n = i.recursiveItemCount;
    return n == null || n <= 1 ? null : l10n.animeChipEpisodes(n);
  }

  static HeroInfo heroFor(L10n l10n, AppServices s, EmbyItem item) {
    final base = HeroInfo.fromItem(l10n, s, item);
    if (item.isEpisode) return base;
    final total = item.isSeries ? item.recursiveItemCount : null;
    final unplayed = item.unplayedItemCount;
    return HeroInfo(
      key: base.key,
      title: base.title,
      backdrop: base.backdrop,
      logo: base.logo,
      meta: [
        item.productionYear?.toString(),
        item.studios.firstOrNull,
        if (item.isSeries && item.childCount != null) l10n.seasonCount(item.childCount!),
        if (!item.isSeries) formatRuntime(l10n, item.runtime),
        AgeRating.local(item.officialRating, l10n.localeName),
        if (item.genres.isNotEmpty) item.genres.where((g) => !AnimeRules.isAnimation(g.toLowerCase()) && !AnimeRules.isAnimeGenre(g.toLowerCase())).take(2).join(', '),
      ],
      rating: item.communityRating,
      overview: item.overview,
      progress: base.progress,
      badge: base.badge,
      pill: item.isSeries && item.status == 'Continuing' ? l10n.animeChipAiring : l10n.anime,
      steps: total != null && total > 1 && unplayed != null ? (total - unplayed, total) : null,
    );
  }

  static List<String> genresOf(List<EmbyItem> items) => {for (final i in items) ...i.genres}.toList()..sort();

  Future<MixedItems> _discover(bool tv,
      {String sort = 'popularity.desc', int votes = 0, Map<String, String> extra = const {}, int pages = 2}) async {
    final t = _s.tmdb;
    if (t == null) return const [];
    final r = _s.recommender;
    final type = tv ? SeerrMediaType.tv : SeerrMediaType.movie;
    Future<List<SeerrMedia>> page(int p) async => [
          for (final raw in await t.discover(tv,
              page: p,
              language: _s.settings.tmdbLanguage,
              sortBy: sort,
              voteCountGte: votes > 0 ? votes : null,
              extra: {'with_keywords': '${AnimeRules.tmdbKeyword}', ...extra}))
            ?SeerrMedia.fromTmdb(raw, type: type),
        ];
    try {
      final media = await Recommender.collect(page, pages: pages, filter: false, limit: 40);
      final items = await r.resolve(await r.withStatuses(media));
      return _s.seerr != null ? items : items.whereType<EmbyItem>().toList();
    } catch (e) {
      debugPrint('[anime] discover: $e');
      return const [];
    }
  }

  static MixedItems merge(Iterable<Object> first, Iterable<Object> more, {int limit = 40}) {
    final seen = <String>{};
    return [
      for (final o in [...first, ...more])
        if (seen.add(switch (o) {
          EmbyItem(:final id) => id,
          SeerrMedia(:final key) => key,
          _ => '${o.hashCode}',
        }))
          o,
    ].take(limit).toList();
  }

  static String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<MixedItems> airingRow() async {
    final now = DateTime.now();
    final (server, found) = await (
      all.then(airing),
      _discover(true, extra: {
        'air_date.gte': _day(now.subtract(const Duration(days: 7))),
        'air_date.lte': _day(now.add(const Duration(days: 7))),
      }),
    ).wait;
    return merge(server, found);
  }

  Future<MixedItems> filmsRow() async {
    final (server, found) = await (all.then(films), _discover(false, votes: 100)).wait;
    return merge(server, found);
  }

  Future<MixedItems> popularRow() async => merge(const [], await _discover(true, votes: 100, pages: 3), limit: 50);

  Future<MixedItems> topRatedRow() async {
    final (server, found) = await (all.then(topRated), _discover(true, sort: 'vote_average.desc', votes: 500)).wait;
    return merge(server, found);
  }

  Future<({String name, MixedItems items})?> because() async {
    final seeds = [
      for (final i in await all)
        if (i.isSeries && i.tmdbId != null && i.lastPlayedDate != null) i,
    ]..sort((a, b) => b.lastPlayedDate!.compareTo(a.lastPlayedDate!));
    if (seeds.isEmpty || _s.tmdb == null) return null;
    final seed = seeds.first;
    final r = _s.recommender;
    try {
      final media = await Recommender.collect((p) => r.recommendations(seed.tmdbId!, SeerrMediaType.tv, page: p),
          pages: 2, filter: false, limit: 40);
      final items = await r.resolve(media, hidePlayed: true);
      final shown = _s.seerr != null ? items : items.whereType<EmbyItem>().toList();
      return (name: seed.name, items: [for (final i in shown) if (i is! EmbyItem || i.id != seed.id) i]);
    } catch (e) {
      debugPrint('[anime] because: $e');
      return null;
    }
  }
}
