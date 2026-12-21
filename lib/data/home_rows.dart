import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../app/app_settings.dart';
import '../app/home_rows.dart';
import '../app/hub_link.dart';
import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';
import '../ui/core/artwork.dart';
import 'anime_rows.dart';
import 'card_style.dart';
import 'catalog_api.dart';
import 'libraries.dart';
import 'recommendations.dart';
import 'season_events.dart';
import 'seerr_api.dart';
import 'tag_titles.dart';
import 'taste_profile.dart';
import 'title_tags.dart';

List<HomeRowDef> homeRowDefaults(AppServices s) {
  final defaults = HomeRowIds.defaults(
    seerr: s.seerr != null,
    moods: s.tmdb != null,
    tags: s.tmdb != null,
    liveTv: s.serverTvAvailable,
    anime: s.anime.shown,
    libraries: [for (final l in s.visibleLibraries) if (Libraries.hasLatest(l)) l.id],
  );
  final at = defaults.indexWhere((d) => d.id == HomeRowIds.nextUp) + 1;
  final owner = HubLink.config?.home;
  final all = [
    ...defaults.take(at),
    for (final e in s.activeEvents) HomeRowDef(HomeRowIds.event(e.id)),
    for (final r in owner?.rows ?? const <({String id, EventRow row})>[]) HomeRowDef(HomeRowIds.custom(r.id)),
    ...defaults.skip(at),
  ];
  if (owner == null || owner.isEmpty) return all;
  return [
    for (final d in HomeRowLayout(order: owner.order).arrange(all))
      owner.order.contains(d.id) || owner.hidden.contains(d.id)
          ? HomeRowDef(d.id, defaultOn: !owner.hidden.contains(d.id))
          : d,
  ];
}

HomeRowLayout homeRowLayout(AppServices s) =>
    s.isSignedIn ? s.settings.homeRowsOf(s.janus.session.userId) : const HomeRowLayout();

enum HomeRowKind {
  cards,

  event,

  continueWatching,
  collections,

  moods,

  libraries,
  channels,
}

final class HomeRow {
  HomeRow(this.title, this.load, {this.style = CardStyle.poster, this.kind = HomeRowKind.cards, this.recommends = true});

  String Function(L10n) title;

  final Future<MixedItems> Function() load;
  final CardStyle style;
  final HomeRowKind kind;

  final bool recommends;
}

final class HomeRows {
  HomeRows(this._s, {required this.l10n});

  final AppServices _s;

  final L10n Function() l10n;

  Future<TasteProfile>? _taste;

  Future<List<TitleTag>>? _tasteTags;

  HomeRow? myListRow;

  static List<(String, String)> collections(AppServices s) =>
      s.isSignedIn ? s.settings.homeCollectionsOf(s.janus.session.userId) : const [];

  static Future<List<EmbyItem>> collectionsRow(CatalogApi c, CollectionsOrder order) async {
    final owner = HubLink.config?.collections;
    if (owner != null && owner.hasOrder) {
      final all = (await c.allCollections())..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return owner.sorted(all, (i) => OwnerCollections.key(tmdbId: i.tmdbId, id: i.id), owner.order).take(40).toList();
    }
    return switch (order) {
      CollectionsOrder.recent => c.allCollections(recent: true, limit: 20),
      CollectionsOrder.alphabetical => c.allCollections(limit: 40),
      CollectionsOrder.random => (await c.allCollections(recent: true, limit: 120)..shuffle()).take(20).toList(),
    };
  }

  static String collectionsKey(AppServices s) => [for (final (id, _) in collections(s)) id].join(',');

  void forgetTaste() {
    _taste = null;
    _tasteTags = null;
  }

  Future<MixedItems> load(HomeRow row) async {
    final items = await row.load();
    return row.recommends ? [for (final i in items) if (i.keptInRecommendations) i] : items;
  }

  Future<TasteProfile> profile() => _taste ??= TasteProfile.load(_s.catalog).catchError((Object e) {
        debugPrint('[home] taste profile: $e');
        return const TasteProfile();
      });

  Future<List<TitleTag>> tasteTags() => _tasteTags ??= () async {
        final tags = _s.titleTags;
        if (tags == null) return const <TitleTag>[];
        return tags.taste(await profile());
      }()
          .catchError((Object e) {
        debugPrint('[home] taste tags: $e');
        return const <TitleTag>[];
      });

  static String layoutKey(AppServices s) {
    final layout = homeRowLayout(s);
    return [
      collectionsKey(s),
      for (final d in layout.visible(homeRowDefaults(s))) d.id,
      for (final l in s.knownLibraries) l.name,
    ].join('|');
  }

  final _rowCache = <String, List<HomeRow>>{};

  List<HomeRow> build() {
    final s = _s;
    final defaults = homeRowDefaults(s);
    final layout = homeRowLayout(s);
    final nextUp = defaults.any((d) => d.id == HomeRowIds.nextUp && layout.enabled(d));
    final libraries = {for (final l in s.knownLibraries) l.id: l};
    final fresh = <String, List<HomeRow>>{};
    final rows = <HomeRow>[];
    for (final d in layout.visible(defaults)) {
      final key = switch (d.id) {
        HomeRowIds.continueWatching => '${d.id}:$nextUp',
        HomeRowIds.homeCollections => '${d.id}:${collectionsKey(s)}',
        HomeRowIds.collections =>
            '${d.id}:${s.settings.collectionsOrder.name}:${Object.hashAll(HubLink.config?.collections.order ?? const [])}',
        HomeRowIds.myMedia => '${d.id}:${[for (final l in s.visibleLibraries) '${l.id}=${l.name}'].join(',')}',
        _ when HomeRowIds.libraryOf(d.id) != null => '${d.id}:${libraries[HomeRowIds.libraryOf(d.id)]?.name}',
        _ when HomeRowIds.customOf(d.id) != null || HomeRowIds.eventOf(d.id) != null =>
            '${d.id}:${identityHashCode(HubLink.config)}',
        _ => d.id,
      };
      rows.addAll(fresh[key] = _rowCache[key] ?? _rowsFor(d.id, nextUp: nextUp, libraries: libraries));
    }
    _rowCache
      ..clear()
      ..addAll(fresh);
    return rows;
  }

  static const _generatedStyles = {
    '${HomeRowIds.becauseMovie}.2': CardStyle.landscape,
    '${HomeRowIds.becauseShow}.1': CardStyle.landscape,
    '${HomeRowIds.starring}.2': CardStyle.landscape,
    '${HomeRowIds.tag}.2': CardStyle.landscape,
    '${HomeRowIds.genre}.2': CardStyle.landscape,
  };

  List<HomeRow> _rowsFor(String id, {required bool nextUp, required Map<String, ServerLibrary> libraries}) {
    final s = _s;
    final c = s.catalog;
    final seerr = s.seerr;
    final r = s.recommender;
    Future<MixedItems> items(Future<ItemPage> page) async => (await page).items;

    if (HomeRowIds.eventOf(id) case final event?) {
      final e = s.activeEvents.where((x) => x.id == event).firstOrNull;
      if (e == null) return const [];
      return [
        HomeRow((l) => e.name, () async {
          final content = await s.eventLoader.content(e);
          return content.total == 0 && content.target == null ? const [] : [content];
        }, kind: HomeRowKind.event, recommends: false),
      ];
    }

    if (HomeRowIds.customOf(id) case final custom?) {
      final row = HubLink.config?.home.rows.where((r) => r.id == custom).firstOrNull?.row;
      if (row == null) return const [];
      return [HomeRow((l) => row.title, () => s.eventLoader.row(row), recommends: false)];
    }

    if (HomeRowIds.libraryOf(id) case final libraryId?) {
      final library = libraries[libraryId];
      if (library == null) return const [];
      return [
        HomeRow((l) => l.latestIn(library.name), () => c.latest(parentId: libraryId),
            style: Libraries.isMovies(library) ? CardStyle.poster : CardStyle.landscape, recommends: false),
      ];
    }
    if (HomeRowIds.generated(id) case (:final kind, :final index)) {
      final style = _generatedStyles[id] ?? CardStyle.poster;
      final row = switch (kind) {
        HomeRowIds.becauseMovie => _because((t) => t.recentMovies, index, style: style),
        HomeRowIds.becauseShow => _because((t) => t.recentSeries, index, style: style),
        HomeRowIds.starring => _starring(index, style: style),
        HomeRowIds.directedBy => _directedBy(index, style: style),
        HomeRowIds.tag => _likeTag(index, style: style),
        HomeRowIds.genre => _moreGenre(index, style: style),
        _ => null,
      };
      return [?row];
    }
    return switch (id) {
      HomeRowIds.continueWatching => [
          HomeRow((l) => l.continueWatching, () => nextUp ? c.resume() : c.continueWatching(),
              kind: HomeRowKind.continueWatching, recommends: false),
        ],
      HomeRowIds.nextUp => [
          HomeRow((l) => l.homeRowNextUp, () => c.nextUp(), kind: HomeRowKind.continueWatching, recommends: false),
        ],
      HomeRowIds.homeCollections => [
          for (final (id, name) in collections(s))
            HomeRow((l) => name,
                () => items(c.query(parentId: id, recursive: false, sortBy: 'PremiereDate,ProductionYear,SortName', limit: 100)),
                recommends: false),
        ],
      HomeRowIds.myMedia => [
          HomeRow((l) => l.myMedia, () async {
            await s.libraries();
            return [for (final l in s.visibleLibraries) l];
          }, kind: HomeRowKind.libraries, style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.liveChannels => [
          if (s.serverTvAvailable)
            HomeRow((l) => l.homeRowLiveTv, () async => (await s.embyLiveTv.channels(limit: 30, favoritesFirst: true)).channels,
                kind: HomeRowKind.channels, style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.myList => [myListRow = HomeRow((l) => l.myList, s.myList, recommends: false)],
      HomeRowIds.latestMovies => [HomeRow((l) => l.latestMovies, () => c.latest(types: ['Movie']), recommends: false)],
      HomeRowIds.moods => [
          if (r.tmdb != null) HomeRow((l) => l.moodShelfTitle, () async => const [], kind: HomeRowKind.moods, recommends: false),
        ],
      HomeRowIds.anime => [
          HomeRow((l) => l.homeRowAnime, () => AnimeShelf(s).newEpisodes(), style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.latestShows => [
          HomeRow((l) => l.latestShows, () => c.latest(types: ['Episode', 'Series']), style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.trending => [
          if (seerr != null)
            HomeRow((l) => l.trendingThisWeek, () => r.mixed((p) => seerr.trending(page: p, timeWindow: 'week'), limit: 10),
                style: CardStyle.ranked),
        ],
      HomeRowIds.forYou => [HomeRow((l) => l.recommendedForYou, _forYou, style: CardStyle.spotlight)],
      HomeRowIds.collections => [
          HomeRow((l) => l.collections, () => collectionsRow(c, s.settings.collectionsOrder),
              kind: HomeRowKind.collections, recommends: false),
        ],
      HomeRowIds.topMovies => [
          HomeRow((l) => l.topRatedMovies,
              () => items(c.query(types: ['Movie'], sortBy: 'CommunityRating', descending: true, minCommunityRating: 7, limit: 24))),
        ],
      HomeRowIds.favorites => [
          HomeRow((l) => l.yourFavorites,
              () => items(c.query(types: ['Movie', 'Series'], filters: 'IsFavorite', sortBy: 'Random', limit: 30)),
              style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.recentlyReleased => [
          HomeRow((l) => l.recentlyReleased, () => items(c.query(types: ['Movie'], sortBy: 'PremiereDate', descending: true, limit: 24))),
        ],
      HomeRowIds.topShows => [
          HomeRow((l) => l.topRatedShows,
              () => items(c.query(types: ['Series'], sortBy: 'CommunityRating', descending: true, minCommunityRating: 7, limit: 24)),
              style: CardStyle.landscape),
        ],
      HomeRowIds.unseen => [
          HomeRow((l) => l.somethingUnseen, () => items(c.query(types: ['Movie'], sortBy: 'Random', filters: 'IsUnplayed', limit: 24))),
        ],
      HomeRowIds.popularToRequest => [
          if (seerr != null)
            HomeRow((l) => l.popularToRequest, () async {
              final (movies, shows) = await (
                r.requestable((p) => r.discover(SeerrMediaType.movie, page: p, voteCountGte: 200), limit: 20),
                r.requestable((p) => r.discover(SeerrMediaType.tv, page: p, voteCountGte: 100), limit: 20),
              ).wait;
              return _interleave(movies, shows);
            }),
        ],
      _ => const [],
    };
  }

  static List<Object> _interleave(List<Object> a, List<Object> b) => [
        for (var i = 0; i < a.length || i < b.length; i++) ...[if (i < a.length) a[i], if (i < b.length) b[i]],
      ];

  HomeRow _because(List<EmbyItem> Function(TasteProfile) pick, int index, {CardStyle style = CardStyle.poster}) {
    final s = _s;
    late final HomeRow row;
    return row = HomeRow((l) => '', () async {
      final seeds = pick(await profile());
      if (seeds.length <= index) return const [];
      final seed = await s.catalog.localize(seeds[index]);
      row.title = (l) => l.becauseYouWatched(seed.name);
      final seerr = s.seerr;
      final tmdbId = seed.tmdbId;
      final MixedItems items;
      if (seerr != null && tmdbId != null) {
        items = await s.recommender.mixed(
            (p) => seerr.recommendations(tmdbId, seed.isSeries ? SeerrMediaType.tv : SeerrMediaType.movie, page: p),
            pages: 2,
            hidePlayed: true);
      } else {
        items = [for (final i in await s.catalog.similar(seed.id, limit: 24)) if (!i.isPlayed) i];
      }
      return [for (final i in items) if (i is! EmbyItem || i.id != seed.id) i];
    }, style: style);
  }

  HomeRow _likeTag(int index, {CardStyle style = CardStyle.poster}) {
    final s = _s;
    late final HomeRow row;
    return row = HomeRow((l) => '', () async {
      final l10n = this.l10n();
      final said = <String>{};
      final tags = [
        for (final t in await tasteTags())
          if (tagRowTitle(l10n, t) case final title? when said.add(title)) t,
      ];
      if (tags.length <= index) return const [];
      final tag = tags[index];
      row.title = (l) => tagRowTitle(l, tag) ?? tagLabel(l, tag);
      final r = s.recommender;
      final (movies, shows) = await (
        r.tagged(tag, SeerrMediaType.movie, hidePlayed: true),
        r.tagged(tag, SeerrMediaType.tv, hidePlayed: true),
      ).wait;
      final all = _interleave(movies, shows);
      return all.length < 4 ? const [] : all.take(40).toList();
    }, style: style);
  }

  HomeRow _starring(int index, {CardStyle style = CardStyle.poster}) {
    late final HomeRow row;
    return row = HomeRow((l) => '', () async {
      final actors = (await profile()).actors;
      if (actors.length <= index) return const [];
      final person = actors[index].person;
      row.title = (l) => l.starring(person.name);
      return _personWork(person, types: const ['Movie', 'Series']);
    }, style: style);
  }

  HomeRow _directedBy(int index, {CardStyle style = CardStyle.poster}) {
    late final HomeRow row;
    return row = HomeRow((l) => '', () async {
      final directors = (await profile()).directors;
      if (directors.length <= index) return const [];
      final person = directors[index].person;
      row.title = (l) => l.directedBy(person.name);
      return _personWork(person, types: const ['Movie'], movieCreditsOnly: true);
    }, style: style);
  }

  Future<MixedItems> _personWork(Person person, {required List<String> types, bool movieCreditsOnly = false}) async {
    final s = _s;
    final c = s.catalog;
    final seerr = s.seerr;
    final (library, details) = await (
      c.query(personIds: person.id, types: types, filters: 'IsUnplayed', sortBy: 'CommunityRating', descending: true, limit: 40),
      seerr == null ? Future<EmbyItem?>.value() : c.item(person.id).then<EmbyItem?>((v) => v, onError: (Object _) => null),
    ).wait;
    final requestable = <SeerrMedia>[];
    final tmdbId = details?.tmdbId;
    if (seerr != null && tmdbId != null) {
      try {
        final credits = await seerr.personCredits(tmdbId, name: person.name);
        final kept = [
          for (final m in credits)
            if (RecommendationFilter.keep(m) && (m.voteCount ?? 0) >= 50 && (!movieCreditsOnly || !m.isTv)) m,
        ].take(40).toList();
        requestable.addAll((await s.recommender.resolve(kept)).whereType<SeerrMedia>());
      } catch (e) {
        debugPrint('[home] credits of ${person.name}: $e');
      }
    }
    final all = <Object>[...library.items, ...requestable.take(24)];
    return all.length < 4 ? const [] : all;
  }

  HomeRow _moreGenre(int index, {CardStyle style = CardStyle.poster}) {
    late final HomeRow row;
    return row = HomeRow((l) => '', () async {
      final genres = (await profile()).genres;
      if (genres.length <= index) return const [];
      final genre = genres[index].genre;
      row.title = (l) => l.moreGenre(lowerFirst(genre));
      final page = await _s.catalog.query(
          types: ['Movie', 'Series'], genres: [genre], filters: 'IsUnplayed', sortBy: 'Random', minCommunityRating: 6.5, limit: 30);
      return page.items;
    }, style: style);
  }

  Future<MixedItems> _forYou() async {
    final s = _s;
    final genres = (await profile()).genres.take(3).map((g) => g.genre).toList();
    final page = await s.catalog.query(
      types: ['Movie', 'Series'],
      genres: genres.isEmpty ? null : genres,
      filters: 'IsUnplayed',
      sortBy: 'Random',
      minCommunityRating: 7,
      limit: 12,
    );
    return [for (final i in page.items) if (s.catalog.backdrop(i) != null) i];
  }
}
