import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/folders.dart';
import '../../../lib/data/folders_api.dart';
import '../../../lib/data/libraries.dart';
import '../../../lib/data/library_model.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';
import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';
import 'library.dart';
import 'title_page.dart';

typedef FolderCrumb = ({String id, String name});

FoldersPage foldersPage(AppServices s, L10n l10n, PageActions actions, String libraryId, String title, {bool replaceable = false}) =>
    FoldersPage(s, l10n, actions,
        parentId: libraryId, libraryId: libraryId, title: title, trail: [(id: libraryId, name: title)], replaceable: replaceable);

class FoldersPage extends Page {
  FoldersPage(this.s, this.l10n, this.actions,
      {required this.parentId, required this.libraryId, required this.title, required this.trail, this.replaceable = false})
      : _cards = Cards(s, l10n),
        super(div('page library folders')) {
    _sort = FolderPrefs.sortOf(s.settings.folderSorts, _userId, parentId);
    root
      ..appendChild(div('library-header', [el('h1', cls: 'headline library-title', text: title), _count]))
      ..appendChild(el('p', cls: 'folder-crumbs', text: trail.map((c) => c.name).join('  ›  ')))
      ..appendChild(_toolbarHost)
      ..appendChild(div('library-viewport', [_gridHost]))
      ..appendChild(_alphabetHost)
      ..appendChild(_empty..hide(true));
    s.libraryChanged.addListener(_onChanged);
    _arrange();
    _load();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final String parentId;
  final String libraryId;
  final String title;
  final List<FolderCrumb> trail;
  final bool replaceable;
  final Cards _cards;
  final _count = el('span', cls: 'library-count');
  final _toolbarHost = div('library-toolbar');
  final _gridHost = div('library-grid');
  final _alphabetHost = div('folder-alphabet');
  final _empty = el('p', cls: 'body library-empty');
  final _movies = <String, EmbyItem>{};
  final _covers = <String, EmbyItem>{};
  List<EmbyItem> _children = const [];
  List<EmbyItem> _shown = const [];
  bool _loaded = false;
  int _generation = 0;
  late FolderSort _sort;
  ElementsZone? _toolbar;
  ElementsZone? _alphabet;
  VirtualGridZone? _grid;
  final _none = ElementsZone(const []);
  List<String> _letters = const [];
  List<String> _names = const [];
  String? _lastOpened;
  bool _disposed = false;

  bool get _isRoot => parentId == libraryId;

  String get _userId => s.isSignedIn ? s.janus.session.userId : '';

  @override
  List<Zone> get zones => [?_toolbar, ?_grid, ?_alphabet];

  @override
  bool get hasRail => false;

  @override
  void dispose() {
    _disposed = true;
    s.libraryChanged.removeListener(_onChanged);
  }

  void _onChanged() => _load(keep: true);

  List<EmbyItem> get _directVideos => [for (final c in _children) if (isVideoItem(c)) c];

  Future<void> _load({bool keep = false}) async {
    final generation = ++_generation;
    try {
      final children = await folderChildren(s, parentId);
      if (_disposed || generation != _generation) return;
      _children = children;
      _loaded = true;
      _arrange(keep: keep);
      final fetched = await prefetchMovieFolders(s, children);
      if (_disposed || generation != _generation) return;
      for (final c in children) {
        final found = fetched[c.id];
        final movie = found == null ? null : singleMovie(found);
        if (movie != null) {
          _movies[c.id] = movie;
        } else {
          _movies.remove(c.id);
        }
      }
      _refreshCells();
      final covers = await folderCovers(s, [for (final c in children) if (!_movies.containsKey(c.id)) c], known: fetched);
      if (_disposed || generation != _generation) return;
      _covers
        ..clear()
        ..addAll(covers);
      _refreshCells();
    } catch (e) {
      if (_disposed || generation != _generation) return;
      _loaded = true;
      _arrange(keep: keep);
    }
  }

  void _arrange({bool keep = false}) {
    final old = _grid;
    final focusedId = keep && old != null && old.count > 0 && old.index < _shown.length ? _shown[old.index].id : null;
    final gridFocused = current == null || current == old;
    _shown = sortFolderItems(_children, _sort);
    _names = [for (final i in _shown) displayName(i)];
    _letters = wantsAlphabet(_shown.length, _sort) ? alphabetOf(_names) : const [];
    _count.textContent = _loaded ? '${_shown.length}' : '';
    _empty
      ..textContent = l10n.folderEmpty
      ..hide(!_loaded || _shown.isNotEmpty);
    _buildToolbar();
    final grid = _buildGrid();
    _buildAlphabet();
    final at = focusedId == null ? -1 : _shown.indexWhere((e) => e.id == focusedId);
    if (at >= 0) {
      grid
        ..index = at
        ..visited = true;
    }
    if (current == old) current = null;
    if (active && grid.count > 0 && (gridFocused || !keep)) {
      Nav.focusZone(this, grid);
    } else {
      grid.render();
    }
  }

  void _refreshCells() {
    final grid = _grid;
    if (grid == null) return;
    final at = grid.index, visited = grid.visited;
    grid.reset();
    if (visited && at < grid.count) {
      grid
        ..index = at
        ..visited = true;
    }
    if (current == grid && active) {
      Nav.focusZone(this, grid);
    } else {
      grid.render();
    }
  }

  VirtualGridZone _buildGrid() {
    final columns = s.settings.posterSize.columns;
    final right = _letters.isEmpty ? 120.0 : 150.0;
    final cellW = (screenWidth - contentLeft - right - cardGap * (columns - 1)) / columns;
    _gridHost.clear();
    return _grid = VirtualGridZone(
      _gridHost,
      count0: _shown.length,
      columns: columns,
      cellW: cellW,
      cellH: cellW * 1.5 + 80,
      build: (i) => _cell(_shown[i], cellW),
      onActivateItem: (i) => _select(_shown[i]),
    )..downZone = _none;
  }

  web.HTMLElement _cell(EmbyItem item, double width) {
    final movie = _movies[item.id];
    final cover = _covers[item.id];
    final art = item.primaryImageTag == null ? movie ?? cover ?? item : item;
    final status = statusOf(item, movie: movie);
    final identified = movie != null && !isUnidentified(movie);
    final name = identified ? movie.name : displayName(movie ?? item);
    final stamp = (movie ?? item).dateCreated ?? item.dateCreated;
    final multi = item.isFolder && movie == null;
    final count = item.recursiveItemCount ?? item.childCount;
    final subtitle = multi && count != null ? l10n.foldersItems(count) : (stamp == null ? null : l10n.foldersAdded(formatDate(l10n, stamp)));
    final progress = status.progress;
    return div('card poster folder-card', [
      _cards.frame([
        netImage(s.catalog.poster(art, width: width), titleArt(name, iconCode: multi ? Ic.folder : Ic.movieOutlined)),
        if (multi && item.primaryImageTag == null) div('folder-mark', [icon(Ic.folder)]),
        if (status.allWatched)
          div('corner', [icon(Ic.check)])
        else if (multi && status.unwatched > 0)
          div('corner', [el('span', text: '${status.unwatched}')]),
        if (progress != null) _cards.progress(progress),
      ])
        ..px('width', width)
        ..px('height', width * 1.5),
      div('folder-caption', [
        el('div', cls: 'folder-title', text: name),
        if (subtitle != null) el('div', cls: 'cap-sub', text: subtitle),
      ])
        ..px('width', width),
    ]);
  }

  void _buildToolbar() {
    final settings = s.settings;
    final isDefault = FolderPrefs.isDefault(settings.folderDefaults, _userId, libraryId);
    final videos = _directVideos;
    final buttons = <(web.HTMLElement, void Function())>[
      if (videos.isNotEmpty) (tvButton(Ic.play, l10n.foldersPlayNext, primary: true, collapsed: true), () => _playFrom(videos)),
      (tvButton(Ic.sort, _sortLabel(_sort)), _pickSort),
      if (_isRoot) (tvButton(isDefault ? Ic.folder : Ic.folderOutlined, l10n.foldersDefault, primary: isDefault, collapsed: true), _toggleDefault),
      if (_isRoot && replaceable) (tvButton(Ic.gridView, l10n.foldersStandardView, collapsed: true), _standardView),
    ];
    final old = _toolbar;
    _toolbarHost.clear();
    for (final b in buttons) {
      _toolbarHost.appendChild(b.$1);
    }
    final zone = _toolbar = ElementsZone([for (final b in buttons) b.$1], onActivate: (i) => buttons[i].$2());
    if (old != null) {
      zone
        ..index = math.min(old.index, buttons.length - 1)
        ..visited = true;
      if (current == old) {
        current = null;
        Nav.focusZone(this, zone);
      }
    }
  }

  void _buildAlphabet() {
    final letters = _letters;
    final names = _names;
    final old = _alphabet;
    _alphabetHost.clear();
    if (letters.isEmpty) {
      if (current == old) current = null;
      _alphabet = null;
      return;
    }
    final buttons = [for (final l in letters) el('button', cls: 'folder-letter', text: l)..tabIndex = -1];
    for (final b in buttons) {
      _alphabetHost.appendChild(b);
    }
    final grid = _grid!;
    final zone = _alphabet = ElementsZone(buttons, vertical: true, onActivate: (i) {
      final at = indexOfLetter(names, letters[i]);
      if (at < 0) return;
      UiSounds.play(UiSound.select);
      grid
        ..index = at
        ..visited = true;
      Nav.focusZone(this, grid);
    })
      ..upZone = _toolbar
      ..leftZone = grid;
    grid.rightZone = zone;
    if (old != null) {
      zone.index = math.min(old.index, buttons.length - 1);
      if (current == old) current = zone;
    }
  }

  String _sortLabel(FolderSort sort) => switch (sort) {
        FolderSort.added => l10n.sortRecentlyAdded,
        FolderSort.name => l10n.sortAToZ,
        FolderSort.released => l10n.sortReleaseDate,
        FolderSort.unwatched => l10n.foldersSortUnwatched,
      };

  void _pickSort() {
    final currentSort = _sort;
    actions.push(SidePanelPage<FolderSort>(l10n.sortBy, [
      for (final x in FolderSort.values) PanelOption(value: x, title: _sortLabel(x), selected: x == currentSort),
    ], (value) {
      UiSounds.play(UiSound.select);
      actions.pop();
      if (value == currentSort) return;
      _sort = value;
      _grid?.reset();
      _arrange();
      if (s.isSignedIn) {
        s.updateSettings(s.settings.copyWith(folderSorts: FolderPrefs.withSort(s.settings.folderSorts, _userId, parentId, value)));
      }
    }));
  }

  Future<void> _toggleDefault() async {
    if (!s.isSignedIn) return;
    UiSounds.play(UiSound.select);
    final settings = s.settings;
    final on = FolderPrefs.isDefault(settings.folderDefaults, _userId, libraryId);
    await s.updateSettings(settings.copyWith(folderDefaults: FolderPrefs.withDefault(settings.folderDefaults, _userId, libraryId, !on)));
    _buildToolbar();
  }

  void _standardView() {
    final library = s.knownLibraries.where((l) => l.id == libraryId).firstOrNull;
    if (library == null) return;
    final kind = Libraries.isMovies(library)
        ? LibraryKind.movies
        : Libraries.isShows(library)
            ? LibraryKind.shows
            : LibraryKind.folder;
    UiSounds.play(UiSound.select);
    actions.pop();
    actions.push(LibraryPage(s, l10n, kind, actions, parentId: library.id, title: library.name));
  }

  void _playFrom(List<EmbyItem> videos) {
    final next = nextToPlay(videos);
    if (next == null) return UiSounds.play(UiSound.bump);
    UiSounds.play(UiSound.select);
    actions.play(next.item, start: next.start, queue: videos.length > 1 ? videos : const []);
  }

  void _select(EmbyItem item) {
    final movie = _movies[item.id];
    if (opensAsSubfolder(item)) {
      if (movie != null) {
        UiSounds.play(UiSound.select);
        actions.play(movie, start: movie.resumePosition);
      } else {
        _lastOpened = item.id;
        UiSounds.play(UiSound.select);
        actions.push(FoldersPage(s, l10n, actions,
            parentId: item.id, libraryId: libraryId, title: item.name, trail: [...trail, (id: item.id, name: item.name)]));
      }
      return;
    }
    actions.open(item);
  }

  @override
  void resumed() {
    final id = _lastOpened;
    _lastOpened = null;
    if (id == null) return;
    final at = _shown.indexWhere((e) => e.id == id);
    final grid = _grid;
    if (at < 0 || grid == null) return;
    grid
      ..index = at
      ..visited = true;
    Nav.focusZone(this, grid);
  }
}
