import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';
import 'anime_rows.dart';
import 'catalog_api.dart';
import 'collection_index.dart';

enum LibraryKind { movies, shows, folder, anime }

enum LibrarySort {
  name('SortName', false),
  added('DateCreated,SortName', true),
  episodeAdded('DateLastContentAdded,SortName', true),
  released('PremiereDate,SortName', true),
  rating('CommunityRating,SortName', true),
  played('DatePlayed,SortName', true),
  random('Random', false);

  const LibrarySort(this.field, this.descending);

  final String field;
  final bool descending;

  String label(L10n l10n) => switch (this) {
        name => l10n.sortAToZ,
        added => l10n.sortRecentlyAdded,
        episodeAdded => l10n.sortLastEpisodeAdded,
        released => l10n.sortReleaseDate,
        rating => l10n.sortRating,
        played => l10n.sortRecentlyWatched,
        random => l10n.sortRandom,
      };
}

final class SortChoice {
  const SortChoice(this.sort, this.descending);

  SortChoice.of(this.sort) : descending = sort.descending;

  static SortChoice? parse(String? raw, List<LibrarySort> allowed) {
    final parts = (raw ?? '').split(':');
    final sort = LibrarySort.values.asNameMap()[parts.first];
    if (sort == null || !allowed.contains(sort)) return null;
    return SortChoice(sort, parts.length < 2 ? sort.descending : parts[1] == 'desc');
  }

  final LibrarySort sort;
  final bool descending;

  bool get directed => sort != LibrarySort.random;

  SortChoice get flipped => SortChoice(sort, !descending);

  String get stored => '${sort.name}:${descending ? 'desc' : 'asc'}';

  static String pageKey({required String kind, required List<String> libraryIds, required bool anime}) =>
      !anime && libraryIds.length == 1 ? 'library:${libraryIds.first}' : kind;

  static String _nameKey(String name) => name.toLowerCase().replaceFirst(RegExp(r'^(the|a|an)\s+'), '');

  void order(List<EmbyItem> items, {bool byName = true}) {
    int newest(DateTime? a, DateTime? b) => (b ?? DateTime(1900)).compareTo(a ?? DateTime(1900));
    switch (sort) {
      case LibrarySort.name:
        if (byName) items.sort((a, b) => _nameKey(a.name).compareTo(_nameKey(b.name)));
      case LibrarySort.added:
        items.sort((a, b) => newest(a.dateCreated, b.dateCreated));
      case LibrarySort.episodeAdded:
        items.sort((a, b) => newest(a.dateLastMediaAdded ?? a.dateCreated, b.dateLastMediaAdded ?? b.dateCreated));
      case LibrarySort.released:
        items.sort((a, b) => newest(a.premiereDate, b.premiereDate));
      case LibrarySort.rating:
        items.sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
      case LibrarySort.played:
        items.sort((a, b) => newest(a.lastPlayedDate, b.lastPlayedDate));
      case LibrarySort.random:
        items.shuffle();
    }
    if (directed && descending != sort.descending) items.setAll(0, items.reversed.toList());
  }
}

enum LibraryFilter {
  all,
  unwatched,
  watched,
  favorites;

  String label(L10n l10n) => switch (this) {
        all => l10n.filterAll,
        unwatched => l10n.unwatched,
        watched => l10n.watched,
        favorites => l10n.favorites,
      };

  String option(L10n l10n) => this == all ? l10n.filterEverything : label(l10n);

  String? get filters => switch (this) {
        all => null,
        unwatched => 'IsUnplayed',
        watched => 'IsPlayed',
        favorites => 'IsFavorite',
      };
}

final class LibraryModel extends ChangeNotifier {
  LibraryModel(this._s, this.kind, {this.parentId, this.animeTypes, this.animeFilter = const AnimeFilter()});

  static const pageSize = 120;

  final AppServices _s;
  final LibraryKind kind;

  final String? parentId;
  final List<String>? animeTypes;
  final AnimeFilter animeFilter;
  String? picked;
  List<String> choiceIds = const [];

  SortChoice get _default => SortChoice.of(kind == LibraryKind.folder ? LibrarySort.name : LibrarySort.added);

  String get _sortKey => SortChoice.pageKey(kind: kind.name, libraryIds: libraryIds, anime: kind == LibraryKind.anime);

  SortChoice get choice {
    final s = _s;
    if (!s.isSignedIn) return _default;
    return SortChoice.parse(s.settings.librarySortOf(s.janus.session.userId, _sortKey), sorts) ?? _default;
  }

  LibrarySort get sort => choice.sort;

  LibraryFilter filter = LibraryFilter.all;
  String? genre;
  List<String> genres = const [];

  final items = <EmbyItem>[];
  int total = -1;
  int _offset = 0;
  int _serverTotal = -1;
  int _hiddenTotal = 0;
  bool _loading = false;
  int generation = 0;
  int resets = 0;
  int _firstLimit = pageSize;
  bool _disposed = false;

  List<String> get libraryIds {
    final direct = parentId ?? picked;
    return direct != null ? [direct] : choiceIds;
  }

  String? get _parentId => libraryIds.length == 1 ? libraryIds.first : null;

  bool get _multi => libraryIds.length > 1;

  bool get _unscoped => libraryIds.isEmpty;

  List<String>? get types => switch (kind) {
        LibraryKind.movies => const ['Movie'],
        LibraryKind.shows => const ['Series'],
        LibraryKind.folder => null,
        LibraryKind.anime => animeTypes ?? const ['Movie', 'Series'],
      };

  List<LibrarySort> get sorts => [
        for (final s in LibrarySort.values)
          if (s != LibrarySort.episodeAdded || (types?.contains('Series') ?? false)) s,
      ];

  bool get grouped =>
      kind == LibraryKind.movies && _s.settings.groupCollections && genre == null && filter == LibraryFilter.all;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void start() {
    reload();
    loadGenres();
  }

  Future<void> loadGenres() async {
    if (kind == LibraryKind.folder || kind == LibraryKind.anime) return;
    final ids = libraryIds;
    try {
      final lists = await Future.wait([
        for (final id in ids.isEmpty ? <String?>[null] : ids) _s.catalog.genres(parentId: id, types: types),
      ]);
      if (_disposed) return;
      genres = lists.length == 1 ? lists.first : ({for (final l in lists) ...l}.toList()..sort());
      _changed();
    } catch (_) {}
  }

  void pick(String? libraryId) {
    if (libraryId == picked) return;
    picked = libraryId;
    genre = null;
    genres = const [];
    reload();
    loadGenres();
  }

  void reload({bool keepPosition = false}) {
    _firstLimit = keepPosition ? math.max(items.length, pageSize) : pageSize;
    if (!keepPosition) {
      items.clear();
      total = -1;
      resets++;
    }
    _offset = 0;
    _serverTotal = -1;
    _hiddenTotal = 0;
    generation++;
    _loading = false;
    _changed();
    loadMore();
  }

  void setSort(LibrarySort value) {
    if (value != sort) _setChoice(SortChoice.of(value));
  }

  void flipSort() => _setChoice(choice.flipped);

  void _setChoice(SortChoice value) {
    if (_s.isSignedIn) {
      _s.updateSettings(_s.settings.withLibrarySort(_s.janus.session.userId, _sortKey, value.stored));
    }
    reload();
  }

  void setFilter(LibraryFilter value) {
    if (value == filter) return;
    filter = value;
    reload();
  }

  void setGenre(String? value) {
    if (value == genre) return;
    genre = value;
    reload();
  }

  void nearIndex(int index) {
    if (index > items.length - 40) loadMore();
  }

  Future<void> loadMore() async {
    if (_loading || (_serverTotal >= 0 && _offset >= _serverTotal)) return;
    _loading = true;
    final generation = this.generation;
    final choice = this.choice;
    if (kind == LibraryKind.anime) return _loadAnime(generation);
    if (_multi || grouped) return _loadAll(generation, grouped: grouped);
    try {
      final catalog = _s.catalog;
      final genres = genre == null ? null : [genre!];
      final first = _offset == 0;
      final (page, hidden) = await (
        catalog.query(
          parentId: _parentId,
          recursive: kind != LibraryKind.folder,
          types: types,
          sortBy: choice.sort.field,
          descending: choice.descending,
          start: _offset,
          limit: first ? _firstLimit : pageSize,
          genres: genres,
          filters: filter.filters,
        ),
        first && _unscoped
            ? catalog.hiddenTotal(types: types, filters: filter.filters, genres: genres)
            : Future.value(_hiddenTotal),
      ).wait;
      if (_disposed || generation != this.generation) return;
      if (first) items.clear();
      items.addAll(kind == LibraryKind.folder ? page.items.where(browsable) : page.items);
      _offset += page.fetched;
      _serverTotal = page.fetched == 0 ? _offset : page.total;
      _hiddenTotal = hidden;
      total = _offset >= _serverTotal ? items.length : (_serverTotal - hidden).clamp(items.length, _serverTotal);
      _changed();
      if (page.items.length < 40 && _offset < _serverTotal) Future.microtask(loadMore);
    } catch (e) {
      debugPrint('[library] $e');
    } finally {
      if (generation == this.generation) _loading = false;
    }
  }

  Future<void> _loadAnime(int generation) async {
    try {
      final index = _s.anime;
      final types = this.types!;
      final ids = [
        if (types.contains('Series')) ...index.series,
        if (types.contains('Movie')) ...index.movies,
      ];
      final plain = genre == null && filter == LibraryFilter.all;
      final fetched = await _s.catalog
          .byIds(ids, genres: genre == null ? null : [genre!], filters: filter.filters, fields: AnimeShelf.fields);
      if (_disposed || generation != this.generation) return;
      final found = [for (final i in fetched) if (animeFilter.matches(i)) i];
      choice.order(found);
      if (plain) genres = AnimeShelf.genresOf(found);
      items
        ..clear()
        ..addAll(found);
      total = items.length;
      _offset = _serverTotal = items.length;
      _changed();
    } catch (e) {
      debugPrint('[library] anime: $e');
    } finally {
      if (generation == this.generation) _loading = false;
    }
  }

  Future<List<EmbyItem>> _withTmdbCollections(List<EmbyItem> grouped) async {
    final index = _s.catalog.collections;
    if (index == null) return [...grouped];
    final List<LibraryCollection> tmdb;
    try {
      tmdb = await index.all();
    } catch (e) {
      debugPrint('[library] tmdb collections: $e');
      return [...grouped];
    }
    final loose = {for (final i in grouped) if (i.isMovie) i.id: i};
    final serverSets = {for (final i in grouped) if (i.isCollection) ?i.tmdbId};
    final hidden = <String>{};
    final added = <EmbyItem>[];
    for (final c in tmdb) {
      final members = [for (final id in c.ownedIds) ?loose[id]];
      if (members.isEmpty) continue;
      if (serverSets.contains(c.info.id)) {
        hidden.addAll(members.map((m) => m.id));
        continue;
      }
      if (members.length < 2) continue;
      hidden.addAll(members.map((m) => m.id));
      DateTime? latest(Iterable<DateTime?> dates) =>
          dates.nonNulls.fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
      added.add(CollectionIndex.itemFor(
        c.info,
        owned: members.length,
        added: latest(members.map((m) => m.dateCreated)),
        released: latest(members.map((m) => m.premiereDate)),
      ));
    }
    return [for (final i in grouped) if (!hidden.contains(i.id)) i, ...added]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> _loadAll(int generation, {bool grouped = false}) async {
    try {
      final catalog = _s.catalog;
      final genres = genre == null ? null : [genre!];
      final pages = await Future.wait([
        for (final id in libraryIds)
          catalog.query(
            parentId: id,
            types: types,
            sortBy: 'SortName',
            limit: 5000,
            collapseBoxSets: grouped,
            genres: genres,
            filters: filter.filters,
            fields: '${CatalogApi.cardFields},DateCreated,DateLastMediaAdded',
          ),
      ]);
      if (_disposed || generation != this.generation) return;
      final seen = <String>{};
      final merged = [
        for (final page in pages)
          for (final item in page.items)
            if (seen.add(item.id)) item,
      ];
      final found = grouped ? await _withTmdbCollections(merged) : merged;
      if (_disposed || generation != this.generation) return;
      choice.order(found, byName: pages.length > 1);
      items
        ..clear()
        ..addAll(found);
      total = items.length;
      _offset = _serverTotal = items.length;
      _changed();
    } catch (e) {
      debugPrint('[library] all libraries: $e');
    } finally {
      if (generation == this.generation) _loading = false;
    }
  }

  static const _unplayable = {'Audio', 'MusicAlbum', 'MusicArtist', 'Photo', 'PhotoAlbum', 'Book', 'AudioBook', 'Playlist'};

  static bool browsable(EmbyItem item) => !_unplayable.contains(item.type);
}
