import 'dart:async';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/core/log/app_log.dart';
import '../../../lib/data/card_style.dart';
import '../../../lib/data/catalog_api.dart';
import '../../../lib/data/emby_live_tv.dart';
import '../../../lib/data/home_rows.dart';
import '../../../lib/data/recommendations.dart';
import '../../../lib/data/season_events.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/data/spotlight.dart';
import '../../../lib/data/moods.dart';
import '../../../lib/data/mood_labels.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';
import '../events.dart';
import '../hero.dart';
import '../library_art.dart';
import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';

const double _rowsTop = 24;
const double _anchor = 64;
const int _parallelRows = 3;

class _Slot {
  _Slot(this.row, this.root);

  final HomeRow row;
  final web.HTMLElement root;
  MixedItems? items;
  MediaRowZone? zone;
  ElementsZone? eventButtons;
  double? fixedHeight;
  bool failed = false;

  List<Zone> get zones => [?eventButtons, if (zone case final z? when z.count > 0) z];

  double get cardArea => switch (row.kind) {
        HomeRowKind.collections => collectionWidth * 0.42 + 44,
        HomeRowKind.continueWatching => cardAreaHeight(CardStyle.landscape),
        HomeRowKind.moods => landscapeWidth * 9 / 16 + 40,
        _ => cardAreaHeight(row.style),
      };

  double get height {
    if (failed) return 0;
    final i = items;
    if (i == null) return rowTitleHeight + cardArea + rowGap;
    if (i.isEmpty) return 0;
    return fixedHeight ?? zone!.height;
  }
}

final _none = ElementsZone(const []);

const double _spotHeight = 64 + rowGap;

class _SpotZone extends ElementsZone {
  _SpotZone(super.elements, {required this.onNext, super.onActivate, super.onMove});

  final bool Function() onNext;

  @override
  bool step(Dir d) {
    if (d == Dir.right && index == count - 1 && onNext()) {
      index = 0;
      return true;
    }
    return super.step(d);
  }
}

final class _MoodPreview {
  const _MoodPreview(this.titles, this.inLibrary, {this.backdrop, this.posters = const []});

  final List<String> titles;
  final int inLibrary;
  final Uri? backdrop;
  final List<Uri> posters;
}

String _mix(int a, int b, double t, {double alpha = 1}) {
  int channel(int shift) => (((a >> shift) & 0xFF) * (1 - t) + ((b >> shift) & 0xFF) * t).round();
  return 'rgba(${channel(16)}, ${channel(8)}, ${channel(0)}, $alpha)';
}

int _moodIcon(String id) => switch (id) {
      'trueStory' => 0xf7ee,
      'heist' => 0xf05e7,
      'whodunit' => Ic.search,
      'mindBending' => 0xf0893,
      'space' => 0xf0372,
      'survival' => 0xf86b,
      'revenge' => 0xf5ca,
      'conspiracy' => 0xf0293,
      'roadTrip' => 0xf6b3,
      'comingOfAge' => 0xf012e,
      'feelGood' => 0xf0152,
      'serialKiller' => 0xf762,
      'lateNightHorror' => 0xe42f,
      'classics' => Ic.album,
      'hiddenGems' => 0xf596,
      'quickWatch' => 0xf44a,
      'bingeWorthy' => Ic.liveTv,
      _ => 0xf8e6,
    };

class HomePage extends Page {
  HomePage(this.s, this.l10n, {required this.onFirstLoad, required this.onOpen, required this.onPlay, required this.onOpenEvent}) : super(div('page home')) {
    _cards = Cards(s, l10n);
    _hero = HeroPanel(l10n, s);
    _recipe = HomeRows(s, l10n: () => l10n);
    root
      ..appendChild(_backdrop.root)
      ..appendChild(_hero.root)
      ..appendChild(_viewport)
      ..appendChild(_fade);
    _applyHero();
    s.addListener(_settingsChanged);
    s.libraryChanged.addListener(_libraryChanged);
    s.mediaAdded.addListener(_libraryChanged);
    _rowsKey = HomeRows.layoutKey(s);
    _track.appendChild(_spot);
    _spotReady = s.isSignedIn && s.settings.heroSize != HeroSize.off
        ? SpotlightEntry.load(s)
            .then(_setSpotlight, onError: (Object e) => AppLog.write('[home] spotlight: $e'))
            .whenComplete(_spotSettled)
        : null;
    _spotPending = _spotReady != null;
    _slots = [for (final row in _recipe.build()) _newSlot(row)];
    _awaitFirstRows();
    _layout();
  }

  final AppServices s;
  final L10n l10n;
  final void Function() onFirstLoad;
  final void Function(Object data) onOpen;
  final void Function(EmbyItem item) onPlay;
  final void Function(SeasonEvent event) onOpenEvent;

  late final Cards _cards;
  late final HeroPanel _hero;
  late final HomeRows _recipe;
  final _backdrop = Backdrop();
  final _track = div('rows-track');
  late final _viewport = div('rows-viewport', [_track]);
  final _fade = div('rows-fade');
  HeroSize? _heroSize;
  late List<_Slot> _slots;
  String _rowsKey = '';
  final _started = <_Slot>{};
  int _loading = 0;
  bool _loaded = false;
  bool _heroSet = false;
  bool _disposed = false;
  Timer? _heroTimer;
  Timer? _liveTimer;
  List<(MediaRowZone, bool)> _later = const [];
  final _moodLoads = <String, Future<_MoodPreview>>{};
  final _moodPreviews = <String, _MoodPreview>{};
  final _spot = div('spotlight');
  Future<void>? _spotReady;
  bool _spotPending = false;
  List<SpotlightEntry> _entries = const [];
  _SpotZone? _spotZone;
  int _spotIndex = 0;
  int _spotTick = 0;
  Timer? _spotTimer;
  web.HTMLElement? _spotFill;

  @override
  List<Zone> get zones => [?_spotZone, for (final slot in _slots) ...slot.zones];

  double get _spotSpace => _spotZone == null ? 0 : _spotHeight;

  SpotlightEntry get _entry => _entries[_spotIndex % _entries.length];

  void _setSpotlight(List<SpotlightEntry> entries) {
    if (_disposed || entries.isEmpty || s.settings.heroSize == HeroSize.off) return;
    _entries = entries;
    _heroSet = true;
    _renderSpot();
    _showSpot();
    _layout();
    _runSpot();
  }

  void _spotSettled() {
    _spotPending = false;
    if (_disposed) return;
    if (active && current == null) Nav.focusFirst(this);
    _layout();
  }

  void _renderSpot() {
    final item = _entry.item;
    final resumable = item.resumePosition != null && item.resumePosition! > Duration.zero;
    final playLabel = switch (_entry.kind) {
      SpotlightKind.nextUp when item.episodeCode != null =>
        resumable ? l10n.resumeEpisode(item.episodeCode!) : l10n.playEpisode(item.episodeCode!),
      _ => resumable ? l10n.resumeAction : l10n.play,
    };
    final buttons = [
      tvButton(Ic.play, playLabel, primary: true),
      tvButton(Ic.info, item.isEpisode ? l10n.goToSeries : l10n.moreInfo),
    ];
    final zone = _spotZone ??= _SpotZone([], onNext: _nextSpot, onMove: (_) => _showSpot(), onActivate: (i) {
      final item = _entry.item;
      if (i == 0) {
        onPlay(item);
      } else if (item.isEpisode && item.seriesId != null) {
        onOpen(EmbyItem.fromJson({'Id': item.seriesId, 'Type': 'Series', 'Name': item.seriesName ?? ''}));
      } else {
        onOpen(item);
      }
    });
    zone.elements
      ..clear()
      ..addAll(buttons);
    _spotFill = null;
    final dots = div('spot-dots');
    if (_entries.length > 1) {
      for (var i = 0; i < _entries.length; i++) {
        final dot = div('spot-dot${i == _spotIndex % _entries.length ? ' on' : ''}');
        if (i == _spotIndex % _entries.length) dot.appendChild(_spotFill = div('spot-fill'));
        dots.appendChild(dot);
      }
    }
    final next = _entries.length > 1 ? _entries[(_spotIndex + 1) % _entries.length] : null;
    _spot
      ..clear()
      ..appendChild(div('spot-buttons', buttons))
      ..appendChild(dots)
      ..px('left', contentLeft);
    if (next != null) _spot.appendChild(el('span', cls: 'spot-next', text: l10n.spotlightNext(next.title)));
    zone.render();
    if (current == zone) focusQuietly(zone.focusTarget);
    _paintFill();
  }

  bool _nextSpot() {
    if (_entries.length < 2) return false;
    _spotIndex = (_spotIndex + 1) % _entries.length;
    _renderSpot();
    _showSpot();
    _runSpot();
    return true;
  }

  void _showSpot() {
    final e = _entry;
    final info = HeroInfo.fromItem(l10n, s, e.item).withEyebrow(e.eyebrow(l10n));
    _heroTimer?.cancel();
    _hero.show(info);
    _backdrop.show(info.backdrop);
    _heroKey = info.key;
  }

  String? _heroKey;

  bool get _spotShowing => current == _spotZone || (_heroKey?.startsWith('spotlight:') ?? false);

  int get _steps => s.settings.spotlightSeconds;

  void _runSpot() {
    _spotTimer?.cancel();
    _spotTick = 0;
    _paintFill();
    if (_disposed || _entries.length < 2 || _steps <= 0 || !_spotShowing) return;
    _spotTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !active) return;
      if (_spotTick + 1 >= _steps) {
        _nextSpot();
      } else {
        _spotTick++;
        _paintFill();
      }
    });
  }

  void _paintFill() {
    final fill = _spotFill;
    if (fill == null) return;
    final running = _spotTimer?.isActive ?? false;
    final t = running && _steps > 1 ? _spotTick / (_steps - 1) : 1.0;
    fill.style.width = '${(t.clamp(0.08, 1.0) * 100).toStringAsFixed(1)}%';
  }

  void _awaitFirstRows() {
    final first = _slots.where((s) => s.row.kind == HomeRowKind.continueWatching || (s.row.kind == HomeRowKind.cards && !s.row.recommends)).take(2);
    Future.wait([...first.map(_load), ?_spotReady])
        .timeout(const Duration(seconds: 45), onTimeout: () => const [])
        .whenComplete(() {
      if (_disposed) return;
      AppLog.mark('home rows loaded');
      _loaded = true;
      onFirstLoad();
      _pump();
    });
  }

  void _libraryChanged() {
    if (_disposed || !_loaded) return;
    _recipe.forgetTaste();
    _started.clear();
    if (s.isSignedIn && s.settings.heroSize != HeroSize.off) {
      unawaited(SpotlightEntry.load(s).then((entries) {
        if (_disposed || entries.isEmpty) return;
        if (current == _spotZone) return _setSpotlight(entries);
        _entries = entries;
        _renderSpot();
      }, onError: (Object e) => AppLog.write('[home] spotlight: $e')));
    }
    _pump();
  }

  void _pump() {
    if (!_loaded || _disposed) return;
    for (final slot in _slots) {
      if (_loading >= _parallelRows) break;
      if (!_started.contains(slot)) unawaited(_load(slot));
    }
  }

  Future<void> _load(_Slot slot) async {
    if (!_started.add(slot)) return;
    _loading++;
    try {
      final items = slot.row.kind == HomeRowKind.moods
          ? Mood.pick(favoriteGenres: [for (final g in (await _recipe.profile()).genres) g.genre])
          : await _recipe.load(slot.row);
      if (_disposed) return;
      _fill(slot, items);
    } catch (e) {
      if (_disposed) return;
      AppLog.write('[home] ${slot.row.title(l10n)}: $e');
      slot.failed = true;
      slot.root.clear();
      _layout();
    } finally {
      _loading--;
      scheduleMicrotask(_pump);
    }
  }

  void _skeleton(_Slot slot) {
    final (w, h) = switch (slot.row.kind) {
      HomeRowKind.collections => (collectionWidth, collectionWidth * 0.42),
      HomeRowKind.continueWatching => (landscapeWidth, landscapeWidth * 9 / 16),
      _ => (cardWidth(slot.row.style), cardAreaHeight(slot.row.style) - 100),
    };
    final boxes = div('skeleton-row');
    for (var i = 0; i < 8; i++) {
      boxes.appendChild(div('skeleton')
        ..px('left', contentLeft + i * (w + cardGap))
        ..px('width', w)
        ..px('height', h));
    }
    slot.root.appendChild(boxes..px('top', rowTitleHeight + 14));
  }

  void _fill(_Slot slot, MixedItems items) {
    slot.items = items;
    slot.root.clear();
    if (items.firstOrNull case final EventContent content) return _fillEvent(slot, content);
    final row = slot.row;
    final kind = row.kind;
    final (width, gap) = switch ((kind, row.style)) {
      (HomeRowKind.collections, _) => (collectionWidth, 28.0),
      (HomeRowKind.moods, _) => (landscapeWidth, cardGap),
      (HomeRowKind.continueWatching, _) => (landscapeWidth, cardGap),
      (_, CardStyle.ranked) => (cardWidth(CardStyle.ranked), 8.0),
      (_, CardStyle.spotlight) => (spotlightWidth, 30.0),
      _ => (cardWidth(row.style), cardGap),
    };
    final zone = slot.zone = MediaRowZone(
      title: row.title(l10n),
      items: items,
      cardWidth: width,
      gap: gap,
      areaHeight: slot.cardArea,
      build: (data, i) => (switch (kind) {
        HomeRowKind.collections when data is EmbyItem => _cards.collection(data),
        HomeRowKind.continueWatching when data is EmbyItem => _cards.continueWatching(data),
        HomeRowKind.moods when data is Mood => _moodTile(data),
        _ when data is ServerLibrary => _libraryTile(data),
        _ when data is TvChannel => _channelTile(data),
        _ => _cards.mixed(data, row.style, i + 1),
      })
        ..px('top', 14),
      onFocusItem: _focusData,
      onActivateItem: (data) => data is TvChannel
          ? onPlay(data.asItem())
          : kind == HomeRowKind.continueWatching &&
                  data is EmbyItem &&
                  s.settings.continueWatchingAction == ContinueWatchingAction.play
              ? onPlay(data)
              : onOpen(data),
    );
    if (items.isNotEmpty) slot.root.appendChild(zone.root);
    if (!_heroSet && items.isNotEmpty) {
      _heroSet = true;
      _focusData(items.first, immediate: true);
    }
    final hadFocus = current != null;
    _layout();
    if (active && !hadFocus && !_spotPending && items.isNotEmpty && _firstFocusable == slot) Nav.focusFirst(this);
    if (current != null) _layout();
  }

  web.HTMLElement _libraryTile(ServerLibrary library) => div('card landscape', [
        _cards.frame([libraryArtTile(s, l10n, library)]),
      ]);

  web.HTMLElement _channelTile(TvChannel channel) {
    final now = DateTime.now();
    final current = channel.current != null && channel.current!.isOn(now) ? channel.current : null;
    return div('card landscape', [
      _cards.frame([
        netImage(channel.imageTag == null ? null : s.catalog.image(channel.id, ImageKind.primary, tag: channel.imageTag, width: 640),
            titleArt(channel.name, iconCode: Ic.liveTv)),
        div('play-circle', [icon(Ic.play)]),
        if (current != null)
          _cards.progress(now.difference(current.start).inSeconds / current.end.difference(current.start).inSeconds.clamp(1, 1 << 30), height: 6),
      ]),
      _cards.caption(channel.name, current?.title ?? channel.number, always: true),
    ]);
  }

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  HeroInfo _channelHero(TvChannel channel) {
    final now = DateTime.now();
    final current = channel.current != null && channel.current!.isOn(now) ? channel.current : null;
    return HeroInfo(
      key: 'channel:${channel.id}',
      title: channel.name,
      overview: current?.overview,
      meta: [
        ?channel.number,
        if (current != null) '${current.title}  ${_hm(current.start)}–${_hm(current.end)}',
      ],
    );
  }

  web.HTMLElement _moodTile(Mood mood) {
    final labels = moodLabels(l10n, mood);
    final color = mood.color;
    final pillHost = div('mood-pill');
    final line = div('mood-line', [web.Text(labels.tagline)]);
    final artHost = div('mood-art-host', [_moodArt(mood.backdropUrl())]);
    final fan = div('mood-fan');
    final content = div('mood-content', [
      div('mood-head', [div('mood-icon', [icon(_moodIcon(mood.id))])..style.background = _mix(color, color, 0), pillHost]),
      div('mood-title', [web.Text(labels.title)]),
      line,
    ]);
    void show(_MoodPreview p) {
      if (p.inLibrary > 0) pillHost.appendChild(pill(l10n.moodInLibrary(p.inLibrary), color: 'rgba(0, 0, 0, .55)'));
      if (p.titles.isNotEmpty) line.textContent = p.titles.join(' · ');
      if (p.backdrop != null && p.backdrop != mood.backdropUrl()) {
        artHost
          ..clear()
          ..appendChild(_moodArt(p.backdrop));
      }
      if (p.posters.isNotEmpty) {
        content.classList.add('with-fan');
        final n = p.posters.length;
        for (var i = n - 1; i >= 0; i--) {
          fan.appendChild(img(p.posters[i], cls: 'mood-fan-poster')
            ..style.right = '${((n - 1 - i) * 79 * 0.62).round()}px'
            ..style.bottom = i == 0 ? '0' : '6px'
            ..style.transform = 'rotate(${((i - (n - 1) / 2) * 3.4).toStringAsFixed(1)}deg)');
        }
      }
    }

    final shown = _moodPreviews[mood.id];
    if (shown != null) {
      show(shown);
    } else {
      _moodLoads.putIfAbsent(mood.id, () async {
        final items = await mood.items(s.recommender, tv: mood.movie == null, pages: 1);
        final c = s.catalog;
        Uri? backdrop(Object i) => i is EmbyItem ? c.backdrop(i, width: 1280) : (i as SeerrMedia).backdrop(width: 1280);
        Uri? poster(Object i) => i is EmbyItem ? c.poster(i, width: 120) : (i as SeerrMedia).poster(width: 185);
        final ordered = [...items.whereType<EmbyItem>(), ...items.whereType<SeerrMedia>()];
        return _MoodPreview(
          [for (final i in ordered.take(3)) i is EmbyItem ? i.name : (i as SeerrMedia).title],
          items.whereType<EmbyItem>().length,
          backdrop: ordered.map(backdrop).nonNulls.firstOrNull,
          posters: ordered.map(poster).nonNulls.take(3).toList(),
        );
      }).then((p) {
        _moodPreviews[mood.id] = p;
        show(p);
      }, onError: (Object _) {});
    }
    final frame = _cards.frame([
      div('mood-base')..style.background = _mix(color, 0xFF0B0B12, 0.55),
      artHost,
      div('mood-shade')
        ..style.setProperty('--mood-dark', _mix(color, 0xFF000000, 0.55, alpha: 0.95))
        ..style.setProperty('--mood-tint', _mix(color, color, 0, alpha: 0.45))
        ..style.setProperty('--mood-tint-focus', _mix(color, color, 0, alpha: 0.15)),
      fan,
      content,
    ], cls: 'mood-frame');
    frame.style.setProperty('--mood-glow', _mix(color, color, 0, alpha: 0.55));
    return div('card landscape mood', [frame]);
  }

  web.HTMLElement _moodArt(Uri? url) {
    if (url == null) return div('mood-art');
    late final web.HTMLImageElement image;
    image = img(url, cls: 'mood-art', onError: () => image.remove());
    return image;
  }

  void _settingsChanged() {
    final rows = _syncRows();
    if (_applyHero() || rows) _layout();
  }

  _Slot _newSlot(HomeRow row) {
    final slot = _Slot(row, div('home-row'));
    _track.appendChild(slot.root);
    _skeleton(slot);
    return slot;
  }

  bool _syncRows() {
    final key = HomeRows.layoutKey(s);
    if (key == _rowsKey) return false;
    _rowsKey = key;
    final old = {for (final slot in _slots) slot.row: slot};
    _slots = [for (final row in _recipe.build()) old.remove(row) ?? _newSlot(row)];
    var lost = false;
    for (final slot in old.values) {
      if (slot.zones.contains(current)) {
        current = null;
        lost = true;
      }
      slot.zone?.live = false;
      slot.root.remove();
      _started.remove(slot);
    }
    if (lost && active) scheduleMicrotask(() => Nav.focusFirst(this));
    _pump();
    return true;
  }

  bool _applyHero() {
    final size = s.settings.heroSize;
    if (size == _heroSize) return false;
    _heroSize = size;
    final height = switch (size) {
      HeroSize.full => 1080 * 0.46,
      HeroSize.half => 1080 * 0.34,
      HeroSize.quarter => 1080 * 0.25,
      HeroSize.off => 0.0,
    };
    _hero.root
      ..px('height', height)
      ..className = 'hero ${size.name}'
      ..hide(size == HeroSize.off);
    _viewport.px('top', height == 0 ? 40 : height);
    _fade
      ..px('top', height == 0 ? 40 : height)
      ..hide(height == 0);
    root.toggle('hero-off', size == HeroSize.off);
    return true;
  }

  void _fillEvent(_Slot slot, EventContent content) {
    final event = content.event;
    final next = content.next;
    final upNext = content.upNext();
    const inset = 40.0;
    final rowWidth = screenWidth - (contentLeft - 24) - 48 - 468 + inset;
    final buttons = [
      tvButton(EventIc.autoAwesome, l10n.openEvent, primary: true)..style.background = eventAccent(event),
      if (next != null) tvButton(Ic.play, l10n.watchNext),
    ];
    final buttonZone = slot.eventButtons = ElementsZone(buttons, vertical: true, onMove: (_) => _focusData(content), onActivate: (i) {
      if (i == 0) {
        UiSounds.play(UiSound.select);
        onOpenEvent(event);
      } else if (next != null) {
        onOpen(next);
      }
    });
    final row = slot.zone = MediaRowZone(
      title: l10n.upNext,
      items: upNext,
      cardWidth: posterWidth,
      areaHeight: cardAreaHeight(CardStyle.poster),
      left: inset,
      viewWidth: rowWidth,
      build: (data, i) => _cards.mixed(data, CardStyle.poster, i + 1)..px('top', 14),
      onFocusItem: _focusData,
      onActivateItem: onOpen,
    );
    row.leftZone = buttonZone;
    buttonZone.rightZone = row.count > 0 ? row : _none;
    final height = 26 + rowTitleHeight + cardAreaHeight(CardStyle.poster) + 10;
    slot.fixedHeight = height + rowGap;
    slot.root.appendChild(div('event-panel', [
      div('event-side', [
        eventPill(event),
        eventStatus(l10n, content, barWidth: 360),
        div('event-buttons', buttons),
      ]),
      if (upNext.isNotEmpty) div('event-up', [row.root])..px('width', rowWidth),
    ])
      ..px('height', height)
      ..style.background = 'linear-gradient(90deg, ${eventTint(event, 0.30, 0.92)}, ${eventTint(event, 0.10, 0.82)})'
      ..style.borderColor = eventTint(event, 1, 0.45));
    if (!_heroSet) {
      _heroSet = true;
      _focusData(content, immediate: true);
    }
    final hadFocus = current != null;
    _layout();
    if (active && !hadFocus && !_spotPending && _firstFocusable == slot) Nav.focusFirst(this);
    if (current != null) _layout();
  }

  void _linkEvents() {
    final focusable = [for (final slot in _slots) if (slot.zones.isNotEmpty) slot];
    for (final (i, slot) in focusable.indexed) {
      final buttons = slot.eventButtons;
      if (buttons == null) continue;
      final above = i > 0 ? focusable[i - 1].zones.last : (_spotZone ?? _none);
      final below = i + 1 < focusable.length ? focusable[i + 1].zones.first : _none;
      for (final z in slot.zones) {
        z
          ..upZone = above
          ..downZone = below;
      }
    }
  }

  _Slot? get _firstFocusable {
    for (final slot in _slots) {
      if (slot.row.kind == HomeRowKind.moods) continue;
      if (slot.items == null && !slot.failed) return null;
      if (slot.items?.isNotEmpty ?? false) return slot;
    }
    return null;
  }

  void _focusData(Object data, {bool immediate = false}) {
    _heroTimer?.cancel();
    void apply() {
      if (_disposed) return;
      final preview = data is Mood ? _moodPreviews[data.id] : null;
      final info = data is EventContent
          ? HeroInfo(
              key: 'event:${data.event.id}',
              title: data.title,
              backdrop: data.backdrop,
              overview: data.event.spotlight?.text,
              meta: [data.event.name, countdownLabel(l10n, data.event.spotlight, DateTime.now())])
          : data is ServerLibrary
          ? HeroInfo(key: 'library:${data.id}', title: data.name)
          : data is TvChannel
          ? _channelHero(data)
          : data is Mood
          ? HeroInfo(
              key: data.id,
              title: moodLabels(l10n, data).title,
              overview: moodLabels(l10n, data).tagline,
              backdrop: preview?.backdrop ?? data.backdropUrl(width: 1280),
              meta: [if (preview != null && preview.titles.isNotEmpty) preview.titles.join(' · ')])
          : HeroInfo.of(l10n, s, data);
      _hero.show(info);
      _backdrop.show(info.backdrop);
      _heroKey = info.key;
      _runSpot();
      if (data is ServerLibrary) {
        TvLibraryArt.of(s, data).then((art) {
          if (_disposed || _heroKey != info.key || art.backdrop == null) return;
          _backdrop.show(art.backdrop);
        });
      }
    }

    if (immediate) {
      apply();
    } else {
      _heroTimer = Timer(const Duration(milliseconds: 260), apply);
    }
  }

  void _layout() {
    var y = _rowsTop + _spotSpace;
    _spot.moveTo(0, _rowsTop);
    var focusTop = 0.0;
    _linkEvents();
    final focusIndex = _slots.indexWhere((s) => current != null && s.zones.contains(current));
    final tops = <double>[];
    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      slot.root.moveTo(0, y);
      if (i == focusIndex) focusTop = y;
      tops.add(y);
      y += slot.height;
    }
    final scroll = focusIndex < 0 || current == _spotZone ? 0.0 : math.max(0.0, focusTop + rowTitleHeight + 14 - _anchor);
    final view = 1080 - (_viewport.offsetTop > 0 ? _viewport.offsetTop : 497);
    final later = <(MediaRowZone, bool)>[];
    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      final zone = slot.zone;
      if (zone == null) continue;
      final top = tops[i] - scroll, bottom = top + slot.height;
      final onScreen = bottom > -60 && top < view + 60;
      final near = bottom > -900 && top < view + 900;
      if (onScreen) {
        zone.live = true;
      } else {
        later.add((zone, near));
      }
    }
    _later = later;
    _liveTimer ??= Timer(const Duration(milliseconds: 320), () {
      _liveTimer = null;
      if (_disposed) return;
      for (final (zone, near) in _later) {
        zone.live = near;
      }
    });
    _track.moveTo(0, -scroll);
    _fade.toggle('on', scroll > 0);
  }

  @override
  void zoneFocused(Zone zone) {
    _layout();
    if (zone == _spotZone) {
      _showSpot();
      _runSpot();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _heroTimer?.cancel();
    _liveTimer?.cancel();
    _spotTimer?.cancel();
    s.removeListener(_settingsChanged);
    s.libraryChanged.removeListener(_libraryChanged);
    for (final slot in _slots) { slot.zone?.live = false; }
  }
}
