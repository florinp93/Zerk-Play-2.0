import 'dart:math' as math;

import '../../../lib/app/app_services.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../cards.dart';
import '../dom.dart';
import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';
import 'library.dart';
import 'title_page.dart';

class SavedPage extends Page {
  SavedPage(this.s, this.l10n, this.actions, {required this.collections}) : super(div('page library')) {
    root
      ..appendChild(div('library-header', [el('h1', cls: 'headline library-title', text: collections ? l10n.collections : l10n.myList), _count]))
      ..appendChild(_toolbarHost)
      ..appendChild(div('library-viewport', [_gridHost]))
      ..appendChild(_message);
    s.libraryChanged.addListener(_reload);
    if (!collections) s.profiles.addListener(_profileChanged);
    _reload();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final bool collections;
  final _count = el('span', cls: 'library-count');
  final _toolbarHost = div('library-toolbar');
  final _gridHost = div('library-grid');
  final _message = el('p', cls: 'body library-empty');
  List<Object> _items = const [];
  VirtualGridZone? _grid;
  ElementsZone? _toolbar;
  int _generation = 0;
  bool _disposed = false;
  String _keys = '';

  @override
  List<Zone> get zones => [?_toolbar, ?_grid];

  void _profileChanged() {
    final keys = [for (final e in s.profiles.profile?.list ?? const []) e.key].join(',');
    if (_keys == keys) return;
    _keys = keys;
    _reload();
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    _message.textContent = l10n.loadingLine1;
    try {
      final items = collections ? await s.catalog.allCollections() : await s.myList();
      if (_disposed || generation != _generation) return;
      _items = items;
      _message.textContent = items.isEmpty ? (collections ? l10n.noCollectionsFound : l10n.myListEmpty) : '';
      _count.textContent = '${items.length}';
      _build();
    } catch (_) {
      if (_disposed || generation != _generation) return;
      _message.textContent = l10n.errorUnreachable;
      final retry = tvButton(Ic.refresh, l10n.tryAgain);
      _toolbarHost..clear()..appendChild(retry);
      _toolbar = ElementsZone([retry], onActivate: (_) => _reload());
      if (active) Nav.refocus(this);
    }
  }

  void _build() {
    final old = _grid;
    final wasGrid = current == old;
    final wide = collections && s.settings.collectionsView == CollectionsView.wide;
    final columns = wide ? 3 : s.settings.posterSize.columns;
    final width = (screenWidth - contentLeft - 120 - cardGap * (columns - 1)) / columns;
    final cards = Cards(s, l10n);
    _gridHost.clear();
    final grid = _grid = VirtualGridZone(_gridHost, count0: _items.length, columns: columns,
        cellW: width, cellH: wide ? width * .42 + 44 : width * 1.5 + 70,
        build: (i) {
          final item = _items[i];
          if (item is SeerrMedia) return cards.requestPoster(item, width: width);
          if (wide) return cards.collection(item as EmbyItem, width: width);
          return cards.poster(item as EmbyItem, width: width);
        }, onActivateItem: (i) => actions.open(_items[i]));
    if (old != null && grid.count > 0) {
      grid..index = math.min(old.index, grid.count - 1)..visited = old.visited;
    }
    _toolbarHost.clear();
    if (collections) {
      final button = tvButton(wide ? Ic.gridView : Ic.viewModule, wide ? l10n.viewCovers : l10n.viewWide);
      _toolbarHost.appendChild(button);
      _toolbar = ElementsZone([button], onActivate: (_) async {
        await s.updateSettings(s.settings.copyWith(collectionsView: wide ? CollectionsView.covers : CollectionsView.wide));
        if (!_disposed) _build();
      });
    } else {
      _toolbar = null;
    }
    current = wasGrid || current == null ? grid : _toolbar;
    grid.render();
    if (active) Nav.refocus(this);
  }

  @override
  void resumed() => _reload();

  @override
  void dispose() {
    _disposed = true;
    s.libraryChanged.removeListener(_reload);
    if (!collections) s.profiles.removeListener(_profileChanged);
  }
}
