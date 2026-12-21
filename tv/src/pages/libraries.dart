import 'dart:math' as math;

import '../../../lib/app/app_services.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/audiobooks.dart';
import '../../../lib/data/catalog_api.dart';
import '../../../lib/data/folders.dart';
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
import '../settings_rows.dart';
import '../widgets.dart';
import '../library_art.dart';
import 'folders.dart';
import 'library.dart';
import 'title_page.dart';

int libraryIcon(ServerLibrary l) => switch (l.collectionType?.toLowerCase()) {
      'movies' => Ic.movie,
      'tvshows' => Ic.tv,
      'boxsets' => Ic.collections,
      'homevideos' => Ic.videocam,
      'musicvideos' => Ic.musicVideo,
      'music' => Ic.libraryMusic,
      'books' || 'audiobooks' => Ic.menuBook,
      'photos' => Ic.photoLibrary,
      'livetv' => Ic.liveTv,
      'playlists' => Ic.playlistPlay,
      _ => Ic.folder,
    };

void openLibrary(AppServices s, L10n l10n, PageActions actions, ServerLibrary library) {
  UiSounds.play(UiSound.select);
  if (Libraries.isMusic(library) || Libraries.isAudiobooks(library)) {
    actions.push(MusicLibraryPage(s, l10n, actions, library));
    return;
  }
  if (s.settings.foldersView && s.isSignedIn && FolderPrefs.isDefault(s.settings.folderDefaults, s.janus.session.userId, library.id)) {
    actions.push(foldersPage(s, l10n, actions, library.id, library.name, replaceable: true));
    return;
  }
  final kind = Libraries.isMovies(library)
      ? LibraryKind.movies
      : Libraries.isShows(library)
          ? LibraryKind.shows
          : LibraryKind.folder;
  actions.push(LibraryPage(s, l10n, kind, actions, parentId: library.id, title: library.name));
}

class LibrariesPage extends Page {
  LibrariesPage(this.s, this.l10n, this.actions) : super(div('page libraries')) {
    root
      ..appendChild(div('library-header', [el('h1', cls: 'headline library-title', text: l10n.libraries)]))
      ..appendChild(div('library-viewport', [_track]));
    s.addListener(_build);
    s.libraries().whenComplete(() {
      _loaded = true;
      _build();
    });
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final _track = div('tile-grid');
  ScrollGridZone? _grid;
  bool _loaded = false;
  String _shown = '';

  @override
  List<Zone> get zones => [?_grid];

  void _build() {
    final libraries = s.visibleLibraries;
    final sig = '$_loaded|${[for (final l in libraries) '${l.id}:${l.name}'].join(',')}';
    if (sig == _shown) return;
    _shown = sig;
    _track.clear();
    if (libraries.isEmpty) {
      if (_loaded) _track.appendChild(el('p', cls: 'body', text: l10n.librariesNone));
      _grid = null;
      return;
    }
    final tiles = [
      for (final l in libraries)
        el('button', cls: 'card library-tile', children: [
          div('frame', [libraryArtTile(s, l10n, l)]),
        ])
          ..tabIndex = -1,
    ];
    for (final t in tiles) {
      _track.appendChild(t);
    }
    final old = _grid;
    final grid = _grid = ScrollGridZone(tiles,
        columns: 4, track: _track, viewHeight: 1080 - 160, onActivate: (i) => openLibrary(s, l10n, actions, libraries[i]));
    if (old != null) {
      grid
        ..index = old.index.clamp(0, tiles.length - 1)
        ..visited = true;
    }
    if (active) Nav.refocus(this);
  }

  @override
  void dispose() => s.removeListener(_build);
}

class LibrariesSettingsPage extends Page {
  LibrariesSettingsPage(this.s, this.l10n) : super(div('page settings-sub')) {
    root.appendChild(div('settings-sub-viewport', [_track]));
    s.addListener(_build);
    s.libraries().then((all) {
      _all = [for (final l in all) if (Libraries.browsable(l)) l];
      _build();
    });
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final _track = div('settings-track');
  List<ServerLibrary>? _all;
  SettingsZone? _zone;

  @override
  List<Zone> get zones => [?_zone];

  @override
  bool get hasRail => false;

  void _toggle(String id, bool shown) {
    final userId = s.janus.session.userId;
    final hidden = s.settings.hiddenLibrariesOf(userId);
    shown ? hidden.remove(id) : hidden.add(id);
    s.updateSettings(s.settings.withHiddenLibraries(userId, hidden));
  }

  void _build() {
    final hidden = s.hiddenLibraries;
    final all = _all;
    _track
      ..clear()
      ..appendChild(el('h1', cls: 'headline', text: l10n.librariesSetting))
      ..appendChild(el('p', cls: 'body setting-intro', text: l10n.librariesIntro));
    final settings = <Setting>[
      for (final l in all ?? const <ServerLibrary>[])
        toggleSetting(l.name, value: !hidden.contains(l.id), onChanged: (v) => _toggle(l.id, v)),
    ];
    if (all == null) {
      _track.appendChild(el('p', cls: 'body', text: l10n.loadingLine1));
    } else if (all.isEmpty) {
      _track.appendChild(el('p', cls: 'body', text: l10n.librariesNone));
    }
    for (final x in settings) {
      _track.appendChild(x.element);
    }
    final old = _zone;
    final zone = _zone = SettingsZone.column(settings, track: _track, viewHeight: 1080 - 90);
    if (old != null) {
      zone
        ..index = old.index.clamp(0, math.max(0, settings.length - 1))
        ..visited = true;
    }
    if (active) Nav.refocus(this);
  }

  @override
  void dispose() => s.removeListener(_build);
}

enum _AlbumSort {
  artist('AlbumArtist,SortName', false),
  name('SortName', false),
  added('DateCreated,SortName', true),
  year('ProductionYear,SortName', true);

  const _AlbumSort(this.field, this.descending);

  final String field;
  final bool descending;

  String label(L10n l10n, bool book) => switch (this) {
        artist => book ? l10n.sortAuthor : l10n.sortArtist,
        name => l10n.sortAToZ,
        added => l10n.sortRecentlyAdded,
        year => l10n.sortReleaseDate,
      };
}

class MusicLibraryPage extends Page {
  MusicLibraryPage(this.s, this.l10n, this.actions, this.library) : super(div('page library')) {
    root
      ..appendChild(div('library-header', [el('h1', cls: 'headline library-title', text: library.name), _count]))
      ..appendChild(_toolbarHost)
      ..appendChild(div('library-viewport', [_track]));
    _load();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final ServerLibrary library;
  final _count = el('span', cls: 'library-count');
  final _toolbarHost = div('library-toolbar');
  final _track = div('tile-grid albums');
  _AlbumSort _sort = _AlbumSort.artist;
  ElementsZone? _toolbar;
  ScrollGridZone? _grid;
  bool _disposed = false;

  bool get _book => Libraries.isAudiobooks(library);

  @override
  List<Zone> get zones => [?_toolbar, ?_grid];

  @override
  bool get hasRail => false;

  Future<void> _load() async {
    _buildToolbar();
    final page = await s.catalog.query(
      parentId: library.id,
      types: _book ? Audiobooks.shelfTypes : const ['MusicAlbum'],
      sortBy: _sort.field,
      descending: _sort.descending,
      recursive: !_book,
      limit: 5000,
      localize: false,
    );
    if (_disposed) return;
    _show(page.items);
  }

  void _buildToolbar() {
    final button = tvButton(Ic.sort, _sort.label(l10n, _book));
    _toolbarHost
      ..clear()
      ..appendChild(button);
    final old = _toolbar;
    final zone = _toolbar = ElementsZone([button], onActivate: (_) => _pickSort());
    if (old != null && current == old) {
      current = null;
      Nav.focusZone(this, zone);
    }
  }

  void _pickSort() {
    UiSounds.play(UiSound.select);
    actions.push(SidePanelPage<_AlbumSort>(l10n.sortBy, [
      for (final x in _AlbumSort.values) PanelOption(value: x, title: x.label(l10n, _book), selected: x == _sort),
    ], (value) {
      UiSounds.play(UiSound.select);
      actions.pop();
      if (value == _sort) return;
      _sort = value;
      _load();
    }));
  }

  void _show(List<EmbyItem> albums) {
    _count.textContent = '${albums.length}';
    _track.clear();
    if (albums.isEmpty) {
      _track.appendChild(el('p', cls: 'body', text: _book ? l10n.noBooks : l10n.noAlbums));
      _grid = null;
      if (active) Nav.refocus(this);
      return;
    }
    final columns = s.settings.posterSize.columns + 1;
    final width = (screenWidth - contentLeft - 120 - cardGap * (columns - 1)) / columns;
    final cards = [
      for (final a in albums)
        el('button', cls: 'card album', children: [
          div('frame', [
            netImage(s.catalog.albumCover(a, width: width * 1.5),
                titleArt(a.name, subtitle: a.albumArtist, iconCode: _book ? Ic.menuBook : Ic.album)),
          ])
            ..px('width', width)
            ..px('height', width),
          div('caption always', [span('cap-title', a.name), if ((a.albumArtist ?? a.productionYear?.toString()) != null) span('cap-sub', a.albumArtist ?? '${a.productionYear}')])
            ..px('top', width + 14)
            ..px('width', width),
        ])
          ..px('width', width)
          ..px('height', width + 84)
          ..tabIndex = -1,
    ];
    for (final c in cards) {
      _track.appendChild(c);
    }
    final grid = _grid = ScrollGridZone(cards, columns: columns, track: _track, viewHeight: 1080 - 160, onActivate: (i) {
      UiSounds.play(UiSound.select);
      actions.push(AlbumPage(s, l10n, actions, albums[i].id, book: _book));
    });
    if (active) {
      current = null;
      Nav.focusZone(this, grid);
    }
  }

  @override
  void dispose() => _disposed = true;
}

class AlbumPage extends Page {
  AlbumPage(this.s, this.l10n, this.actions, this.albumId, {this.book = false}) : super(div('page album-page')) {
    root.appendChild(div('album-viewport', [_track]));
    _track.appendChild(el('p', cls: 'body album-loading', text: l10n.loadingLine1));
    _fetch().then(_show, onError: (Object e) {
      if (!_disposed) {
        _track
          ..clear()
          ..appendChild(el('p', cls: 'body album-loading', text: '$e'));
      }
    });
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final String albumId;
  final bool book;
  final _track = div('album-track');
  final _zones = <Zone>[];
  bool _disposed = false;

  @override
  List<Zone> get zones => _zones;

  @override
  bool get hasRail => false;

  Future<(EmbyItem, List<EmbyItem>, bool)> _fetch() async {
    final c = s.catalog;
    final results = await Future.wait([
      c.item(albumId),
      c
          .query(
            parentId: albumId,
            types: const ['Audio'],
            sortBy: 'ParentIndexNumber,IndexNumber,SortName',
            recursive: !book,
            limit: 500,
            localize: false,
          )
          .then((p) => p.items),
    ]);
    final album = results[0] as EmbyItem;
    final tracks = results[1] as List<EmbyItem>;
    if (!book) return (album, tracks, false);
    if (tracks.isEmpty) {
      final children = await c.query(parentId: albumId, types: Audiobooks.shelfTypes, recursive: false, limit: 1, localize: false);
      if (Audiobooks.opensAsShelf(tracks, children.items)) return (album, tracks, true);
      if (album.isAudioBook) return (album, [album], false);
    }
    return (album, Audiobooks.chapters(tracks), false);
  }

  void _show((EmbyItem, List<EmbyItem>, bool) data) {
    if (_disposed) return;
    final (album, tracks, shelf) = data;
    if (shelf) {
      actions.pop();
      actions.push(MusicLibraryPage(s, l10n, actions, ServerLibrary(id: album.id, name: album.name, collectionType: 'audiobooks')));
      return;
    }
    final total = tracks.fold(Duration.zero, (sum, t) => sum + (t.runtime ?? Duration.zero));
    final discs = tracks.map((t) => t.parentIndexNumber).toSet().length > 1;
    final resume = book ? Audiobooks.resumePoint(tracks) : null;
    final meta = [
      album.productionYear?.toString(),
      book ? l10n.chapterCount(tracks.length) : l10n.trackCount(tracks.length),
      formatRuntime(l10n, total),
    ].whereType<String>().join('  ·  ');
    void bump() => UiSounds.play(UiSound.bump);
    final buttons = [
      tvButton(Ic.play, resume == null ? l10n.play : l10n.resumeAction, primary: true),
      if (!book) tvButton(Ic.shuffle, l10n.shuffle),
    ];
    final rows = [
      for (final (i, t) in tracks.indexed)
        el('button', cls: 'track-row', children: [
          span('track-number', discs && t.parentIndexNumber != null ? '${t.parentIndexNumber}.${t.indexNumber ?? i + 1}' : '${t.indexNumber ?? i + 1}'),
          div('track-name', [
            span('label', t.name),
            if (t.albumArtist != null && t.albumArtist != album.albumArtist) span('track-artist', '  ·  ${t.albumArtist}'),
          ]),
          span('track-time', _duration(t.runtime) ?? ''),
          if (t.isFavorite) icon(Ic.favorite, cls: 'track-favorite'),
        ])
          ..tabIndex = -1,
    ];
    _track
      ..clear()
      ..appendChild(div('album-head', [
        div('album-cover', [
          netImage(s.catalog.albumCover(album, width: 680), titleArt(album.name, iconCode: book ? Ic.menuBook : Ic.album)),
        ]),
        div('album-info', [
          el('h1', cls: 'display', text: album.name),
          if (album.albumArtist != null) el('p', cls: 'title album-artist', text: album.albumArtist),
          el('p', cls: 'meta', text: meta),
          div('album-actions', buttons),
        ]),
      ]))
      ..appendChild(div('track-list', rows));
    void play(List<EmbyItem> list, int from, {Duration start = Duration.zero}) {
      if (list.isEmpty) return bump();
      UiSounds.play(UiSound.select);
      actions.play(list[from], start: start, queue: list);
    }

    final trackZone = ScrollGridZone(rows, columns: 1, track: _track, viewHeight: 1080, onActivate: (i) => play(tracks, i));
    _zones.addAll([
      ElementsZone(buttons, onActivate: (i) {
        if (i == 1) return play([...tracks]..shuffle(math.Random()), 0);
        resume == null ? play(tracks, 0) : play(tracks, resume.index, start: resume.start);
      }),
      trackZone,
    ]);
    if (active) Nav.focusFirst(this);
  }

  static String? _duration(Duration? d) {
    if (d == null) return null;
    final x = d.inSeconds;
    return '${x ~/ 60}:${(x % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() => _disposed = true;
}
