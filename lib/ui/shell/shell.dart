import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart' show LauncherEpisodeArt, MenuLayout;
import '../../app/hub_link.dart';
import '../../app/notifications.dart';
import '../../app/promo.dart';
import '../../core/log/app_log.dart';
import '../../data/user_profile.dart';
import '../../data/library_model.dart' show LibraryKind;
import '../../l10n/l10n.dart';
import '../../playback/live_session.dart' show LiveShare;
import '../../playback/sync/watch_together.dart';
import '../../services/updater/updater.dart';
import '../core/phone_bleed.dart';
import '../core/input_mode.dart';
import '../core/navigation.dart';
import '../core/playback_launcher.dart';
import '../core/tv_home.dart';
import '../core/ui_sounds.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../pages/anime_page.dart';
import '../pages/calendar_page.dart';
import '../pages/collections_page.dart';
import '../pages/discover_page.dart';
import '../pages/emby_live_tv_page.dart';
import '../pages/home_page.dart';
import '../pages/libraries_page.dart';
import '../pages/favorites_page.dart';
import '../pages/library_page.dart';
import '../pages/live_tv_page.dart';
import '../pages/my_list_page.dart';
import '../pages/profile_page.dart';
import '../pages/promo_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../pages/notifications_page.dart';
import '../pages/together_page.dart';
import '../theme/tokens.dart';
import '../widgets/window_controls.dart';
import '../widgets/event_look.dart';
import '../widgets/exit_app.dart';
import '../widgets/profile_widgets.dart';
import '../widgets/wall_clock.dart';
import '../widgets/update_dialog.dart';
import '../widgets/media_row.dart' show contentLeft;
import '../widgets/net_image.dart';
import '../widgets/side_panel.dart';
import '../widgets/server_status.dart';
import '../widgets/zerk_logo.dart';

enum ShellTab {
  search(Icons.search_rounded),
  home(Icons.home_rounded),
  favorites(Icons.favorite_rounded),
  myList(Icons.bookmarks_rounded),
  movies(Icons.movie_rounded),
  shows(Icons.tv_rounded),
  anime(Icons.auto_awesome_rounded),
  collections(Icons.collections_bookmark_rounded),
  libraries(Icons.folder_copy_rounded),
  discover(Icons.explore_rounded),
  calendar(Icons.calendar_month_rounded),
  liveTv(Icons.live_tv_rounded),
  together(Icons.groups_rounded),
  notifications(Icons.notifications_rounded),
  profile(Icons.account_circle_rounded),
  settings(Icons.settings_rounded);

  const ShellTab(this.icon);

  final IconData icon;

  PromoSrc? get promoSrc => switch (this) {
        together => PromoSrc.lockedTogether,
        profile => PromoSrc.lockedProfiles,
        myList => PromoSrc.lockedMyList,
        _ => null,
      };

  String label(L10n l10n) => switch (this) {
        search => l10n.search,
        home => l10n.home,
        favorites => l10n.favorites,
        myList => l10n.myList,
        movies => l10n.movies,
        shows => l10n.shows,
        anime => l10n.anime,
        collections => l10n.collections,
        libraries => l10n.libraries,
        discover => l10n.discover,
        calendar => l10n.calendar,
        liveTv => l10n.liveTv,
        together => l10n.watchTogether,
        notifications => l10n.notifications,
        profile => l10n.profile,
        settings => l10n.settings,
      };
}

bool _tabPromoShown(AppServices s, ShellTab t) => t.promoSrc != null && (s.featuresLocked || s.pairedJustNow);

const _fixedTabs = {ShellTab.home, ShellTab.settings};

bool tabCanHide(ShellTab t) => !_fixedTabs.contains(t);

List<ShellTab> shellTabs(AppServices s, {bool respectHidden = true}) => [
  for (final t in ShellTab.values)
    if ((t != ShellTab.discover || s.seerr != null) && (t != ShellTab.calendar || s.tmdb != null || s.seerr != null) &&
        (t != ShellTab.anime || s.anime.shown) &&
        (t != ShellTab.liveTv || s.liveTvAvailable || s.embyTvAvailable) &&
        (t != ShellTab.together || s.together.available || _tabPromoShown(s, t)) &&
        (t != ShellTab.notifications || HubLink.linked) &&
        ((t != ShellTab.myList && t != ShellTab.profile) || s.profiles.profile != null || _tabPromoShown(s, t)) &&
        (!respectHidden || _fixedTabs.contains(t) || !s.settings.hiddenTabs.contains(t.name))) t,
];

class Shell extends StatefulWidget {
  const Shell({super.key, this.initialTab = ShellTab.home});

  final ShellTab initialTab;

  @override
  State<Shell> createState() => _ShellState();

  static void Function(ShellTab tab)? _go;

  static bool get active => _go != null;

  @visibleForTesting
  static set debugGo(void Function(ShellTab tab)? go) => _go = go;

  static void goHome() => go(ShellTab.home);

  static void go(ShellTab tab) => _go?.call(tab);
}

class _ShellState extends State<Shell> {
  late ShellTab _tab = widget.initialTab;
  late final _visited = <ShellTab>{widget.initialTab};
  final _railZoneKey = GlobalKey();
  final _pageZoneKeys = {for (final t in ShellTab.values) t: GlobalKey()};
  bool _railFocused = false;

  bool _railHovered = false;
  final _railNodes = {for (final t in ShellTab.values) t: FocusNode(debugLabel: 'rail:${t.name}')};
  StreamSubscription<RoomState>? _roomSub;
  String? _roomCode;

  void _goTo(ShellTab tab) {
    if (mounted && _tab != tab) _select(tab);
  }

  @override
  void initState() {
    super.initState();
    Shell._go = _goTo;
    if (kReleaseMode && Updater.supported) {
      Future.delayed(const Duration(seconds: 5), () => mounted ? checkForUpdate(context) : null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_roomSub == null) {
      _services = AppServicesScope.read(context);
      _roomSub = _services.together.updates.listen(_onRoom);
      playbackActiveNotifier.addListener(_onPlayback);
      _services.promo.moment.addListener(_onPromoMoment);
      if (TvHome.supported) _watchTvHome();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _services.promo.moment.value != null) _onPromoMoment();
      });
    }
  }

  void _onPromoMoment() {
    final src = _services.promo.moment.value;
    if (src == null || !mounted) return;
    final l10n = context.l10n;
    final promo = _services.promo;
    showPromoMoment(
      context,
      src == PromoSrc.momentSeerr ? l10n.promoMomentSeerr : l10n.promoMomentSecondDevice,
      onShow: () => openPromo(context, src),
      onIgnored: () => promo.dismiss(src),
    );
    promo.moment.value = null;
  }

  late final AppServices _services;
  AppLifecycleListener? _lifecycle;
  Timer? _tvHomeTimer;

  LauncherEpisodeArt? _tvHomeArt;

  void _onTvHomeSettings() {
    final art = _services.settings.launcherEpisodeArt;
    if (art == _tvHomeArt) return;
    _tvHomeArt = art;
    _scheduleTvHome();
  }

  void _watchTvHome() {
    _tvHomeArt = _services.settings.launcherEpisodeArt;
    _services.addListener(_onTvHomeSettings);
    _services.libraryChanged.addListener(_scheduleTvHome);
    _lifecycle = AppLifecycleListener(onHide: _publishTvHome);
    _tvHomeTimer = Timer(const Duration(seconds: 10), _publishTvHome);
    TvHome.onLaunch(_openLaunch);
    unawaited(_openLaunch());
  }

  void _scheduleTvHome() {
    _tvHomeTimer?.cancel();
    _tvHomeTimer = Timer(const Duration(seconds: 3), _publishTvHome);
  }

  Future<void> _publishTvHome() async {
    _tvHomeTimer?.cancel();
    if (!_services.isSignedIn) return;
    try {
      await TvHome.publish(_services.catalog, episodeArt: _services.settings.launcherEpisodeArt);
    } catch (e) {
      debugPrint('[tvhome] publish: $e');
    }
  }

  int _launchSeq = 0;

  Future<void> _openLaunch() async {
    final id = await TvHome.takeLaunch();
    if (id == null || !mounted) return;
    final seq = ++_launchSeq;
    debugPrint('[tvhome] launched for $id${playbackActive ? ' while playing ${playingItemId ?? 'something'}' : ''}');
    if (playbackActive && playingItemId == id) {
      resumePlayback();
      return;
    }
    try {
      final item = await _services.catalog.item(id);
      if (!mounted || seq != _launchSeq) return;
      if (playbackActive && playingItemId == id) {
        resumePlayback();
        return;
      }
      if (playbackActive && !await stopPlayback()) return;
      if (mounted && seq == _launchSeq && !playbackActive) await playItem(context, item);
    } catch (e) {
      debugPrint('[tvhome] could not open $id: $e');
    }
  }

  Future<void> _onRoom(RoomState room) async {
    final joined = room.code != _roomCode;
    _roomCode = room.code;
    if (!joined && room.rev == _roomRev) return;
    _roomRev = room.rev;
    final together = AppServicesScope.read(context).together;
    final itemId = room.itemId;
    if (itemId == null || room.by == together.me) return;
    final started = room.action == 'item' || (joined && room.members.any((m) => m.watching == itemId));
    if (!started) return;
    if (playbackActive) {
      if (room.live != null || liveActive) _followWhenClosed = true;
      return;
    }
    await _open(room);
  }

  int _roomRev = -1;

  bool _followWhenClosed = false;

  void _onPlayback() {
    if (!playbackActiveNotifier.value) {
      Future.delayed(const Duration(seconds: 4), () => mounted && !playbackActive ? _services.offerPromoMoment() : null);
    }
    if (playbackActiveNotifier.value || !_followWhenClosed) return;
    _followWhenClosed = false;
    final together = AppServicesScope.read(context).together;
    final room = together.room;
    if (room?.itemId == null || !room!.members.any((m) => m.id != together.me && m.watching == room.itemId)) return;
    unawaited(_open(room));
  }

  Future<void> _open(RoomState room) async {
    final live = LiveShare.fromRoom(room);
    if (live != null) {
      await playShared(context, live);
      return;
    }
    try {
      final item = await AppServicesScope.read(context).catalog.item(room.itemId!);
      if (mounted && !playbackActive) await playItem(context, item);
    } catch (e) {
      debugPrint("[together] could not open the room's item: $e");
    }
  }

  @override
  void dispose() {
    if (Shell._go == _goTo) Shell._go = null;
    unawaited(_roomSub?.cancel());
    playbackActiveNotifier.removeListener(_onPlayback);
    _services.promo.moment.removeListener(_onPromoMoment);
    _services.libraryChanged.removeListener(_scheduleTvHome);
    _services.removeListener(_onTvHomeSettings);
    _lifecycle?.dispose();
    _tvHomeTimer?.cancel();
    if (TvHome.supported && !_services.isSignedIn) unawaited(TvHome.clear());
    for (final n in _railNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  List<ShellTab> _tabs(AppServices s) => shellTabs(s);

  static bool _promoShown(AppServices s, ShellTab t) => _tabPromoShown(s, t);

  void _select(ShellTab tab) {
    final firstVisit = !_visited.contains(tab);
    final watch = Stopwatch()..start();
    AppLog.where = 'tab:${tab.name}';
    WidgetsBinding.instance.addPostFrameCallback((_) => AppLog.write(
        '[nav] tab ${tab.name}${firstVisit ? ' (first visit)' : ''}: first frame after ${watch.elapsedMilliseconds} ms'));
    setState(() {
      _tab = tab;
      _visited.add(tab);
    });
    if (Phone.on) return;
    final top = _services.settings.menuLayout == MenuLayout.top;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!ZoneNavigator.move(top ? TraversalDirection.down : TraversalDirection.right)) _enterPage(tab);
    });
  }

  void _enterPage(ShellTab tab) {
    final page = _pageZoneKeys[tab]?.currentContext;
    if (page == null || !mounted) return;
    final current = FocusManager.instance.primaryFocus;
    if (current != null && current.context != null && current.context!.mounted) return;
    for (final n in FocusManager.instance.rootScope.descendants) {
      if (n is! ZoneScopeNode || n.items.isEmpty) continue;
      var inside = false;
      n.context?.visitAncestorElements((e) {
        inside = e == page;
        return !inside;
      });
      if (inside) {
        ZoneNavigator.enter(n);
        return;
      }
    }
  }

  bool _onBack() {
    if (!_railFocused && !Phone.on) {
      _focusRail();
      UiSounds.play(UiSound.back);
      return true;
    }
    if (_tab != ShellTab.home) {
      UiSounds.play(UiSound.back);
      _select(ShellTab.home);
      return true;
    }
    UiSounds.play(UiSound.back);
    confirmExit(context);
    return true;
  }

  void _focusRail() {
    final zone = FocusZone.nodeOf(_railZoneKey);
    if (zone != null) ZoneNavigator.enter(zone);
  }

  @override
  Widget build(BuildContext context) {
    final services = AppServicesScope.of(context);
    final tabs = _tabs(services);
    if (!tabs.contains(_tab)) _tab = ShellTab.home;
    final layout = services.settings.menuLayout;
    final clock = services.settings.homeClock && _tab == ShellTab.home;
    final effect = activeEventEffect(services);

    final pages = Stack(children: [
      for (final t in tabs)
        if (_visited.contains(t))
          Offstage(
            key: _pageZoneKeys[t],
            offstage: t != _tab,
            child: TickerMode(
              enabled: t == _tab,
              child: ExcludeFocus(excluding: t != _tab, child: _page(t)),
            ),
          ),
      if (effect != null) Positioned.fill(child: EventEffectLayer(effect: effect)),
      if (clock && !Phone.on && layout != MenuLayout.top)
        const Positioned(top: 44, right: 72, child: IgnorePointer(child: WallClock(shadow: true))),
      Positioned(
        top: Phone.on ? 12 : 28,
        left: contentLeft,
        right: Phone.on ? Phone.side : clock && layout != MenuLayout.top ? 300 : 72,
        child: ServerStatusBanner(home: _tab == ShellTab.home),
      ),
    ]);
    if (Phone.on) return _phoneShell(context, services, tabs, pages);
    if (layout == MenuLayout.top) {
      return BackHandler(
        onBack: _onBack,
        child: Material(
          color: Zc.background,
          child: Stack(children: [
            Padding(
              padding: const EdgeInsets.only(top: _topBarHeight),
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    size: Size(MediaQuery.sizeOf(context).width, MediaQuery.sizeOf(context).height - _topBarHeight)),
                child: pages,
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              height: _topBarHeight,
              child: _menu(
                FocusZone(
                  key: _railZoneKey,
                  debugLabel: 'top-bar',
                  preferredEntry: () => _railNodes[_tab],
                  child: _TopBar(
                    tabs: tabs,
                    locked: _locked(services, tabs),
                    profile: services.profiles.profile,
                    current: _tab,
                    clock: clock,
                    onSelect: _select,
                    nodes: _railNodes,
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
    }
    return BackHandler(
      onBack: _onBack,
      child: Material(
        color: Zc.background,
        child: ValueListenableBuilder(
          valueListenable: InputMode.pointer,
          builder: (context, pointer, _) {
            final pinned = layout == MenuLayout.pinned;
            final open = pointer ? _railHovered : _railFocused;
            return TweenAnimationBuilder<double>(
              tween: Tween(end: open ? 1 : 0),
              duration: Zm.slow,
              curve: Curves.easeOutQuart,
              child: pages,
              builder: (context, t, pages) => Stack(
                children: [
                  Transform.translate(
                    offset: Offset(t * _railPush, 0),
                    child: pinned ? Padding(padding: const EdgeInsets.only(left: _railPinnedInset), child: pages) : pages,
                  ),
                  if (t > 0.01)
                    Positioned.fill(
                      child: IgnorePointer(child: ColoredBox(color: Color.fromRGBO(5, 5, 9, t * 0.55))),
                    ),
                  if (pointer && !open && !pinned)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 28,
                      child: MouseRegion(opaque: false, onEnter: (_) => setState(() => _railHovered = true)),
                    ),
                  if (pointer && !pinned)
                    Positioned(
                      left: 20,
                      top: 36,
                      child: IgnorePointer(
                        ignoring: open,
                        child: Opacity(
                          opacity: (1 - t * 2).clamp(0.0, 1.0),
                          child: _MenuButton(onOpen: () => setState(() => _railHovered = true)),
                        ),
                      ),
                    ),
                  Positioned(
                    left: pinned ? 0 : -_railHide * (1 - t),
                    top: 0,
                    bottom: 0,
                    child: _rail(services, tabs, open, pinned: pinned),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  static double get _railPush => Zs.railExpanded + 24 - contentLeft;
  static const _railPinnedInset = 24.0;
  static const _railHide = Zs.railExpanded + 140;
  static const _topBarHeight = 104.0;

  static const _phoneOrder = [
    ShellTab.home,
    ShellTab.search,
    ShellTab.movies,
    ShellTab.shows,
    ShellTab.liveTv,
    ShellTab.myList,
    ShellTab.favorites,
    ShellTab.libraries,
  ];

  Widget _phoneShell(BuildContext context, AppServices services, List<ShellTab> tabs, Widget pages) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final portrait = Phone.portrait;
    final barHeight = !portrait || keyboard > 0 ? 0.0 : Phone.barHeight;
    final left = portrait ? 0.0 : Phone.railWidth;
    final bottom = barHeight + keyboard;
    final safe = PhoneBleed.of(context);
    final bleed = portrait ? EdgeInsets.only(top: safe.top) : safe.copyWith(left: 0, bottom: keyboard > 0 ? 0 : safe.bottom);
    final size = Size(media.size.width - left, media.size.height - bottom);
    return BackHandler(
      onBack: _onBack,
      child: Material(
        color: Zc.background,
        child: Stack(children: [
          Positioned(
            left: left,
            top: 0,
            right: 0,
            bottom: bottom,
            child: ClipRect(
              clipper: BleedClipper(bleed),
              child: MediaQuery(
                data: media.copyWith(size: size, viewInsets: EdgeInsets.zero),
                child: PhoneBleed(insets: bleed, child: pages),
              ),
            ),
          ),
          if (portrait ? barHeight > 0 : true)
            Positioned(
              left: 0,
              top: portrait ? null : 0,
              right: portrait ? 0 : null,
              bottom: 0,
              width: portrait ? null : Phone.railWidth,
              height: portrait ? Phone.barHeight : null,
              child: _menu(FocusZone(
                key: _railZoneKey,
                debugLabel: 'phone-bar',
                preferredEntry: () => _railNodes[_tab],
                child: _PhoneBar(
                  tabs: [for (final t in _phoneOrder) if (tabs.contains(t)) t].take(4).toList(),
                  current: _tab,
                  vertical: !portrait,
                  nodes: _railNodes,
                  onSelect: _select,
                  onMenu: () => _phoneMenu(context, services, tabs),
                ),
              )),
            ),
        ]),
      ),
    );
  }

  Future<void> _phoneMenu(BuildContext context, AppServices services, List<ShellTab> tabs) async {
    final l10n = context.l10n;
    final locked = _locked(services, tabs);
    final ordered = [
      for (final entry in _railOrder)
        for (final t in entry is _Group ? entry.tabs : [entry as ShellTab])
          if (tabs.contains(t)) t,
      if (tabs.contains(ShellTab.profile)) ShellTab.profile,
      ShellTab.settings,
    ];
    final chosen = await showSidePanel<ShellTab>(context, title: l10n.menu, options: [
      for (final t in ordered)
        PanelOption(value: t, title: t.label(l10n), icon: locked.contains(t) ? Icons.lock_rounded : t.icon, selected: t == _tab),
    ]);
    if (chosen != null && mounted) _select(chosen);
  }

  Set<ShellTab> _locked(AppServices services, List<ShellTab> tabs) =>
      {for (final t in tabs) if (_promoShown(services, t) && !services.pairedJustNow) t};

  Widget _menu(Widget zone) => ValueListenableBuilder(
        valueListenable: HomePage.firstLoad,
        builder: (context, loading, menu) {
          final hidden = loading && _tab == ShellTab.home;
          return IgnorePointer(
            ignoring: hidden,
            child: ExcludeFocus(
              excluding: hidden,
              child: AnimatedOpacity(opacity: hidden ? 0 : 1, duration: const Duration(milliseconds: 600), child: menu),
            ),
          );
        },
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (f) => setState(() => _railFocused = f),
          child: zone,
        ),
      );

  Widget _rail(AppServices services, List<ShellTab> tabs, bool open, {required bool pinned}) => MouseRegion(
        onEnter: pinned ? (_) => setState(() => _railHovered = true) : null,
        onExit: (_) => setState(() => _railHovered = false),
        child: _menu(
          FocusZone(
            key: _railZoneKey,
            debugLabel: 'rail',
            preferredEntry: () => _railNodes[_tab],
            child: _Rail(
              tabs: tabs,
              locked: _locked(services, tabs),
              profile: services.profiles.profile,
              current: _tab,
              expanded: open,
              onSelect: _select,
              nodes: _railNodes,
            ),
          ),
        ),
      );

  Widget _page(ShellTab t) {
    final services = AppServicesScope.read(context);
    final src = t.promoSrc;
    if (src != null && _promoShown(services, t)) return PromoPage(key: ValueKey('promo:${t.name}'), src: src, embedded: true);
    return _feature(t);
  }

  Widget _feature(ShellTab t) => switch (t) {
    ShellTab.home => const HomePage(),
    ShellTab.search => const SearchPage(),
    ShellTab.movies => const LibraryPage(kind: LibraryKind.movies),
    ShellTab.shows => const LibraryPage(kind: LibraryKind.shows),
    ShellTab.anime => const AnimePage(),
    ShellTab.favorites => const FavoritesPage(),
    ShellTab.collections => const CollectionsPage(),
    ShellTab.libraries => const LibrariesPage(),
    ShellTab.discover => const DiscoverPage(),
    ShellTab.calendar => const CalendarPage(),
    ShellTab.liveTv => AppServicesScope.read(context).liveTvAvailable ? const LiveTvPage() : const ServerLiveTvPage(),
    ShellTab.together => const TogetherPage(),
    ShellTab.notifications => const NotificationsPage(),
    ShellTab.myList => const MyListPage(),
    ShellTab.profile => const ProfilePage(),
    ShellTab.settings => const SettingsPage(),
  };
}

enum _Group {
  library(Icons.video_library_rounded, [ShellTab.movies, ShellTab.shows, ShellTab.anime, ShellTab.collections, ShellTab.libraries]),
  explore(Icons.explore_rounded, [ShellTab.discover, ShellTab.calendar]);

  const _Group(this.icon, this.tabs);

  final IconData icon;
  final List<ShellTab> tabs;

  String label(L10n l10n) => switch (this) {
        library => l10n.navLibrary,
        explore => l10n.navExplore,
      };
}

const List<Object> _railOrder = [
  ShellTab.search,
  ShellTab.home,
  ShellTab.myList,
  ShellTab.favorites,
  _Group.library,
  _Group.explore,
  ShellTab.liveTv,
  ShellTab.together,
  ShellTab.notifications,
];

class _Rail extends StatefulWidget {
  const _Rail({
    required this.tabs,
    this.locked = const {},
    required this.profile,
    required this.current,
    required this.expanded,
    required this.onSelect,
    required this.nodes,
  });

  final Map<ShellTab, FocusNode> nodes;
  final List<ShellTab> tabs;
  final Set<ShellTab> locked;

  final UserProfile? profile;
  final ShellTab current;
  final bool expanded;
  final ValueChanged<ShellTab> onSelect;

  @override
  State<_Rail> createState() => _RailState();
}

class _RailState extends State<_Rail> {
  final _groupNodes = {for (final g in _Group.values) g: FocusNode(debugLabel: 'rail-group:${g.name}')};

  _Group? _focusGroup;

  @override
  void dispose() {
    for (final n in _groupNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  bool _open(_Group g) =>
      widget.expanded && (_focusGroup == g || (_focusGroup == null && g.tabs.contains(widget.current)));

  Widget _item(ShellTab t, {bool child = false}) => _RailItem(
        tab: t,
        node: widget.nodes[t]!,
        selected: t == widget.current,
        expanded: widget.expanded,
        child: child,
        locked: widget.locked.contains(t),
        profile: t == ShellTab.profile ? widget.profile : null,
        onSelect: () => widget.onSelect(t),
      );

  Widget _group(_Group g, List<ShellTab> tabs) {
    final open = _open(g);
    final holdsCurrent = tabs.contains(widget.current);
    final focusable = open || (!widget.expanded && holdsCurrent);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() {
        if (f) {
          _focusGroup = g;
        } else if (_focusGroup == g) {
          _focusGroup = null;
        }
      }),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        _RailItem(
          icon: g.icon,
          label: g.label(context.l10n),
          node: _groupNodes[g]!,
          selected: holdsCurrent,
          expanded: widget.expanded,
          open: open,
          onSelect: () => widget.onSelect(holdsCurrent ? widget.current : tabs.first),
        ),
        ClipRect(
          child: AnimatedAlign(
            duration: Zm.normal,
            curve: Zm.curve,
            alignment: Alignment.topLeft,
            heightFactor: open ? 1 : 0,
            child: ExcludeFocus(
              excluding: !focusable,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final t in tabs) _item(t, child: true),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs;
    final expanded = widget.expanded;
    final items = [
      for (final entry in _railOrder)
        if (entry is ShellTab && tabs.contains(entry))
          _item(entry)
        else if (entry is _Group)
          switch (entry.tabs.where(tabs.contains).toList()) {
            [] => const SizedBox.shrink(),
            [final only] => _item(only),
            final some => _group(entry, some),
          },
    ];
    return AnimatedContainer(
      duration: Zm.normal,
      curve: Zm.curve,
      width: expanded ? Zs.railExpanded + 120 : 104,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          stops: const [0, 0.55, 1],
          colors: expanded
              ? const [Color(0xF20B0B12), Color(0xE00B0B12), Color(0x000B0B12)]
              : const [Color(0xCC0B0B12), Color(0x990B0B12), Color(0x000B0B12)],
        ),
      ),
      padding: const EdgeInsets.only(left: 20, top: 48, bottom: 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Logo(expanded: expanded),
          const Spacer(),
          ...items,
          const Spacer(),
          if (tabs.contains(ShellTab.profile)) _item(ShellTab.profile),
          _item(ShellTab.settings),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final brand = HubLink.config?.branding;
    final name = brand?.name ?? '';
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(
        children: [
          BrandLogo(size: 48),
          if (expanded)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Text.rich(
                  name.isNotEmpty
                      ? TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w800))
                      : const TextSpan(children: [
                          TextSpan(text: 'Zerk', style: TextStyle(fontWeight: FontWeight.w800)),
                          TextSpan(text: ' Play', style: TextStyle(fontWeight: FontWeight.w400, color: Zc.textMuted)),
                        ]),
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: Zt.title.copyWith(height: 1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    this.tab,
    this.icon,
    this.label,
    required this.node,
    required this.selected,
    required this.expanded,
    required this.onSelect,
    this.child = false,
    this.open,
    this.profile,
    this.locked = false,
  });

  final bool locked;

  final ShellTab? tab;
  final IconData? icon;
  final String? label;

  final bool child;

  final bool? open;

  final UserProfile? profile;
  final FocusNode node;
  final bool selected;
  final bool expanded;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final group = open != null;
    return Padding(
      padding: EdgeInsets.only(top: 3, bottom: 3, left: child && expanded ? 26 : 0),
      child: TvFocusable(
        focusNode: node,
        reveal: false,
        onSelect: onSelect,
        builder: (context, focused) {
          final fg = focused
              ? Zc.background
              : (selected ? Colors.white : (child ? Zc.textMuted : Zc.textFaint));
          return AnimatedContainer(
            duration: Zm.fast,
            curve: Zm.curve,
            height: child ? 50 : 58,
            width: expanded ? Zs.railExpanded - 20 - (child ? 26 : 0) : 64,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: focused
                  ? Colors.white
                  : (selected && !expanded && !(group && open!)
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(30),
            ),
            clipBehavior: Clip.hardEdge,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: Zs.railExpanded - 56 - (child ? 26 : 0),
              maxWidth: Zs.railExpanded - 56 - (child ? 26 : 0),
              child: Row(
                children: [
                  if (profile != null)
                    SizedBox(
                      width: 28,
                      height: 40,
                      child: OverflowBox(
                        maxWidth: 40,
                        child: UserAvatar(
                            url: profile!.avatarUrl, name: profile!.name, size: 40, ring: focused ? Zc.accent : null),
                      ),
                    )
                  else if (locked)
                    SizedBox(
                      width: 28,
                      height: 34,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Positioned(left: 0, top: 3, child: Icon(icon ?? tab!.icon, size: 28, color: fg)),
                        Positioned(
                          right: -8,
                          bottom: -2,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(color: focused ? Colors.white : Zc.background, shape: BoxShape.circle),
                            child: Icon(Icons.lock_rounded, size: 14, color: focused ? Zc.background : Zc.textMuted),
                          ),
                        ),
                      ]),
                    )
                  else if (tab == ShellTab.notifications)
                    ValueListenableBuilder<int>(
                      valueListenable: HubNotices.unread,
                      builder: (context, unread, _) => Stack(clipBehavior: Clip.none, children: [
                        Icon(tab!.icon, size: child ? 24 : 28, color: fg),
                        if (unread > 0)
                          Positioned(
                            right: -3,
                            top: -2,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: Zc.danger,
                                shape: BoxShape.circle,
                                border: Border.all(color: focused ? Colors.white : Zc.background, width: 2),
                              ),
                            ),
                          ),
                      ]),
                    )
                  else
                    Icon(icon ?? tab!.icon, size: child ? 24 : 28, color: fg),
                  if (expanded)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 18),
                        child: Text(
                          profile?.name ?? label ?? tab!.label(context.l10n),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: Zt.label.copyWith(color: fg, fontSize: child ? 20 : 22),
                        ),
                      ),
                    ),
                  if (expanded && group)
                    AnimatedRotation(
                      turns: open! ? 0.5 : 0,
                      duration: Zm.normal,
                      child: Icon(Icons.expand_more_rounded, size: 26, color: fg),
                    )
                  else if (expanded && selected && !focused)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Zc.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.tabs,
    required this.locked,
    required this.profile,
    required this.current,
    required this.clock,
    required this.onSelect,
    required this.nodes,
  });

  final List<ShellTab> tabs;
  final Set<ShellTab> locked;
  final UserProfile? profile;
  final ShellTab current;
  final bool clock;
  final ValueChanged<ShellTab> onSelect;
  final Map<ShellTab, FocusNode> nodes;

  Widget _item(ShellTab t, {bool iconOnly = false}) => _TopItem(
        tab: t,
        node: nodes[t]!,
        selected: t == current,
        iconOnly: iconOnly,
        locked: locked.contains(t),
        profile: t == ShellTab.profile ? profile : null,
        onSelect: () => onSelect(t),
      );

  KeyEventResult _onKey(List<ShellTab> order, KeyEvent event) {
    final right = event.logicalKey == LogicalKeyboardKey.arrowRight;
    if (event is KeyUpEvent || (!right && event.logicalKey != LogicalKeyboardKey.arrowLeft)) {
      return KeyEventResult.ignored;
    }
    final at = order.indexWhere((t) => nodes[t]!.hasPrimaryFocus);
    if (at < 0) return KeyEventResult.ignored;
    final next = at + (right ? 1 : -1);
    if (next < 0 || next >= order.length) {
      UiSounds.play(UiSound.bump);
    } else {
      nodes[order[next]]!.requestFocus();
      UiSounds.play(UiSound.move, direction: right ? TraversalDirection.right : TraversalDirection.left);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final middle = [
      for (final entry in _railOrder)
        for (final t in entry is _Group ? entry.tabs : [entry as ShellTab])
          if (t != ShellTab.search && tabs.contains(t)) t,
    ];
    final order = [
      if (tabs.contains(ShellTab.search)) ShellTab.search,
      ...middle,
      if (tabs.contains(ShellTab.profile)) ShellTab.profile,
      ShellTab.settings,
    ];
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => _onKey(order, event),
      child: _bar(middle),
    );
  }

  Widget _bar(List<ShellTab> middle) {
    return ListenableBuilder(
      listenable: WindowControls.reserved,
      builder: (context, row) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF101019),
          border: Border(bottom: BorderSide(color: Color(0x14FFFFFF))),
        ),
        padding: EdgeInsets.only(left: contentLeft - 8, right: max(Zs.pageInset - 8, WindowControls.reservedWidth() + 12)),
        child: row,
      ),
      child: Row(children: [
        BrandLogo(size: 44),
        const SizedBox(width: 28),
        if (tabs.contains(ShellTab.search)) _item(ShellTab.search, iconOnly: true),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [for (final t in middle) _item(t)]),
          ),
        ),
        if (clock) const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: WallClock(size: 28)),
        if (tabs.contains(ShellTab.profile)) _item(ShellTab.profile, iconOnly: true),
        _item(ShellTab.settings, iconOnly: true),
      ]),
    );
  }
}

class _TopItem extends StatelessWidget {
  const _TopItem({
    required this.tab,
    required this.node,
    required this.selected,
    required this.iconOnly,
    required this.locked,
    required this.profile,
    required this.onSelect,
  });

  final ShellTab tab;
  final FocusNode node;
  final bool selected;
  final bool iconOnly;
  final bool locked;
  final UserProfile? profile;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: TvFocusable(
          focusNode: node,
          onSelect: onSelect,
          builder: (context, focused) {
            final fg = focused ? Zc.background : (selected ? Colors.white : Zc.textMuted);
            return AnimatedContainer(
              duration: Zm.fast,
              curve: Zm.curve,
              height: 52,
              width: iconOnly ? 52 : null,
              padding: iconOnly ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: focused ? Colors.white : (selected ? Colors.white.withValues(alpha: 0.10) : Colors.transparent),
                borderRadius: BorderRadius.circular(26),
              ),
              alignment: Alignment.center,
              child: profile != null
                  ? UserAvatar(url: profile!.avatarUrl, name: profile!.name, size: 40, ring: focused ? Zc.accent : null)
                  : iconOnly
                      ? Icon(tab.icon, size: 28, color: fg)
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(tab.label(context.l10n), maxLines: 1, style: Zt.label.copyWith(color: fg, fontSize: 20)),
                          if (locked)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Icon(Icons.lock_rounded, size: 16, color: fg),
                            ),
                        ]),
            );
          },
        ),
      );
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => onOpen(),
        child: GestureDetector(
          onTap: onOpen,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.35), shape: BoxShape.circle),
            child: const Icon(Icons.menu_rounded, color: Colors.white, size: 28),
          ),
        ),
      );
}

class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final logo = HubLink.config?.branding.logo;
    return EventBadge(
      badge: activeEventBadge(AppServicesScope.of(context)),
      size: size,
      child: logo == null
          ? ZerkLogo(size: size)
          : SizedBox.square(
              dimension: size,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(size * 0.22),
                child: NetImage(url: logo, width: size, height: size, fit: BoxFit.contain, fallback: ZerkLogo(size: size)),
              ),
            ),
    );
  }
}

class _PhoneBar extends StatelessWidget {
  const _PhoneBar({
    required this.tabs,
    required this.current,
    required this.vertical,
    required this.nodes,
    required this.onSelect,
    required this.onMenu,
  });

  final List<ShellTab> tabs;
  final ShellTab current;
  final bool vertical;
  final Map<ShellTab, FocusNode> nodes;
  final ValueChanged<ShellTab> onSelect;
  final VoidCallback onMenu;

  Widget _item(IconData icon, String label, bool selected, VoidCallback onTap, {FocusNode? node, bool dot = false}) => Expanded(
        child: TvFocusable(
          focusNode: node,
          reveal: false,
          onSelect: onTap,
          builder: (context, focused) {
            final color = focused || selected ? Zc.text : Zc.textFaint;
            return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              AnimatedContainer(
                duration: Zm.fast,
                width: 72,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: focused ? Zc.accent : (selected ? Zc.accent.withValues(alpha: 0.35) : Colors.transparent),
                  borderRadius: BorderRadius.circular(21),
                ),
                child: Badge(isLabelVisible: dot, backgroundColor: Zc.danger, child: Icon(icon, size: 30, color: color)),
              ),
              const SizedBox(height: 4),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.caption.copyWith(fontSize: 17, color: color)),
            ]);
          },
        ),
      );

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        Bleed(
          insets: vertical ? PhoneBleed.of(context).copyWith(right: 0) : PhoneBleed.of(context).copyWith(top: 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF101019),
              border: vertical
                  ? const Border(right: BorderSide(color: Color(0x14FFFFFF)))
                  : const Border(top: BorderSide(color: Color(0x14FFFFFF))),
            ),
          ),
        ),
        ValueListenableBuilder<int>(
          valueListenable: HubNotices.unread,
          builder: (context, unread, _) => Flex(direction: vertical ? Axis.vertical : Axis.horizontal, children: [
            for (final t in tabs) _item(t.icon, t.label(context.l10n), t == current, () => onSelect(t), node: nodes[t]),
            _item(Icons.menu_rounded, context.l10n.menu, !tabs.contains(current), onMenu, dot: unread > 0),
          ]),
        ),
      ]);
}
