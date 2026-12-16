import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';
import 'catalog_api.dart';

enum LibraryKind { movies, shows, folder }

enum LibrarySort {
  name('SortName', false),
  added('DateCreated,SortName', true),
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
        released => l10n.sortReleaseDate,
        rating => l10n.sortRating,
        played => l10n.sortRecentlyWatched,
        random => l10n.sortRandom,
      };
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
  LibraryModel(this._s, this.kind, {this.parentId}) : sort = kind == LibraryKind.folder ? LibrarySort.name : LibrarySort.added;

  static const pageSize = 120;

  final AppServices _s;
  final LibraryKind kind;

  final String? parentId;
  String? picked;
  List<String> choiceIds = const [];

  LibrarySort sort;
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
      };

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
    if (kind == LibraryKind.folder) return;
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
    if (value == sort) return;
    sort = value;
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
    if (_multi) return _loadAll(generation);
    try {
      final catalog = _s.catalog;
      final genres = genre == null ? null : [genre!];
      final first = _offset == 0;
      final (page, hidden) = await (
        catalog.query(
          parentId: _parentId,
          recursive: kind != LibraryKind.folder,
          types: types,
          sortBy: sort.field,
          descending: sort.descending,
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

  static String _nameKey(String name) => name.toLowerCase().replaceFirst(RegExp(r'^(the|a|an)\s+'), '');

  Future<void> _loadAll(int generation) async {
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
            genres: genres,
            filters: filter.filters,
            fields: '${CatalogApi.cardFields},DateCreated',
          ),
      ]);
      if (_disposed || generation != this.generation) return;
      final seen = <String>{};
      final merged = [
        for (final page in pages)
          for (final item in page.items)
            if (seen.add(item.id)) item,
      ];
      int newest(DateTime? a, DateTime? b) => (b ?? DateTime(1900)).compareTo(a ?? DateTime(1900));
      switch (sort) {
        case LibrarySort.name:
          merged.sort((a, b) => _nameKey(a.name).compareTo(_nameKey(b.name)));
        case LibrarySort.added:
          merged.sort((a, b) => newest(a.dateCreated, b.dateCreated));
        case LibrarySort.released:
          merged.sort((a, b) => newest(a.premiereDate, b.premiereDate));
        case LibrarySort.rating:
          merged.sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
        case LibrarySort.played:
          merged.sort((a, b) => newest(a.lastPlayedDate, b.lastPlayedDate));
        case LibrarySort.random:
          merged.shuffle();
      }
      items
        ..clear()
        ..addAll(merged);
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
