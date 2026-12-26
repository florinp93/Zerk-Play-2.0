import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../../lib/ui/core/age_rating.dart';
import '../../../lib/app/app_services.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/anime_rows.dart';
import '../../../lib/data/catalog_api.dart' show ServerLibrary;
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
import 'details.dart';
import 'folders.dart';
import 'title_page.dart';

const double _gridTop = 160;
const double _gridRight = 120;
const double _rowGap = 26;

class VirtualGridZone extends Zone {
  VirtualGridZone(this.host, {required this.count0, required this.columns, required this.cellW, required this.cellH, required this.build, this.onActivateItem, this.onMoveTo});

  final web.HTMLElement host;
  int count0;
  final int columns;
  final double cellW;
  final double cellH;
  final web.HTMLElement Function(int index) build;
  final void Function(int index)? onActivateItem;
  final void Function(int index)? onMoveTo;
  final _cells = <int, web.HTMLElement>{};
  double _scroll = 0;

  static const double view = 1080 - _gridTop;

  @override
  int get count => count0;

  double _top(int i) => 16 + (i ~/ columns) * (cellH + _rowGap);

  @override
  double centerX(int i) => contentLeft + (i % columns) * (cellW + cardGap) + cellW / 2;

  @override
  bool step(Dir d) {
    final next = switch (d) {
      Dir.left when index % columns > 0 => index - 1,
      Dir.right when index % columns < columns - 1 && index + 1 < count => index + 1,
      Dir.up when index - columns >= 0 => index - columns,
      Dir.down when index + columns < count => index + columns,
      Dir.down when index ~/ columns < (count - 1) ~/ columns => count - 1,
      _ => -1,
    };
    if (next < 0) return false;
    index = next;
    return true;
  }

  @override
  void render() {
    if (count > 0) {
      final top = _top(index);
      const margin = 120.0;
      if (top - _scroll < margin) _scroll = top - margin;
      if (top + cellH - _scroll > view - margin) _scroll = top + cellH - view + margin;
      _scroll = math.max(0, _scroll);
    }
    host.moveTo(0, -_scroll);
    mount();
  }

  void reset() {
    for (final c in _cells.values) {
      c.remove();
    }
    _cells.clear();
    index = 0;
    visited = false;
    _scroll = 0;
  }

  void mount() {
    final rowH = cellH + _rowGap;
    final firstRow = math.max(0, (_scroll / rowH).floor() - 1);
    final lastRow = ((_scroll + view) / rowH).ceil() + 1;
    final first = firstRow * columns, last = math.min(count - 1, (lastRow + 1) * columns - 1);
    _cells.removeWhere((i, c) {
      if (i >= first && i <= last && i < count) return false;
      c.remove();
      return true;
    });
    for (var i = first; i <= last; i++) {
      final cell = _cells[i] ??= (build(i)
        ..px('left', contentLeft + (i % columns) * (cellW + cardGap))
        ..px('top', _top(i)));
      if (cell.parentNode == null) host.appendChild(cell);
      cell.toggle('focused', focused && i == index);
    }
  }

  @override
  web.HTMLElement? get focusTarget => _cells[index];

  @override
  void onFocus() => onMoveTo?.call(index);

  @override
  void activate() => onActivateItem?.call(index);
}

class LibraryPage extends Page {
  LibraryPage(this.s, this.l10n, this.kind, this.actions,
      {this.parentId, this.title, List<String>? animeTypes, AnimeFilter animeFilter = const AnimeFilter()})
      : _m = LibraryModel(s, kind, parentId: parentId, animeTypes: animeTypes, animeFilter: animeFilter),
        _cards = Cards(s, l10n),
        super(div('page library')) {
    _title.textContent = title ??
        switch (kind) {
          LibraryKind.movies => l10n.movies,
          LibraryKind.shows => l10n.shows,
          LibraryKind.folder => l10n.libraries,
          LibraryKind.anime => l10n.anime,
        };
    if (_pickable && s.isSignedIn) _m.picked = s.settings.libraryPickOf(s.janus.session.userId, kind.name);
    s.libraryChanged.addListener(_onLibraryChanged);
    if (_pickable && s.isSignedIn) s.libraries().then((_) => _checkPick());
    root
      ..appendChild(div('library-header', [_title, _count]))
      ..appendChild(_toolbarHost)
      ..appendChild(div('library-viewport', [_gridHost]))
      ..appendChild(_empty..hide(true));
    _buildGrid();
    _m.addListener(_changed);
    _m.start();
  }

  final AppServices s;
  final L10n l10n;
  final LibraryKind kind;
  final String? parentId;
  final String? title;
  final PageActions actions;
  final LibraryModel _m;
  final Cards _cards;
  final _title = el('h1', cls: 'headline library-title');
  final _count = el('span', cls: 'library-count');
  final _toolbarHost = div('library-toolbar');
  final _gridHost = div('library-grid');
  final _empty = el('p', cls: 'body library-empty');
  ElementsZone? _toolbar;
  late VirtualGridZone _grid;
  int _generation = -1;
  bool _focusGrid = true;
  LibraryView? _view;
  PosterSize? _size;

  @override
  List<Zone> get zones => [?_toolbar, _grid];

  @override
  bool get hasRail => parentId == null && kind != LibraryKind.anime;

  String get _sizeKey => parentId != null ? 'library:$parentId' : kind.name;

  PosterSize get _posterSize => s.isSignedIn ? s.settings.posterSizeOf(s.janus.session.userId, _sizeKey) : s.settings.posterSize;

  bool get _sizeOverridden => s.isSignedIn && s.settings.posterSizeOverrideOf(s.janus.session.userId, _sizeKey) != null;

  @override
  void dispose() {
    s.libraryChanged.removeListener(_onLibraryChanged);
    _m.dispose();
  }

  bool get _pickable => parentId == null && (kind == LibraryKind.movies || kind == LibraryKind.shows);

  List<ServerLibrary> get _choices =>
      _pickable ? Libraries.ofKind(s.knownLibraries, s.hiddenLibraries, shows: kind == LibraryKind.shows) : const [];

  void _onLibraryChanged() {
    if (_pickable && s.isSignedIn) s.libraries().then((_) => _checkPick());
    _m.reload(keepPosition: true);
  }

  void _checkPick() {
    if (_m.picked != null && Libraries.pickOrNull(_m.picked, _choices) == null) _m.pick(null);
    _buildToolbar();
  }

  void _pickLibrary() {
    final picked = _m.picked;
    _pick<String>(l10n.navLibrary, {'': l10n.allLibraries, for (final l in _choices) l.id: l.name}, picked ?? '', (chosen) {
      final next = chosen.isEmpty ? null : chosen;
      _m.pick(next);
      if (s.isSignedIn) s.updateSettings(s.settings.withLibraryPick(s.janus.session.userId, kind.name, next));
    });
  }

  void _openItem(EmbyItem item) {
    if (item.isFolder && !item.isSeries && !item.isSeason && !item.isCollection) {
      UiSounds.play(UiSound.select);
      actions.push(LibraryPage(s, l10n, LibraryKind.folder, actions, parentId: item.id, title: item.name));
    } else {
      actions.open(item);
    }
  }

  static String _short(String text) => text.length <= 22 ? text : '${text.substring(0, 21).trimRight()}…';

  LibraryView get _currentView => s.settings.libraryView;

  void _buildGrid() {
    final view = _view = _currentView;
    final size = _size = _posterSize;
    final columns = switch (view) {
      LibraryView.posters => size.columns,
      LibraryView.cards => (size.columns / 1.75).floor().clamp(1, 24),
      LibraryView.list => 1,
    };
    final cellW = view == LibraryView.list
        ? screenWidth - contentLeft - _gridRight
        : (screenWidth - contentLeft - _gridRight - cardGap * (columns - 1)) / columns;
    final cellH = switch (view) {
      LibraryView.posters => cellW * 1.5 + 70,
      LibraryView.cards => cellW * 9 / 16 + 76,
      LibraryView.list => 200.0,
    };
    _gridHost.clear();
    _grid = VirtualGridZone(
      _gridHost,
      count0: _m.items.length,
      columns: columns,
      cellW: cellW,
      cellH: cellH,
      build: (i) => _cell(view, i, cellW),
      onActivateItem: (i) => _openItem(_m.items[i]),
      onMoveTo: _m.nearIndex,
    );
  }

  web.HTMLElement _cell(LibraryView view, int i, double cellW) {
    final item = _m.items[i];
    return switch (view) {
      LibraryView.posters => _cards.poster(item, width: cellW),
      LibraryView.cards => _cards.landscape(item,
          width: cellW, preferEpisodeStill: false, subtitle: [?item.productionYear?.toString(), ?AgeRating.local(item.officialRating, l10n.localeName)].join('  ·  ')),
      LibraryView.list => _listRow(item, cellW),
    };
  }

  web.HTMLElement _listRow(EmbyItem item, double width) {
    final meta = standardMeta(l10n, item).whereType<String>().where((x) => x.isNotEmpty).join('  ·  ');
    return div('card list-row', [
      div('list-poster', [netImage(s.catalog.poster(item, width: 160), titleArt(item.name))]),
      div('list-text', [
        el('div', cls: 'list-title', text: item.name),
        if (meta.isNotEmpty) el('div', cls: 'list-meta', text: meta),
        if (item.overview != null) el('div', cls: 'list-overview', text: item.overview),
      ]),
    ])
      ..px('width', width);
  }

  void _buildToolbar() {
    final view = _currentView;
    final choices = _choices;
    final picked = _m.picked;
    final pickedName = [for (final l in choices) if (l.id == picked) l.name].firstOrNull;
    final parent = parentId;
    final buttons = <(web.HTMLElement, void Function())>[
      if (s.settings.foldersView && parent != null && kind != LibraryKind.anime && s.knownLibraries.any((l) => l.id == parent))
        (
          tvButton(Ic.folderOpen, l10n.foldersButton),
          () {
            UiSounds.play(UiSound.select);
            actions.push(foldersPage(s, l10n, actions, parent, title ?? ''));
          },
        ),
      if (choices.length > 1 || picked != null)
        (tvButton(Ic.videoLibraryOutlined, _short(pickedName ?? l10n.allLibraries), primary: picked != null), _pickLibrary),
      (tvButton(Ic.sort, _m.sort.label(l10n)), () => _pick(l10n.sortBy, {for (final x in _m.sorts) x: x.label(l10n)}, _m.sort, _m.setSort)),
      if (_m.choice.directed)
        (
          tvButton(_m.choice.descending ? Ic.arrowDown : Ic.arrowUp, _m.choice.descending ? l10n.sortDescending : l10n.sortAscending,
              collapsed: true),
          _m.flipSort,
        ),
      if (kind != LibraryKind.folder)
        (
          tvButton(Ic.category, _m.genre ?? l10n.allGenres),
          () => _pick<String>(l10n.genre, {'': l10n.allGenres, for (final g in _m.genres) g: g}, _m.genre ?? '', (v) => _m.setGenre(v.isEmpty ? null : v)),
        ),
      (
        tvButton(Ic.filter, _m.filter.label(l10n)),
        () => _pick(l10n.filterShow, {for (final f in LibraryFilter.values) f: f.option(l10n)}, _m.filter, _m.setFilter),
      ),
      if (kind == LibraryKind.movies)
        (
          tvButton(s.settings.groupCollections ? Ic.collections : Ic.collectionsOutlined, l10n.groupCollections,
              collapsed: true, primary: s.settings.groupCollections),
          _toggleGrouping,
        ),
      if (view != LibraryView.list) (tvButton(Ic.photoSize, _sizeLabel(_posterSize), collapsed: true, primary: _sizeOverridden), _pickSize),
      (tvButton(_viewIcon(view), _viewLabel(view), collapsed: true), _pickView),
    ];
    final old = _toolbar;
    _toolbarHost.clear();
    for (final b in buttons) {
      _toolbarHost.appendChild(b.$1);
    }
    final zone = _toolbar = ElementsZone([for (final b in buttons) b.$1], onActivate: (i) => buttons[i].$2());
    if (old != null) {
      zone
        ..index = old.index
        ..visited = true;
      if (current == old) {
        current = null;
        Nav.focusZone(this, zone);
      }
    }
  }

  void _pick<T>(String title, Map<T, String> options, T current, void Function(T value) apply) {
    actions.push(SidePanelPage<T>(title, [
      for (final e in options.entries) PanelOption(value: e.key, title: e.value, selected: e.key == current),
    ], (value) {
      UiSounds.play(UiSound.select);
      actions.pop();
      if (value != current) apply(value);
    }));
  }

  Future<void> _toggleGrouping() async {
    UiSounds.play(UiSound.select);
    await s.updateSettings(s.settings.copyWith(groupCollections: !s.settings.groupCollections));
    _m.reload();
  }

  String _sizeLabel(PosterSize v) => switch (v) {
        PosterSize.tiny => l10n.sizeTiny,
        PosterSize.small => l10n.sizeSmall,
        PosterSize.medium => l10n.sizeNormal,
        PosterSize.large => l10n.sizeLarge,
      };

  void _pickSize() {
    if (!s.isSignedIn) return;
    final global = s.settings.posterSize;
    final override = s.settings.posterSizeOverrideOf(s.janus.session.userId, _sizeKey);
    _pick<String>(l10n.posterSize, {
      '': '${l10n.sizeDefault} (${_sizeLabel(global)})',
      for (final v in PosterSize.values) v.name: _sizeLabel(v),
    }, override?.name ?? '', (chosen) async {
      await s.updateSettings(s.settings.withPosterSizeOverride(s.janus.session.userId, _sizeKey, PosterSize.values.asNameMap()[chosen]));
      _buildGrid();
      _changed();
    });
  }

  String _viewLabel(LibraryView v) => switch (v) {
        LibraryView.posters => l10n.viewPosters,
        LibraryView.cards => l10n.viewCards,
        LibraryView.list => l10n.viewList,
      };

  int _viewIcon(LibraryView v) => switch (v) {
        LibraryView.posters => Ic.gridView,
        LibraryView.cards => Ic.viewModule,
        LibraryView.list => Ic.viewList,
      };

  void _pickView() {
    final currentView = _currentView;
    actions.push(SidePanelPage<LibraryView>(l10n.libraryViewSetting, [
      for (final v in LibraryView.values) PanelOption(value: v, title: _viewLabel(v), iconCode: _viewIcon(v), selected: v == currentView),
    ], (value) async {
      UiSounds.play(UiSound.select);
      actions.pop();
      if (value == currentView) return;
      await s.updateSettings(s.settings.copyWith(libraryView: value));
      _buildGrid();
      _changed();
    }));
  }

  void _changed() {
    _count.textContent = _m.total >= 0 ? '${_m.total}' : '';
    _empty
      ..textContent = l10n.nothingWithFilters
      ..hide(_m.total != 0);
    _buildToolbar();
    if (_view != _currentView || _size != _posterSize) _buildGrid();
    final reset = _m.generation != _generation;
    _generation = _m.generation;
    if (reset) {
      _grid.reset();
      if (current == _grid) _focusGrid = true;
    }
    _grid.count0 = _m.items.length;
    if (!active) {
      _grid.render();
      return;
    }
    if (_focusGrid && _grid.count > 0) {
      _focusGrid = false;
      current = null;
      Nav.focusZone(this, _grid);
      return;
    }
    if (current == null || (reset && current == _grid)) {
      current = null;
      if (_grid.count > 0) {
        Nav.focusZone(this, _grid);
      } else {
        Nav.focusFirst(this);
      }
      return;
    }
    _grid.render();
  }
}
