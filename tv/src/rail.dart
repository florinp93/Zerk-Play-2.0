import 'package:web/web.dart' as web;

import '../../lib/app/app_services.dart';
import '../../lib/app/app_settings.dart';
import '../../lib/app/hub_link.dart';
import '../../lib/data/user_profile.dart';
import '../../lib/l10n/app_localizations.dart';
import 'assets.dart';
import 'dom.dart';
import 'icons.dart';
import 'nav.dart';
import 'widgets.dart';

enum Tab {
  search(Ic.search),
  home(Ic.home),
  favorites(Ic.favorite),
  myList(Ic.bookmarks),
  movies(Ic.movie),
  shows(Ic.tv),
  anime(Ic.animeSpark),
  collections(Ic.collections),
  libraries(Ic.folderCopy),
  discover(Ic.explore),
  calendar(Ic.calendar),
  liveTv(Ic.liveTv),
  together(Ic.groups),
  notifications(Ic.notifications),
  profile(Ic.account),
  settings(Ic.settings);

  const Tab(this.iconCode);

  final int iconCode;

  String label(L10n l10n) => switch (this) {
        search => l10n.search,
        home => l10n.home,
        favorites => l10n.favorites,
        anime => l10n.anime,
        together => l10n.watchTogether,
        notifications => l10n.notifications,
        movies => l10n.movies,
        shows => l10n.shows,
        myList => l10n.myList,
        collections => l10n.collections,
        libraries => l10n.libraries,
        discover => l10n.discover,
        calendar => l10n.calendar,
        liveTv => l10n.liveTv,
        profile => l10n.profile,
        settings => l10n.settings,
      };
}

bool tabCanHide(Tab t) => t != Tab.home && t != Tab.settings;

List<Tab> shellTabs(AppServices s, {bool respectHidden = true}) => [
      for (final t in Tab.values)
        if ((t != Tab.discover || s.seerr != null) &&
            (t != Tab.calendar || s.tmdb != null || s.seerr != null) &&
            (t != Tab.anime || s.anime.shown) &&
            (t != Tab.liveTv || s.liveTvAvailable || s.embyTvAvailable) &&
            (t != Tab.together || s.together.available) &&
            (t != Tab.notifications || HubLink.linked) &&
            ((t != Tab.myList && t != Tab.profile) || s.profiles.profile != null) &&
            (!respectHidden || !tabCanHide(t) || !s.settings.hiddenTabs.contains(t.name))) t,
    ];

enum RailGroup {
  library(Ic.library, [Tab.movies, Tab.shows, Tab.anime, Tab.collections, Tab.libraries]),
  explore(Ic.explore, [Tab.discover, Tab.calendar]);

  const RailGroup(this.iconCode, this.tabs);

  final int iconCode;
  final List<Tab> tabs;

  String label(L10n l10n) => switch (this) {
        library => l10n.navLibrary,
        explore => l10n.navExplore,
      };
}

const List<Object> _order = [
  Tab.search,
  Tab.home,
  Tab.myList,
  Tab.favorites,
  RailGroup.library,
  RailGroup.explore,
  Tab.liveTv,
  Tab.together,
  Tab.notifications,
];

class _Row {
  const _Row({this.tab, this.group, this.child = false, this.bottom = false});

  final Tab? tab;
  final RailGroup? group;
  final bool child;
  final bool bottom;

  String get key => tab != null ? 'tab:${tab!.name}' : 'group:${group!.name}';
}

class Rail {
  Rail(this.l10n) {
    root
      ..appendChild(div('rail-logo', [
        img(asset('logo.svg'), cls: 'logo'),
        el('span', cls: 'brand', children: [el('b', text: 'Zerk'), el('span', text: ' Play')]),
      ]))
      ..appendChild(_items)
      ..appendChild(_bottom);
  }

  final L10n l10n;
  final root = el('nav', cls: 'rail');
  final _items = div('rail-items');
  final _bottom = div('rail-bottom');
  List<_Row> _rows = const [];
  final _elements = <web.HTMLElement>[];
  List<Tab> tabs = Tab.values;
  UserProfile? profile;
  Tab current = Tab.home;
  int unread = 0;
  MenuLayout layout = MenuLayout.side;
  bool expanded = false;

  bool get top => layout == MenuLayout.top;
  String? _focusKey;

  List<Tab> _groupTabs(RailGroup g) => g.tabs.where(tabs.contains).toList();

  RailGroup? _groupOf(String? key) {
    for (final g in RailGroup.values) {
      if (_groupTabs(g).length < 2) continue;
      if (key == 'group:${g.name}' || g.tabs.any((t) => key == 'tab:${t.name}')) return g;
    }
    return null;
  }

  bool _open(RailGroup g) {
    if (!expanded) return false;
    final focusGroup = _groupOf(_focusKey);
    return focusGroup == g || (focusGroup == null && g.tabs.contains(current));
  }

  List<_Row> _visible() => top ? _flat() : _side();

  List<_Row> _flat() => [
        if (tabs.contains(Tab.search)) const _Row(tab: Tab.search),
        for (final entry in _order)
          for (final t in entry is RailGroup ? entry.tabs : [entry as Tab])
            if (t != Tab.search && tabs.contains(t)) _Row(tab: t),
        if (tabs.contains(Tab.profile)) const _Row(tab: Tab.profile, bottom: true),
        const _Row(tab: Tab.settings, bottom: true),
      ];

  List<_Row> _side() => [
        for (final entry in _order)
          if (entry is Tab) ...[
            if (tabs.contains(entry)) _Row(tab: entry),
          ] else if (entry is RailGroup)
            ...switch (_groupTabs(entry)) {
              [] => const <_Row>[],
              [final only] => [_Row(tab: only)],
              final some => [
                  _Row(group: entry),
                  if (_open(entry))
                    for (final t in some) _Row(tab: t, child: true),
                ],
            },
        if (tabs.contains(Tab.profile)) const _Row(tab: Tab.profile, bottom: true),
        const _Row(tab: Tab.settings, bottom: true),
      ];

  void render() {
    root
      ..toggle('expanded', expanded)
      ..toggle('top', top);
    web.document.body?.toggle('rail-open', expanded && !top);
    _rows = _visible();
    _items.clear();
    _bottom.clear();
    _elements.clear();
    for (final row in _rows) {
      final group = row.group;
      final selected = group != null ? group.tabs.contains(current) : row.tab == current;
      final focused = expanded && row.key == _focusKey;
      final person = row.tab == Tab.profile ? profile : null;
      final iconOnly = top && (row.bottom || row.tab == Tab.search);
      final e = el('button', cls: 'rail-item${row.child ? ' child' : ''}${selected ? ' selected' : ''}${iconOnly ? ' icon-only' : ''}', children: [
        person != null ? avatar(person.avatarUrl, person.name, 40, cls: 'rail-avatar') : icon(group?.iconCode ?? row.tab!.iconCode),
        el('span', cls: 'rail-label', text: group != null ? group.label(l10n) : person?.name ?? row.tab!.label(l10n)),
        if (group != null) icon(Ic.expandMore, cls: 'rail-chevron${_open(group) ? ' open' : ''}'),
        if (row.tab == Tab.notifications && unread > 0) el('span', cls: 'rail-badge', text: unread > 9 ? '9+' : '$unread'),
        if (group == null && selected && !focused) div('rail-dot'),
      ])
        ..tabIndex = -1;
      e.toggle('focused', focused);
      _elements.add(e);
      (row.bottom ? _bottom : _items).appendChild(e);
      if (top && row.tab == Tab.search) _items.insertBefore(e, _items.firstChild);
    }
  }

  void focusCurrent() {
    expanded = true;
    final group = RailGroup.values.where((g) => g.tabs.contains(current)).firstOrNull;
    _focusKey = 'tab:${current.name}';
    render();
    if (!_rows.any((r) => r.key == _focusKey) && group != null) _focusKey = 'group:${group.name}';
    render();
  }

  void collapse() {
    expanded = false;
    _focusKey = null;
    render();
  }

  web.HTMLElement? get focusTarget {
    final i = _rows.indexWhere((r) => r.key == _focusKey);
    return i < 0 ? null : _elements[i];
  }

  void reveal() {
    if (!top) return;
    final target = focusTarget ?? _elements.where((e) => e.classList.contains('selected')).firstOrNull;
    if (target == null || target.parentElement != _items) return;
    final width = _items.clientWidth;
    final left = target.offsetLeft;
    final shift = (left + target.offsetWidth / 2 - width / 2).clamp(0, (_items.scrollWidth - width).clamp(0, 1 << 20));
    _items.scrollLeft = shift.round();
  }

  Dir get exitDir => top ? Dir.down : Dir.right;

  bool step(Dir d) {
    final back = top ? Dir.left : Dir.up;
    final forward = top ? Dir.right : Dir.down;
    if (d != back && d != forward) return false;
    final i = _rows.indexWhere((r) => r.key == _focusKey);
    final next = i + (d == back ? -1 : 1);
    if (next < 0 || next >= _rows.length) return false;
    _focusKey = _rows[next].key;
    render();
    return true;
  }

  Tab? activate() {
    final row = _rows.where((r) => r.key == _focusKey).firstOrNull;
    if (row == null) return null;
    final group = row.group;
    if (group != null) return group.tabs.contains(current) ? current : _groupTabs(group).first;
    return row.tab;
  }
}
