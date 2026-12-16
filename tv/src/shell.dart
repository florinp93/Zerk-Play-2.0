import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../lib/data/catalog_api.dart';
import '../../lib/app/app_services.dart';
import '../../lib/l10n/app_localizations.dart';
import '../../lib/ui/core/effects.dart';
import '../../lib/ui/core/ui_sounds.dart';
import 'dom.dart';

import 'keys.dart';
import 'nav.dart';
import '../../lib/core/emby/models/emby_item.dart';
import '../../lib/data/seerr_api.dart';
import 'pages/collection.dart';
import '../../lib/data/title_tags.dart';
import '../../lib/data/moods.dart';
import 'pages/browse.dart';
import 'pages/calendar.dart';
import 'pages/saved.dart';
import 'pages/search.dart';
import 'pages/details.dart';
import 'pages/event.dart';
import '../../lib/data/library_model.dart';
import 'pages/home.dart';
import 'pages/libraries.dart';
import 'pages/library.dart';
import 'pages/onboarding.dart';
import 'pages/person.dart';
import 'pages/profile.dart';
import 'pages/request.dart';
import 'pages/series.dart';
import 'pages/settings.dart';
import 'pages/sign_in.dart';
import 'pages/title_page.dart';
import 'player/launch.dart';
import 'rail.dart';
import 'tizen.dart';
import 'widgets.dart';

class Shell {
  Shell(this.s, this.l10n);

  final AppServices s;
  final L10n l10n;

  final _screen = div('screen');
  final _pages = div('pages');
  late final _railView = Rail(l10n);
  web.HTMLElement get _rail => _railView.root;
  final _stack = <Page>[];
  final _tabPages = <Tab, Page>{};
  Tab _tab = Tab.home;
  bool _inRail = false;
  bool _signedIn = false;
  bool _onboarding = false;
  String _language = '';
  late final _toast = Toast(_screen);

  Page get _page => _stack.last;

  List<Tab> get _tabs => [
        for (final t in Tab.values)
          if ((t != Tab.discover || s.seerr != null) &&
              (t != Tab.calendar || s.tmdb != null || s.seerr != null) &&
              t != Tab.liveTv &&
              ((t != Tab.myList && t != Tab.profile) || s.profiles.profile != null)) t,
      ];

  void _servicesChanged() {
    if (_signedIn && !s.isSignedIn) {
      _signedIn = false;
      _signOutReset();
      return;
    }
    _signedIn = s.isSignedIn;
    if (s.settings.resolvedUiLanguage != _language) {
      web.window.location.reload();
      return;
    }
    if (_onboarding && s.settings.onboarded) {
      _onboarding = false;
      _showTab(Tab.home);
      return;
    }
    _applyLook();
    _railView
      ..tabs = _tabs
      ..profile = s.profiles.profile;
    if (!s.isSignedIn || _railView.tabs.contains(_tab)) {
      _railView.render();
    } else {
      _select(Tab.home);
    }
  }

  void start() {
    registerTizenKeys();
    s.addListener(_servicesChanged);
    web.document.body!.appendChild(_screen
      ..appendChild(_pages)
      ..appendChild(_rail));
    _buildRail();
    _applyLook();
    _fit();
    web.window.addEventListener('resize', ((web.Event _) => _fit()).toJS);
    web.document.addEventListener('keydown', ((web.KeyboardEvent e) => _onKey(e)).toJS);
    _signedIn = s.isSignedIn;
    _language = s.settings.resolvedUiLanguage;
    if (s.isSignedIn) {
      _afterSignIn();
    } else {
      _showSignIn();
    }
  }

  void _applyLook() {
    final body = web.document.body!;
    final app = s.settings;
    body
      ..toggle('no-cover-titles', !app.coverTitles)
      ..toggle('no-cover-years', !app.coverYears)
      ..toggle('reduce-effects', Effects.reduced);
  }

  int _fitWidth = 0, _fitHeight = 0;

  void _fit() {
    final width = web.window.innerWidth, height = web.window.innerHeight;
    final active = web.document.activeElement;
    final typing = active != null && (active.tagName == 'INPUT' || active.tagName == 'TEXTAREA');
    if (!typing || width != _fitWidth || height > _fitHeight) {
      _fitWidth = width;
      _fitHeight = height;
    }
    final scale = [width / 1920, _fitHeight / 1080].reduce((a, b) => a < b ? a : b);
    var top = ((_fitHeight - 1080 * scale) / 2).clamp(0, double.infinity).toDouble();
    _screen.style.transform = 'scale($scale)';
    _screen.px('left', ((width - 1920 * scale) / 2).clamp(0, double.infinity));
    _screen.px('top', top);
    if (typing && height < _fitHeight) {
      final rect = active.getBoundingClientRect();
      final overflow = rect.bottom + 24 - height;
      if (overflow > 0) _screen.px('top', top - [overflow, rect.top - 24].reduce((a, b) => a < b ? a : b));
    }
  }

  void _buildRail() {
    _railView
      ..tabs = _tabs
      ..profile = s.profiles.profile
      ..render();
  }

  void _renderRail() {
    _railView.current = _tab;
    if (_inRail) {
      _railView.render();
    } else {
      _railView.collapse();
    }
  }

  void _focusRail() {
    final zone = _page.current;
    if (zone != null) {
      zone.focused = false;
      zone.render();
    }
    _inRail = true;
    _page.active = false;
    _railView
      ..current = _tab
      ..focusCurrent();
    focusQuietly(_railView.focusTarget);
  }

  void _leaveRail() {
    _inRail = false;
    _page.active = true;
    _renderRail();
    Nav.refocus(_page);
  }

  void _select(Tab tab) {
    _showTab(tab);
    _leaveRail();
  }

  void _setPage(Page page) {
    _pages.clear();
    for (final p in _stack) {
      _pages.appendChild(p.root);
    }
    _syncStack();
    page.shown();
    Nav.refocus(page);
  }

  void _syncStack() {
    final top = _stack.length - 1;
    var visibleFrom = top;
    while (visibleFrom > 0 && _stack[visibleFrom].overlay) {
      visibleFrom--;
    }
    for (var i = 0; i < _stack.length; i++) {
      _stack[i].root.hide(i < visibleFrom);
      _stack[i].active = i == top && !_inRail;
    }
    _rail.hide(!_stack[visibleFrom].hasRail);
  }

  void _push(Page page) {
    final below = _page.current;
    if (below != null) {
      below.focused = false;
      below.render();
    }
    _stack.add(page);
    _pages.appendChild(page.root);
    _syncStack();
    page.shown();
    Nav.focusFirst(page);
  }

  void _removePage(Page page) {
    final at = _stack.indexOf(page);
    if (at <= 0) return;
    while (_stack.length > at) {
      _stack.removeLast()
        ..root.remove()
        ..dispose();
    }
    _syncStack();
    Nav.refocus(_page);
    _page.resumed();
  }

  void _pop() {
    _stack.removeLast()
      ..root.remove()
      ..dispose();
    _syncStack();
    Nav.refocus(_page);
    _page.resumed();
  }

  void _open(Object data) {
    if (data is ServerLibrary) {
      openLibrary(s, l10n, _pageActions, data);
      return;
    }
    final page = switch (data) {
      EmbyItem i when i.isSeries => SeriesPage(s, l10n, i.id, _pageActions),
      EmbyItem i when i.isSeason && i.seriesId != null => SeriesPage(s, l10n, i.seriesId!, _pageActions, seasonId: i.id),
      EmbyItem i when i.isCollection => CollectionPage(s, l10n, i, _pageActions),
      Person p => PersonPage(s, l10n, p, _pageActions),
      TitleTag tag => TagPage(s, l10n, _pageActions, tag),
      Mood mood => MoodPage(s, l10n, _pageActions, mood),
      SeerrMedia m when s.seerr != null => RequestPage(s, l10n, m, _pageActions),
      EmbyItem i => DetailsPage(s, l10n, i.id, _pageActions, initial: i),
      _ => null,
    };
    if (page == null) {
      UiSounds.play(UiSound.bump);
      return;
    }
    UiSounds.play(UiSound.select);
    _push(page);
  }

  late final PageActions _pageActions = PageActions(
    open: _open,
    openSeries: (seriesId, episodeId) {
      UiSounds.play(UiSound.select);
      _push(SeriesPage(s, l10n, seriesId, _pageActions, focusEpisodeId: episodeId));
    },
    replace: (next) {
      _stack.removeLast()
        ..root.remove()
        ..dispose();
      _open(next);
    },
    push: _push,
    toast: _toast.show,
    pop: _pop,
    play: (item, {start, mediaSourceId, audioIndex, subtitleIndex, queue = const []}) => playItem(
        s, l10n, _pageActions, _removePage, item,
        start: start, mediaSourceId: mediaSourceId, audioIndex: audioIndex, subtitleIndex: subtitleIndex, queue: queue),
  );

  void _showTab(Tab tab) {
    for (final p in _tabPages.values) { p.active = false; }
    _tab = tab;
    for (final p in _stack) {
      if (!_tabPages.containsValue(p)) p.dispose();
    }
    _stack
      ..clear()
      ..add(_tabPages[tab] ??= _buildTab(tab));
    final page = _tabPages.remove(tab)!;
    _tabPages[tab] = page;
    while (_tabPages.length > 3) {
      final oldest = _tabPages.keys.first;
      _tabPages.remove(oldest)!.dispose();
    }
    _setPage(_page);
    _renderRail();
  }

  Page _buildTab(Tab tab) => switch (tab) {
        Tab.home => HomePage(s, l10n,
            onFirstLoad: () => _rail.classList.add('ready'),
            onOpen: _open,
            onPlay: (item) {
              UiSounds.play(UiSound.select);
              _pageActions.play(item);
            },
            onOpenEvent: (event) => _push(EventPage(s, l10n, event, _pageActions))),
        Tab.movies => LibraryPage(s, l10n, LibraryKind.movies, _pageActions),
        Tab.search => SearchPage(s, l10n, _pageActions),
        Tab.myList => SavedPage(s, l10n, _pageActions, collections: false),
        Tab.collections => SavedPage(s, l10n, _pageActions, collections: true),
        Tab.discover => DiscoverPage(s, l10n, _pageActions),
        Tab.shows => LibraryPage(s, l10n, LibraryKind.shows, _pageActions),
        Tab.libraries => LibrariesPage(s, l10n, _pageActions),
        Tab.settings => SettingsPage(s, l10n, _pageActions),
        Tab.profile => ProfilePage(s, l10n, _pageActions),
        Tab.calendar => CalendarPage(s, l10n, _pageActions),
        Tab.liveTv => _buildTab(Tab.home),
      };

  void _signOutReset() {
    for (final p in _stack) {
      if (!_tabPages.containsValue(p)) p.dispose();
    }
    for (final p in _tabPages.values) {
      p.dispose();
    }
    _tabPages.clear();
    _inRail = false;
    _railView
      ..current = Tab.home
      ..collapse();
    _showSignIn();
  }

  void _afterSignIn() {
    if (s.settings.onboarded) return _showTab(Tab.home);
    _onboarding = true;
    _stack
      ..clear()
      ..add(OnboardingPage(s, l10n, _pageActions));
    _setPage(_page);
  }

  void _showSignIn() {
    _stack
      ..clear()
      ..add(SignInPage(s, l10n, onSignedIn: () {
        _tabPages.clear();
        _afterSignIn();
      }));
    _setPage(_page);
  }

  void _onKey(web.KeyboardEvent e) {
    final key = remoteKey(e);
    if (key == null) return;
    final active = web.document.activeElement;
    final typing = active != null && (active.tagName == 'INPUT' || active.tagName == 'TEXTAREA');
    if (typing && e.key == ' ') return;
    if (typing && (key == Key.left || key == Key.right)) {
      final input = active as web.HTMLInputElement;
      final start = input.selectionStart ?? 0, end = input.selectionEnd ?? 0;
      final atEdge = start == end && (key == Key.left ? start <= 0 : start >= input.value.length);
      if (!atEdge) return;
    }
    final backspace = e.key == 'Backspace' || e.keyCode == 8;
    if (typing && backspace) return;
    e.preventDefault();
    if (typing && key == Key.back) {
      (active as web.HTMLElement).blur();
      return;
    }
    if (backspace) {
      _back(exit: false);
      return;
    }
    if (_page.handleKey(key)) return;
    if (isMediaKey(key)) return;
    switch (key) {
      case Key.back:
        _back();
      case Key.enter:
        if (_inRail) {
          final tab = _railView.activate();
          if (tab != null) {
            UiSounds.play(UiSound.select);
            _select(tab);
          }
        } else {
          _page.current?.activate();
        }
      case Key.left || Key.right || Key.up || Key.down:
        final d = switch (key) { Key.left => Dir.left, Key.right => Dir.right, Key.up => Dir.up, _ => Dir.down };
        if (_inRail) {
          if (d == Dir.right) {
            UiSounds.play(UiSound.move);
            _leaveRail();
          } else if (_railView.step(d)) {
            UiSounds.play(UiSound.move);
            focusQuietly(_railView.focusTarget);
          } else {
            UiSounds.play(UiSound.bump);
          }
          return;
        }
        if (Nav.move(_page, d)) return;
        if (d == Dir.left && _page.hasRail) {
          UiSounds.play(UiSound.move);
          _focusRail();
          return;
        }
        UiSounds.play(UiSound.bump);
      default:
    }
  }

  void _back({bool exit = true}) {
    if (_page.back()) return;
    if (_stack.length > 1) {
      UiSounds.play(UiSound.back);
      _pop();
      return;
    }
    if (!_page.hasRail) {
      if (exit) exitTizenApp();
      return;
    }
    if (!_inRail) {
      UiSounds.play(UiSound.back);
      _focusRail();
      return;
    }
    if (_tab != Tab.home) {
      UiSounds.play(UiSound.back);
      _select(Tab.home);
      return;
    }
    if (exit) exitTizenApp();
  }
}
