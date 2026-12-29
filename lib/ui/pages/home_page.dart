import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../app/home_rows.dart';
import '../../app/hub_link.dart';
import '../../app/promo.dart';
import '../../core/emby/emby_api_exception.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/anime_rows.dart';
import '../../data/catalog_api.dart';
import '../../data/emby_live_tv.dart';
import '../../data/libraries.dart';
import '../../data/recommendations.dart';
import '../../data/season_events.dart';
import '../../data/seerr_api.dart';
import '../../data/taste_profile.dart';
import '../../data/title_tags.dart';
import '../../core/log/app_log.dart';
import '../../l10n/l10n.dart';
import '../core/artwork.dart';
import '../core/clock_format.dart';
import '../core/playback_launcher.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../widgets/backdrop.dart';
import '../widgets/cards.dart';
import '../widgets/channel_card.dart';
import '../widgets/cinema_loader.dart';
import '../widgets/event_panel.dart';
import '../widgets/home_silence.dart';
import '../widgets/item_menu.dart';
import '../widgets/media_row.dart';
import '../widgets/rows_scroll_view.dart';
import '../widgets/mixed_cards.dart';
import '../widgets/collection_cinematic.dart';
import '../widgets/library_art.dart';
import '../widgets/mood_shelf.dart';
import '../widgets/trailer.dart';
import 'channel_page.dart';
import 'event_page.dart';
import 'hero.dart';
import 'home_rows_page.dart';
import 'home_spotlight.dart';
import 'libraries_page.dart';
import 'library_page.dart' show openLibrary;
import 'promo_page.dart';
import 'title_extras.dart';
import 'routes.dart';

enum _Kind {
  cards,

  event,

  continueWatching,
  collections,

  moods,

  libraries,
  channels,
}

class _Row {
  _Row(this.title, this.load,
      {this.style = CardStyle.poster, this.kind = _Kind.cards, this.recommends = true, this.shuffled = false});

  String Function(L10n) title;

  final Future<MixedItems> Function() load;
  final CardStyle style;
  final _Kind kind;

  final bool recommends;

  final bool shuffled;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  static final firstLoad = ValueNotifier(true);

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _hero = Debounced<HeroInfo?>(null);
  String? _focusedLibrary;
  final _scroll = RevealController(mode: RevealMode.anchored, anchor: 84);
  List<_Row>? _rows;
  final _data = <_Row, Future<MixedItems>>{};

  final _allowed = <_Row>{};
  final _gates = <_Row, ValueNotifier<bool>>{};
  int _loading = 0;
  static const _parallelRows = 3;

  final _resolved = <_Row, MixedItems>{};
  final _failures = <_Row, Object>{};
  Object? _shownSilence;
  bool _heroSet = false;

  Future<void>? _spotlightReady;
  List<SpotlightEntry> _spotlight = const [];

  bool _loaded = false;
  bool _showLoader = false;

  Future<TasteProfile>? _taste;

  Future<List<TitleTag>>? _tasteTags;

  AppServices? _services;
  String _layoutKey = '';
  final _rowCache = <String, List<_Row>>{};

  _Row? _myListRow;
  String _myListKeys = '';

  bool _promoDecided = false;
  bool _promoCard = false;

  void _decidePromo() {
    final s = _services;
    if (_promoDecided || !_loaded || s == null || !mounted || s.promoRole == null) return;
    _promoDecided = true;
    if (!s.promoAllows(PromoSrc.homeCard) || !s.promo.canInterrupt(PromoSrc.homeCard, busy: s.promoBusy)) return;
    s.promo.markShown(PromoSrc.homeCard);
    setState(() => _promoCard = true);
  }

  void _promoDone() {
    if (mounted) setState(() => _promoCard = false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_rows == null) {
      final services = AppServicesScope.read(context);
      _layoutKey = _layoutKeyOf(services);
      _rows = _buildRows(services);
      _spotlightReady = services.isSignedIn && services.settings.heroSize != HeroSize.off
          ? SpotlightEntry.load(services)
              .timeout(const Duration(seconds: 8), onTimeout: () => const [])
              .then((e) {
                _spotlight = e;
                if (mounted && e.isNotEmpty) setState(() {});
              }, onError: (Object _) {})
          : Future.value();
      _allowFirstRows();
      _scroll.addListener(_onScroll);
      _awaitFirstRows();
      if (services.isSignedIn) services.libraries();
    }
    if (_services == null) {
      _services = AppServicesScope.read(context);
      _services!.libraryChanged.addListener(refresh);
      _services!.mediaAdded.addListener(refresh);
      _services!.profiles.addListener(_onProfile);
      _services!.addListener(_onServices);
    }
  }

  static List<(String, String)> _collections(AppServices s) =>
      s.isSignedIn ? s.settings.homeCollectionsOf(s.janus.session.userId) : const [];

  static Future<List<EmbyItem>> _collectionsRow(CatalogApi c, CollectionsOrder order) async {
    final owner = HubLink.config?.collections;
    if (owner != null && owner.hasOrder) {
      final all = (await c.allCollections())..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return owner.sorted(all, (i) => OwnerCollections.key(tmdbId: i.tmdbId, id: i.id), owner.order).take(40).toList();
    }
    return switch (order) {
      CollectionsOrder.recent => c.allCollections(recent: true, limit: 20),
      CollectionsOrder.alphabetical => c.allCollections(limit: 40),
      CollectionsOrder.random => c.allCollections(random: true, limit: 20),
    };
  }

  static String _collectionsKey(AppServices s) => [for (final (id, _) in _collections(s)) id].join(',');

  static String _layoutKeyOf(AppServices s) {
    final layout = homeRowLayout(s);
    return [
      _collectionsKey(s),
      for (final d in layout.visible(homeRowDefaults(s))) d.id,
      for (final l in s.knownLibraries) l.name,
    ].join('|');
  }

  void _onServices() {
    _decidePromo();
    final key = _layoutKeyOf(_services!);
    if (key == _layoutKey || !mounted) return;
    _layoutKey = key;
    setState(() {
      final rows = _rows = _buildRows(_services!);
      final kept = rows.toSet();
      _data.removeWhere((r, _) => !kept.contains(r));
      _resolved.removeWhere((r, _) => !kept.contains(r));
      _failures.removeWhere((r, _) => !kept.contains(r));
      _allowed.removeWhere((r) => !kept.contains(r));
      if (_allowed.isEmpty) _allowFirstRows();
      _syncGates();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _pump());
  }

  void _onProfile() {
    final keys = [for (final e in _services!.profiles.profile?.list ?? const []) e.key].join(',');
    if (keys == _myListKeys) return;
    _myListKeys = keys;
    final row = _myListRow;
    if (row != null && mounted) setState(() => _data.remove(row));
  }

  void _allowFirstRows() {
    _allowed
      ..clear()
      ..addAll(_rows!.take(6).where((r) => !r.recommends && r.kind != _Kind.moods));
    _syncGates();
  }

  ValueNotifier<bool> _gate(_Row row) => _gates.putIfAbsent(row, () => ValueNotifier(_allowed.contains(row)));

  void _syncGates() {
    for (final MapEntry(:key, :value) in _gates.entries) {
      value.value = _allowed.contains(key);
    }
  }

  void _pump({int upTo = -1}) {
    final rows = _rows!;
    final near = _loaded ? math.max(upTo, _nearRow()) : upTo;
    var changed = false;
    for (var i = 0; i < rows.length && i <= near; i++) {
      changed |= _allowed.add(rows[i]);
    }
    if (_loaded) {
      for (final r in rows) {
        if (_loading >= _parallelRows) break;
        if (!_data.containsKey(r)) {
          _loading++;
          _load(r, counted: true);
        }
      }
    }
    if (changed) _syncGates();
  }

  int _nearRow() {
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    return (offset + MediaQuery.sizeOf(context).height * 2) ~/ 320;
  }

  void _onScroll() {
    final upTo = _nearRow();
    if (upTo >= 0 && _rows!.take(upTo + 1).any((r) => !_allowed.contains(r))) _pump(upTo: upTo);
  }

  void _awaitFirstRows() {
    if (!AppServicesScope.read(context).isSignedIn) {
      _loaded = true;
      HomePage.firstLoad.value = false;
      return;
    }
    final first = _rows!
        .where((r) => r.kind == _Kind.continueWatching || (r.kind == _Kind.cards && !r.recommends))
        .take(2);
    Timer(const Duration(milliseconds: 400), () {
      if (mounted && !_loaded && AppServicesScope.read(context).isSignedIn) setState(() => _showLoader = true);
    });
    Future.wait([...first.map((r) => _load(r).catchError((Object _) => const <Object>[])), ?_spotlightReady])
        .timeout(const Duration(seconds: 45), onTimeout: () => const [])
        .whenComplete(() {
      AppLog.mark('home rows loaded');
      HomePage.firstLoad.value = false;
      if (mounted) setState(() => _loaded = true);
      _pump();
      _decidePromo();
    });
  }

  @override
  void dispose() {
    for (final g in _gates.values) {
      g.dispose();
    }
    _services?.libraryChanged.removeListener(refresh);
    _services?.mediaAdded.removeListener(refresh);
    _services?.profiles.removeListener(_onProfile);
    _services?.removeListener(_onServices);
    _hero.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void refresh() {
    setState(() {
      _failures.clear();
      _data.removeWhere((row, _) => !row.shuffled || !_resolved.containsKey(row));
      _taste = null;
      _tasteTags = null;
      _allowFirstRows();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _pump());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.wait(_data.values.map((f) => f.catchError((Object _) => const <Object>[]))).whenComplete(() {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final focus = FocusManager.instance.primaryFocus;
          if (focus == null || focus.context == null || !focus.context!.mounted) _focusFirstCard();
        });
      });
    });
  }

  void _focusFirstCard() {
    final ctx = context;
    final scope = FocusScope.of(ctx);
    for (final n in scope.descendants) {
      if (n is ZoneScopeNode && n.items.isNotEmpty) {
        ZoneNavigator.enter(n);
        return;
      }
    }
  }

  Future<TasteProfile> _profile(AppServices s) => _taste ??= TasteProfile.load(s.catalog).catchError((Object e) {
        debugPrint('[home] taste profile: $e');
        return const TasteProfile();
      });

  Future<List<TitleTag>> _tags(AppServices s) => _tasteTags ??= () async {
        final tags = s.titleTags;
        if (tags == null) return const <TitleTag>[];
        return tags.taste(await _profile(s));
      }()
          .catchError((Object e) {
        debugPrint('[home] taste tags: $e');
        return const <TitleTag>[];
      });

  List<_Row> _buildRows(AppServices s) {
    final defaults = homeRowDefaults(s);
    final layout = homeRowLayout(s);
    final nextUp = defaults.any((d) => d.id == HomeRowIds.nextUp && layout.enabled(d));
    final libraries = {for (final l in s.knownLibraries) l.id: l};
    final fresh = <String, List<_Row>>{};
    final rows = <_Row>[];
    for (final d in layout.visible(defaults)) {
      final key = switch (d.id) {
        HomeRowIds.continueWatching => '${d.id}:$nextUp',
        HomeRowIds.homeCollections => '${d.id}:${_collectionsKey(s)}',
        HomeRowIds.collections =>
            '${d.id}:${s.settings.collectionsOrder.name}:${Object.hashAll(HubLink.config?.collections.order ?? const [])}',
        HomeRowIds.myMedia => '${d.id}:${[for (final l in s.visibleLibraries) '${l.id}=${l.name}'].join(',')}',
        _ when HomeRowIds.libraryOf(d.id) != null => '${d.id}:${libraries[HomeRowIds.libraryOf(d.id)]?.name}',
        _ when HomeRowIds.customOf(d.id) != null || HomeRowIds.eventOf(d.id) != null =>
            '${d.id}:${identityHashCode(HubLink.config)}',
        _ => d.id,
      };
      rows.addAll(fresh[key] = _rowCache[key] ?? _rowsFor(s, d.id, nextUp: nextUp, libraries: libraries));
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

  List<_Row> _rowsFor(AppServices s, String id, {required bool nextUp, required Map<String, ServerLibrary> libraries}) {
    final c = s.catalog;
    final seerr = s.seerr;
    final r = s.recommender;
    Future<MixedItems> items(Future<ItemPage> page) async => (await page).items;

    if (HomeRowIds.eventOf(id) case final event?) {
      final e = s.activeEvents.where((x) => x.id == event).firstOrNull;
      if (e == null) return const [];
      return [
        _Row((l) => e.name, () async {
          final content = await s.eventLoader.content(e);
          return content.total == 0 && content.target == null ? const [] : [content];
        }, kind: _Kind.event, recommends: false),
      ];
    }

    if (HomeRowIds.customOf(id) case final custom?) {
      final row = HubLink.config?.home.rows.where((r) => r.id == custom).firstOrNull?.row;
      if (row == null) return const [];
      return [_Row((l) => row.title, () => s.eventLoader.row(row), recommends: false)];
    }

    if (HomeRowIds.libraryOf(id) case final libraryId?) {
      final library = libraries[libraryId];
      if (library == null) return const [];
      return [
        _Row((l) => l.latestIn(library.name), () => c.latest(parentId: libraryId),
            style: Libraries.isMovies(library) ? CardStyle.poster : CardStyle.landscape, recommends: false),
      ];
    }
    if (HomeRowIds.generated(id) case (:final kind, :final index)) {
      final style = _generatedStyles[id] ?? CardStyle.poster;
      final row = switch (kind) {
        HomeRowIds.becauseMovie => _because(s, (t) => t.recentMovies, index, style: style),
        HomeRowIds.becauseShow => _because(s, (t) => t.recentSeries, index, style: style),
        HomeRowIds.starring => _starring(s, index, style: style),
        HomeRowIds.directedBy => _directedBy(s, index, style: style),
        HomeRowIds.tag => _likeTag(s, index, style: style),
        HomeRowIds.genre => _moreGenre(s, index, style: style),
        _ => null,
      };
      return [?row];
    }
    return switch (id) {
      HomeRowIds.continueWatching => [
          _Row((l) => l.continueWatching, () => nextUp ? c.resume() : c.continueWatching(),
              kind: _Kind.continueWatching, recommends: false),
        ],
      HomeRowIds.nextUp => [
          _Row((l) => l.homeRowNextUp, () => c.nextUp(), kind: _Kind.continueWatching, recommends: false),
        ],
      HomeRowIds.homeCollections => [
          for (final (id, name) in _collections(s))
            _Row((l) => name,
                () => items(c.query(parentId: id, recursive: false, sortBy: 'PremiereDate,ProductionYear,SortName', limit: 100)),
                recommends: false),
        ],
      HomeRowIds.myMedia => [
          _Row((l) => l.myMedia, () async {
            await s.libraries();
            if (s.librariesError case final e? when s.knownLibraries.isEmpty) throw e;
            return [for (final l in s.visibleLibraries) l];
          }, kind: _Kind.libraries, style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.liveChannels => [
          if (s.serverTvAvailable)
            _Row((l) => l.homeRowLiveTv, () async => (await s.embyLiveTv.channels(limit: 30, favoritesFirst: true)).channels,
                kind: _Kind.channels, style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.myList => [_myListRow = _Row((l) => l.myList, s.myList, recommends: false)],
      HomeRowIds.latestMovies => [_Row((l) => l.latestMovies, () => c.latest(types: ['Movie']), recommends: false)],
      HomeRowIds.moods => [
          if (r.tmdb != null) _Row((l) => l.moodShelfTitle, () async => const [], kind: _Kind.moods, recommends: false),
        ],
      HomeRowIds.anime => [
          _Row((l) => l.homeRowAnime, () => AnimeShelf(s).newEpisodes(), style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.latestShows => [
          _Row((l) => l.latestShows, () => c.latest(types: ['Episode', 'Series']), style: CardStyle.landscape, recommends: false),
        ],
      HomeRowIds.trending => [
          if (seerr != null)
            _Row((l) => l.trendingThisWeek, () => r.mixed((p) => seerr.trending(page: p, timeWindow: 'week'), limit: 10),
                style: CardStyle.ranked),
        ],
      HomeRowIds.forYou => [_Row((l) => l.recommendedForYou, () => _forYou(s), style: CardStyle.spotlight, shuffled: true)],
      HomeRowIds.collections => [
          _Row((l) => l.collections, () => _collectionsRow(c, s.settings.collectionsOrder),
              kind: _Kind.collections, recommends: false),
        ],
      HomeRowIds.topMovies => [
          _Row((l) => l.topRatedMovies,
              () => items(c.query(types: ['Movie'], sortBy: 'CommunityRating', descending: true, minCommunityRating: 7, limit: 24))),
        ],
      HomeRowIds.favorites => [
          _Row((l) => l.yourFavorites,
              () => items(c.query(types: ['Movie', 'Series'], filters: 'IsFavorite', sortBy: 'Random', limit: 30)),
              style: CardStyle.landscape, recommends: false, shuffled: true),
        ],
      HomeRowIds.recentlyReleased => [
          _Row((l) => l.recentlyReleased, () => items(c.query(types: ['Movie'], sortBy: 'PremiereDate', descending: true, limit: 24))),
        ],
      HomeRowIds.topShows => [
          _Row((l) => l.topRatedShows,
              () => items(c.query(types: ['Series'], sortBy: 'CommunityRating', descending: true, minCommunityRating: 7, limit: 24)),
              style: CardStyle.landscape),
        ],
      HomeRowIds.unseen => [
          _Row((l) => l.somethingUnseen, () => items(c.query(types: ['Movie'], sortBy: 'Random', filters: 'IsUnplayed', limit: 24)),
              shuffled: true),
        ],
      HomeRowIds.popularToRequest => [
          if (seerr != null)
            _Row((l) => l.popularToRequest, () async {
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

  _Row _because(AppServices s, List<EmbyItem> Function(TasteProfile) pick, int index, {CardStyle style = CardStyle.poster}) {
    late final _Row row;
    return row = _Row((l) => '', () async {
      final seeds = pick(await _profile(s));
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

  _Row _likeTag(AppServices s, int index, {CardStyle style = CardStyle.poster}) {
    late final _Row row;
    return row = _Row((l) => '', () async {
      final l10n = context.l10n;
      final said = <String>{};
      final tags = [
        for (final t in await _tags(s))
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

  _Row _starring(AppServices s, int index, {CardStyle style = CardStyle.poster}) {
    late final _Row row;
    return row = _Row((l) => '', () async {
      final actors = (await _profile(s)).actors;
      if (actors.length <= index) return const [];
      final person = actors[index].person;
      row.title = (l) => l.starring(person.name);
      return _personWork(s, person, types: const ['Movie', 'Series']);
    }, style: style);
  }

  _Row _directedBy(AppServices s, int index, {CardStyle style = CardStyle.poster}) {
    late final _Row row;
    return row = _Row((l) => '', () async {
      final directors = (await _profile(s)).directors;
      if (directors.length <= index) return const [];
      final person = directors[index].person;
      row.title = (l) => l.directedBy(person.name);
      return _personWork(s, person, types: const ['Movie'], movieCreditsOnly: true);
    }, style: style);
  }

  static Future<MixedItems> _personWork(AppServices s, Person person,
      {required List<String> types, bool movieCreditsOnly = false}) async {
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

  _Row _moreGenre(AppServices s, int index, {CardStyle style = CardStyle.poster}) {
    late final _Row row;
    return row = _Row((l) => '', () async {
      final genres = (await _profile(s)).genres;
      if (genres.length <= index) return const [];
      final genre = genres[index].genre;
      row.title = (l) => l.moreGenre(lowerFirst(genre));
      final page = await s.catalog.query(
          types: ['Movie', 'Series'], genres: [genre], filters: 'IsUnplayed', sortBy: 'Random', minCommunityRating: 6.5, limit: 30);
      return page.items;
    }, style: style, shuffled: true);
  }

  Future<MixedItems> _forYou(AppServices s) async {
    final genres = (await _profile(s)).genres.take(3).map((g) => g.genre).toList();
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

  Future<MixedItems> _load(_Row row, {bool counted = false}) => _data.putIfAbsent(row, () async {
        if (!counted) _loading++;
        try {
          var items = await _fetch(row);
          await _spotlightReady;
          if (row.recommends) items = [for (final i in items) if (i.keptInRecommendations) i];
          _resolved[row] = items;
          _failures.remove(row);
          return items;
        } catch (e) {
          if (!row.recommends) _failures[row] = e;
          rethrow;
        } finally {
          _loading--;
          scheduleMicrotask(() {
            if (!mounted) return;
            _pump();
            if (_loaded && _silence != _shownSilence) setState(() {});
          });
        }
      });

  static Future<MixedItems> _fetch(_Row row) async {
    try {
      return await row.load();
    } on EmbyApiException catch (e) {
      if (row.recommends || !e.temporary) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      return row.load();
    }
  }

  Object? get _silence {
    final s = _services;
    if (!_loaded || s == null || !s.isSignedIn) return null;
    if (_resolved.entries.any((e) => !e.key.recommends && e.key.kind != _Kind.event && e.value.isNotEmpty)) return null;
    return _failures.values.firstOrNull ?? s.librariesError ?? (s.noLibraries ? HomeSilence.noLibraries : null);
  }

  void _retry() {
    unawaited(_services!.reloadLibraries());
    refresh();
  }

  HeroInfo _libraryHero(ServerLibrary library) {
    final key = 'library:${library.id}';
    LibraryArt.of(AppServicesScope.read(context), library).then((art) {
      if (!mounted || art.backdrop == null || _focusedLibrary != library.id) return;
      _hero.set(HeroInfo(key: key, title: library.name, backdrop: art.backdrop));
    });
    return HeroInfo(key: key, title: library.name);
  }

  void _focusData(Object data, {bool immediate = false}) {
    _focusedLibrary = data is ServerLibrary ? data.id : null;
    final l10n = context.l10n;
    _hero.set(
        switch (data) {
          final EmbyItem item => HeroInfo.fromItem(l10n, AppServicesScope.read(context), item),
          final ServerLibrary library => _libraryHero(library),
          final TvChannel channel => _channelHero(l10n, channel),
          final EventContent e => HeroInfo(
              key: 'event:${e.event.id}',
              title: e.title,
              backdrop: e.backdrop,
              overview: e.event.spotlight?.text,
              meta: [e.event.name, countdownLabel(l10n, e.event.spotlight, DateTime.now())],
            ),
          _ => HeroInfo.fromRequest(l10n, data as SeerrMedia),
        },
        immediate: immediate);
  }

  HeroInfo _channelHero(L10n l10n, TvChannel channel) {
    final now = DateTime.now();
    final current = channel.current != null && channel.current!.isOn(now) ? channel.current : null;
    final hm = ClockFormat.of(l10n.localeName);
    return HeroInfo(
      key: 'channel:${channel.id}',
      title: current?.title ?? channel.name,
      backdrop: current == null ? null : AppServicesScope.read(context).embyLiveTv.programArt(current),
      meta: [channel.name, if (current != null) '${hm.format(current.start)} - ${hm.format(current.end)}', current?.episodeTitle],
      overview: current?.overview,
      progress: current?.progress(now),
    );
  }

  Future<void> _play(EmbyItem item) => playItem(context, item);

  @override
  Widget build(BuildContext context) {
    final rows = _rows!;
    final silence = _shownSilence = _silence;
    final height = MediaQuery.sizeOf(context).height;
    final heroSize = AppServicesScope.of(context).settings.heroSize;
    final heroHeight = heroHeightOf(heroSize, height, full: 0.46);
    final heroOff = heroSize == HeroSize.off;
    final hero = Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.only(bottom: heroSize == HeroSize.quarter ? 18 : 28),
            child: ValueListenableBuilder(
                valueListenable: _hero, builder: (_, info, _) => HeroPanel(info: info, size: heroSize)),
          ),
        );
    return Stack(children: [
      Positioned.fill(
        child: ValueListenableBuilder(
          valueListenable: _hero,
          builder: (_, info, _) => Backdrop(url: info?.backdrop, dim: heroOff ? 0.35 : 0),
        ),
      ),
      if (!heroOff && !Phone.on)
        Positioned(
          left: contentLeft,
          top: 0,
          height: heroHeight,
          right: Phone.right(600),
          child: hero,
        ),
      Positioned.fill(
        top: Phone.on ? 0 : heroHeight,
        child: CardTrailers(
          child: RowsScrollView(
            controller: _scroll,
            top: Phone.on ? (heroOff ? 24 : 0) : heroOff ? 64 : 40,
            children: [
              if (Phone.on && !heroOff)
                SizedBox(
                  height: heroHeight,
                  child: Padding(
                    padding: EdgeInsets.only(left: contentLeft, right: Phone.right(600)),
                    child: hero,
                  ),
                ),
              if (_spotlight.isNotEmpty && !heroOff)
                HomeSpotlight(entries: _spotlight, hero: _hero, onShow: (info) => _hero.set(info, immediate: true)),
              if (silence != null) HomeSilence(cause: silence, onRetry: _retry),
              for (final (i, row) in rows.indexed) ...[
                _buildRow(row, first: i == 0),
                if (i == math.min(1, rows.length - 1))
                  _promoCard ? PromoHomeCard(onDone: _promoDone) : const SizedBox.shrink(),
              ],
            ],
          ),
        ),
      ),
      if (_showLoader && AppServicesScope.of(context).isSignedIn)
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _loaded,
            child: AnimatedOpacity(
              opacity: _loaded ? 0 : 1,
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeInOut,
              onEnd: () {
                if (_loaded && mounted) setState(() => _showLoader = false);
              },
              child: const CinemaLoader(),
            ),
          ),
        ),
    ]);
  }

  Widget _buildRow(_Row row, {required bool first}) => ValueListenableBuilder<bool>(
        valueListenable: _gate(row),
        builder: (_, allowed, _) => allowed ? _rowBody(row, first: first) : const SizedBox.shrink(),
      );

  Widget _rowBody(_Row row, {required bool first}) {
    if (row.kind == _Kind.moods) {
      return MoodShelf(
        favoriteGenres: _profile(AppServicesScope.read(context)).then((t) => [for (final g in t.genres) g.genre]),
        taste: _tags(AppServicesScope.read(context)),
        onFocusHero: (info) => _hero.set(info),
      );
    }
    return FutureBuilder<MixedItems>(
      future: _load(row),
      initialData: _resolved[row],
      builder: (context, snap) {
        final (cardW, areaH) = switch (row.kind) {
          _Kind.collections => (640.0, 640 * CinematicCollectionCard.aspect + 44),
          _Kind.continueWatching => (Zs.landscapeWidth, cardAreaHeight(CardStyle.landscape)),
          _Kind.event => (cardWidth(CardStyle.poster), cardAreaHeight(CardStyle.poster) + 40),
          _ => (cardWidth(row.style), cardAreaHeight(row.style)),
        };
        if (snap.data == null && !snap.hasError) {
          return Padding(
            padding: const EdgeInsets.only(bottom: Zs.rowGap),
            child: SkeletonRow(cardWidth: cardW, cardHeight: areaH - cardCaptionSpace(row.style)),
          );
        }
        final items = snap.data ?? const [];
        if (snap.hasError) debugPrint('[home] ${row.title(context.l10n)}: ${snap.error}');
        if (items.isEmpty) return const SizedBox.shrink();

        if (!_heroSet && _spotlight.isEmpty) {
          _heroSet = true;
          final firstItem = items.first;
          scheduleMicrotask(() {
            if (mounted) _focusData(firstItem, immediate: true);
          });
        }

        if (items.first case final EventContent content) {
          return Padding(
            padding: const EdgeInsets.only(bottom: Zs.rowGap),
            child: EventPanel(
              content: content,
              autofocus: first && _spotlight.isEmpty,
              onOpen: () => Navigator.of(context).push(eventRoute(content.event)),
              onOpenItem: (item) => switch (item) {
                final EmbyItem i => openItem(context, i),
                final SeerrMedia m => openRequest(context, m),
                _ => null,
              },
              onFocusEvent: () => _focusData(content),
              onFocusItem: _focusData,
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: Zs.rowGap),
          child: MediaRow(
            title: row.title(context.l10n),
            height: areaH,
            gap: switch ((row.kind, row.style)) {
              (_Kind.collections, _) => 28,
              (_, CardStyle.ranked) => 8,
              (_, CardStyle.spotlight) => 30,
              _ => Zs.cardGap,
            },
            itemCount: items.length,
            idOf: (i) => mediaId(items[i]),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _card(row, items[i], rank: i + 1, autofocus: first && i == 0 && _spotlight.isEmpty),
            ),
          ),
        );
      },
    );
  }

  Widget _card(_Row row, Object data, {required int rank, required bool autofocus}) {
    if (data is ServerLibrary) {
      return LibraryTile(
        library: data,
        width: Zs.landscapeWidth,
        autofocus: autofocus,
        onFocus: () => _focusData(data),
        onSelect: () => openLibrary(context, data),
      );
    }
    if (data is TvChannel) {
      return ChannelCard(
        channel: data,
        autofocus: autofocus,
        onFocus: () => _focusData(data),
        onSelect: () => openChannel(context, data),
        onPlay: () => playItem(context, data.asItem()),
      );
    }
    if (row.kind == _Kind.collections && data is EmbyItem) {
      return CinematicCollectionCard(
        item: data,
        width: 640,
        autofocus: autofocus,
        onFocus: () => _focusData(data),
        onSelect: () => openItem(context, data),
      );
    }
    if (row.kind == _Kind.continueWatching && data is EmbyItem) {
      final item = data;
      final remaining = item.resumePosition == null || item.runtime == null
          ? null
          : formatRuntime(context.l10n, item.runtime! - item.resumePosition!);
      return LandscapeCard(
        item: item,
        autofocus: autofocus,
        title: item.isEpisode ? item.seriesName ?? item.name : item.name,
        subtitle: item.isEpisode
            ? [item.episodeCode, item.name].whereType<String>().join('  ')
            : remaining != null
                ? context.l10n.timeLeft(remaining)
                : item.productionYear?.toString(),
        preferEpisodeStill: false,
        onFocus: () => _focusData(item),
        onSelect: () => AppServicesScope.read(context).settings.continueWatchingAction == ContinueWatchingAction.play
            ? _play(item)
            : openItem(context, item),
        onMenu: itemMenuCallback(context, item, continueWatching: true),
        onPlay: () => _play(item),
      );
    }
    if (row.style == CardStyle.landscape && data is EmbyItem && data.isEpisode) {
      return LandscapeCard(
        item: data,
        autofocus: autofocus,
        title: data.seriesName ?? data.name,
        subtitle: [data.episodeCode, data.name].whereType<String>().join('  '),
        onFocus: () => _focusData(data),
        onSelect: () => openItem(context, data),
        onPlay: () => _play(data),
      );
    }
    return mixedCard(context, data, style: row.style, rank: rank, autofocus: autofocus, onFocus: () => _focusData(data));
  }
}
