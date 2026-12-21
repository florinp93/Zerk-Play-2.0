import 'dart:async';
import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/data/emby_live_tv.dart';
import '../../../lib/data/xtream/live_catalog.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/playback/live_session.dart';
import '../../../lib/ui/core/clock_format.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../dom.dart';
import '../icons.dart';
import '../nav.dart';
import '../widgets.dart';
import 'title_page.dart';

typedef _Group = ({String country, String category});

const _favorites = ':favorites';
const _batch = 30;
const _span = Duration(hours: 25);

const _countryOrder = ['RO', 'IE', 'UK', 'US'];

const _rowHeight = 84.0;
const _channelWidth = 290.0;
const _guideWidth = 1920.0 - 160 - 48 - 250 - 28;
const _gridWidth = _guideWidth - _channelWidth;
const _viewRows = 9;
const _window = Duration(minutes: 150);
const _slot = Duration(minutes: 30);

final _none = ElementsZone(const []);

DateTime _floorSlot(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute - t.minute % 30);

String _countryName(L10n l10n, String country) => switch (country) {
      'RO' => l10n.liveCountryRO,
      'IE' => l10n.liveCountryIE,
      'US' => l10n.liveCountryUS,
      playlistCountry => l10n.livePlaylist,
      _ => l10n.liveCountryUK,
    };

String _initials(String name) {
  final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty && RegExp(r'[A-Za-z0-9]').hasMatch(w[0]));
  return words.take(2).map((w) => w[0].toUpperCase()).join();
}

web.HTMLElement channelLogo(String name, String? logo, double width, double height) {
  final box = div('channel-logo', [span('channel-initials', _initials(name))])
    ..px('width', width)
    ..px('height', height);
  final url = logo == null ? null : Uri.tryParse(logo);
  if (url != null && url.hasScheme) {
    late final web.HTMLImageElement image;
    image = img(url, onError: () => image.remove());
    box.appendChild(image);
  }
  return box;
}

class LiveTvPage extends Page {
  LiveTvPage(this.s, this.l10n, this.actions)
      : _emby = !s.liveTvAvailable,
        super(div('page live')) {
    root.appendChild(_body);
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _minute());
    if (_emby) {
      _catalogChanged();
      unawaited(_loadEmby());
      return;
    }
    LiveTv.latest.addListener(_catalogChanged);
    LiveTv.error.addListener(_catalogChanged);
    _catalogChanged();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final bool _emby;
  final _embyChannels = <String, TvChannel>{};
  final _embyGuide = <String, List<Programme>>{};
  final _embyPrograms = Expando<TvProgram>();
  final _batches = <int>{};
  int _embyTotal = 0;
  bool _loadingMore = false;
  bool _disposed = false;
  String? _embyError;
  final _body = div('live-body');
  final _preview = div('live-preview');
  final _groupTrack = div('live-groups-track');
  final _header = div('guide-header');
  final _rows = div('guide-rows');
  final _nowLine = div('guide-now');
  Timer? _tick;
  LiveCatalog? _catalog;
  List<_Group> _groups = const [];
  _Group? _group;
  List<LiveChannel> _channels = const [];
  ElementsZone? _groupZone;
  _GuideZone? _guide;
  DateTime _now = DateTime.now();
  int _row = 0;
  int _first = 0;
  late DateTime _cursor = _now;
  late DateTime _start = _floorSlot(_now);

  DateFormat get _hm => ClockFormat.of(l10n.localeName);

  DateTime get _earliest => _floorSlot(_now).subtract(const Duration(hours: 1));

  DateTime get _latest => _now.add(const Duration(hours: 24));

  @override
  List<Zone> get zones => [?_guide, ?_groupZone];

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    LiveTv.latest.removeListener(_catalogChanged);
    LiveTv.error.removeListener(_catalogChanged);
  }

  EmbyLiveTv get _tv => s.embyLiveTv;

  static Programme _programme(TvProgram p) =>
      Programme(p.episodeTitle == null || p.episodeTitle == p.title ? p.title : '${p.title}: ${p.episodeTitle}', p.start, p.end, p.overview);

  LiveChannel _liveChannel(TvChannel c) => LiveChannel(
        name: c.name,
        country: c.isFavorite ? _favorites : '',
        category: '',
        sources: const [],
        logo: _tv.logo(c)?.toString(),
        epgId: c.id,
        number: int.tryParse(c.number ?? ''),
      );

  void _addEmby(List<TvChannel> channels) {
    for (final c in channels) {
      _embyChannels[c.id] = c;
      final current = c.current;
      if (current != null && !_embyGuide.containsKey(c.id)) {
        final p = _programme(current);
        _embyPrograms[p] = current;
        _embyGuide[c.id] = [p];
      }
    }
  }

  LiveCatalog _embyCatalog() => LiveCatalog(
        channels: [for (final c in _embyChannels.values) _liveChannel(c)],
        guide: _embyGuide,
        loadedAt: DateTime.now(),
      );

  Future<void> _loadEmby() async {
    try {
      final page = await _tv.channels(limit: 300);
      if (_disposed) return;
      _embyChannels.clear();
      _addEmby(page.channels);
      _embyTotal = page.total;
      _embyError = null;
      _catalog = null;
      _catalogChanged();
    } catch (e) {
      if (_disposed) return;
      _embyError = '$e';
      _catalogChanged();
    }
  }

  Future<void> _loadMoreEmby() async {
    if (_loadingMore || _embyChannels.length >= _embyTotal) return;
    _loadingMore = true;
    try {
      final page = await _tv.channels(start: _embyChannels.length);
      if (_disposed) return;
      _addEmby(page.channels);
      _embyTotal = page.total;
      _refreshEmby();
    } catch (e) {
      print('[livetv] more channels: $e');
    } finally {
      _loadingMore = false;
    }
  }

  void _refreshEmby() {
    final catalog = _catalog = _embyCatalog();
    _channelsOf(catalog);
    _filter();
    _renderGuide();
  }

  void _ensureGuide() {
    if (!_emby || _channels.isEmpty) return;
    if (_row > _channels.length - 40 && _group == null) unawaited(_loadMoreEmby());
    for (final batch in {_first ~/ _batch, (_first + _viewRows) ~/ _batch}) {
      if (!_batches.add(batch)) continue;
      final ids = [for (final c in _channels.skip(batch * _batch).take(_batch)) if (c.epgId != null) c.epgId!];
      if (ids.isEmpty) {
        _batches.remove(batch);
        continue;
      }
      final from = _floorSlot(DateTime.now()).subtract(const Duration(hours: 1));
      unawaited(_tv.programs(ids, from: from, span: _span).then((found) {
        if (_disposed) return;
        for (final MapEntry(:key, :value) in found.entries) {
          _embyGuide[key] = [
            for (final p in value)
              () {
                final out = _programme(p);
                _embyPrograms[out] = p;
                return out;
              }(),
          ];
        }
        _refreshEmby();
      }).catchError((Object e) {
        print('[livetv] guide $ids: $e');
        _batches.remove(batch);
      }));
    }
  }

  void _message(String text) {
    _body.clear();
    _groupZone = null;
    _guide = null;
    _body.appendChild(el('p', cls: 'body live-message', text: text));
  }

  void _catalogChanged() {
    final catalog = _emby ? (_embyChannels.isEmpty && _embyError == null && _catalog == null ? null : _embyCatalog()) : LiveTv.latest.value;
    if (catalog == null || (_emby && _embyError != null && _embyChannels.isEmpty)) {
      final error = _emby ? _embyError : LiveTv.error.value;
      _catalog = null;
      if (error != null) {
        _message(l10n.liveLoadFailed(error));
      } else {
        _body.clear();
        _groupZone = null;
        _guide = null;
        _body.appendChild(div('live-loading', [for (var i = 0; i < 6; i++) div('skeleton live-skeleton')..px('top', i * 96)]));
      }
      return;
    }
    if (identical(catalog, _catalog)) return;
    _catalog = catalog;
    _now = DateTime.now();
    if (catalog.channels.isEmpty) return _message(l10n.liveNoChannels);
    _channelsOf(catalog);
    if (!_groups.contains(_group)) _group = null;
    _build();
  }

  void _channelsOf(LiveCatalog catalog) {
    final all = catalog.channels;
    if (_emby) {
      _groups = [if (all.any((c) => c.country == _favorites)) (country: _favorites, category: '')];
      return;
    }
    final groups = <_Group>{};
    for (final country in [..._countryOrder, ...{for (final c in all) c.country}.difference(_countryOrder.toSet())]) {
      for (final c in all) {
        if (c.country == country) groups.add((country: country, category: c.category));
      }
    }
    _groups = groups.toList();
  }

  String _groupLabel(_Group g) => g.country == _favorites
      ? l10n.favorites
      : g.category.isEmpty
          ? _countryName(l10n, g.country)
          : g.category;

  void _build() {
    final hadGuide = current != null && current == _guide;
    final oldGroups = _groupZone;
    _body.clear();
    _body
      ..appendChild(_preview)
      ..appendChild(div('live-main', [
        div('live-groups', [_groupTrack]),
        div('live-guide', [_header, div('guide-viewport', [_rows, _nowLine])]),
      ]));
    _groupTrack.clear();
    final items = <web.HTMLElement>[];
    final values = <_Group?>[];
    void add(String label, _Group? g) {
      final item = el('button', cls: 'live-group${g == _group ? ' selected' : ''}', text: label)..tabIndex = -1;
      items.add(item);
      values.add(g);
      _groupTrack.appendChild(item);
    }

    add(l10n.liveAllChannels, null);
    for (final (i, g) in _groups.indexed) {
      if (!_emby && (i == 0 || _groups[i - 1].country != g.country)) {
        _groupTrack.appendChild(div('live-country', [web.Text(_countryName(l10n, g.country).toUpperCase())]));
      }
      add(_groupLabel(g), g);
    }
    final groupZone = _groupZone = ElementsZone(items, vertical: true, onMove: (i) {
      _revealGroup(items[i]);
      _select(values[i], items);
    }, onActivate: (_) => Nav.move(this, Dir.right));
    for (final (i, item) in items.indexed) {
      item.toggle('selected', values[i] == _group);
    }
    groupZone.index = math.max(0, values.indexOf(_group));
    if (oldGroups != null) groupZone.visited = true;
    final guide = _guide = _GuideZone(this)
      ..leftZone = groupZone
      ..upZone = _none
      ..downZone = _none;
    groupZone
      ..upZone = _none
      ..downZone = _none;
    groupZone.rightZone = guide;
    _filter();
    _renderGuide();
    if (!active) return;
    current = null;
    Nav.focusZone(this, hadGuide || oldGroups == null ? guide : groupZone);
  }

  void _revealGroup(web.HTMLElement item) {
    final top = item.offsetTop - 300;
    final max = math.max(0, _groupTrack.scrollHeight - (1080 - 330));
    _groupTrack.moveTo(0, -top.clamp(0, max));
  }

  void _select(_Group? g, List<web.HTMLElement> items) {
    if (g == _group) return;
    _group = g;
    final values = [null, ..._groups];
    for (final (i, item) in items.indexed) {
      item.toggle('selected', values[i] == g);
    }
    _filter();
    _row = 0;
    _first = 0;
    _renderGuide();
  }

  void _filter() {
    final all = _catalog?.channels ?? const <LiveChannel>[];
    final g = _group;
    _channels = g == null
        ? all
        : g.country == _favorites
            ? [for (final c in all) if (c.country == _favorites) c]
            : [for (final c in all) if (c.country == g.country && c.category == g.category) c];
    _row = _row.clamp(0, math.max(0, _channels.length - 1));
  }

  void _minute() {
    final catalog = _catalog;
    if (catalog == null || _guide == null) return;
    final old = _now;
    _now = DateTime.now();
    final floor = _floorSlot(_now).subtract(_slot);
    if (_start.isBefore(floor)) _start = floor;
    if (_cursor.isBefore(_now) && old.isBefore(_now)) _cursor = _now;
    _renderGuide();
  }

  List<Programme> _guideFor(LiveChannel c) => _catalog?.guideFor(c) ?? const [];

  Programme? _at(LiveChannel c, DateTime t) => _guideFor(c).where((p) => p.isOn(t)).firstOrNull;

  Programme? get _current => _channels.isEmpty ? null : _at(_channels[_row], _cursor);

  double _x(DateTime t) => t.difference(_start).inSeconds / 60 * (_gridWidth / _window.inMinutes);

  bool _step(Dir d) {
    if (_channels.isEmpty) return false;
    final p = _current;
    switch (d) {
      case Dir.up:
        if (_row == 0) return false;
        _row--;
      case Dir.down:
        if (_row >= _channels.length - 1) return false;
        _row++;
      case Dir.left:
        final t = p == null ? _cursor.subtract(_slot) : p.start.subtract(const Duration(minutes: 1));
        if (t.isBefore(_earliest) || (p != null && !p.start.isAfter(_earliest))) return false;
        _cursor = t;
        if (_cursor.isBefore(_start)) _start = _floorSlot(_cursor);
      case Dir.right:
        final t = p == null ? _cursor.add(_slot) : p.end;
        if (!t.isBefore(_latest)) return false;
        _cursor = t.isBefore(_start) ? _start : t;
        final end = _start.add(_window);
        if (!_cursor.isBefore(end.subtract(_slot))) _start = _floorSlot(_cursor).subtract(_slot);
    }
    if (_row < _first) _first = _row;
    if (_row >= _first + _viewRows) _first = _row - _viewRows + 1;
    return true;
  }

  void _renderGuide() {
    _ensureGuide();
    final hm = _hm;
    final focused = _guide?.focused ?? false;
    _header.clear();
    _header.appendChild(div('guide-date', [web.Text(DateFormat.MMMEd(l10n.localeName).format(_start))]));
    final slots = div('guide-slots');
    for (var t = _start; t.isBefore(_start.add(_window)); t = t.add(_slot)) {
      slots.appendChild(div('guide-slot', [web.Text(hm.format(t))])..px('left', _x(t)));
    }
    _header.appendChild(slots);
    final nowX = _x(_now);
    _nowLine
      ..hide(nowX < 0 || nowX > _gridWidth)
      ..px('left', _channelWidth + nowX - 1);
    _rows.clear();
    if (_channels.isEmpty) {
      _renderPreview(null, null);
      return;
    }
    final end = _start.add(_window);
    final current = _current;
    final last = math.min(_channels.length, _first + _viewRows + 1);
    for (var i = _first; i < last; i++) {
      final c = _channels[i];
      final cursorRow = i == _row;
      final cells = div('guide-cells');
      final shown = _guideFor(c).where((p) => p.end.isAfter(_start) && p.start.isBefore(end)).toList();
      if (shown.isEmpty) {
        cells.appendChild(div('guide-cell empty${cursorRow && focused ? ' focused' : ''}', [span('guide-muted', l10n.liveNoGuide)])
          ..px('left', 0)
          ..px('width', _gridWidth - 4));
      }
      for (final p in shown) {
        final left = math.max(0.0, _x(p.start));
        final right = math.min(_gridWidth, _x(p.end));
        final on = p.isOn(_now);
        final isFocused = focused && identical(p, current);
        final recording = _emby && ((_embyPrograms[p]?.isRecording ?? false) || (_embyPrograms[p]?.isSeriesRecording ?? false));
        cells.appendChild(div('guide-cell${on ? ' on' : ''}${isFocused ? ' focused' : ''}', [
          div('guide-title', [if (recording) span('guide-rec', ''), web.Text(p.title)]),
          if (right - left > 150) div('guide-time', [web.Text('${hm.format(p.start.toLocal())} – ${hm.format(p.end.toLocal())}')]),
        ])
          ..px('left', left)
          ..px('width', math.max(0, right - left - 4)));
      }
      _rows.appendChild(div('guide-row${cursorRow && focused ? ' cursor' : ''}', [
        div('guide-channel', [
          span('guide-number', c.number?.toString() ?? ''),
          channelLogo(c.name, c.logo, 84, 56),
          div('guide-name', [web.Text(c.name)]),
        ]),
        cells,
      ])
        ..px('top', (i - _first) * _rowHeight));
    }
    final c = _channels[_row];
    _renderPreview(c, focused ? current : _catalog?.onNow(c, _now));
  }

  Future<void> _activate() async {
    if (_channels.isEmpty) return UiSounds.play(UiSound.bump);
    final c = _channels[_row];
    if (!_emby) {
      final sources = ZapList.sourcesOf(c);
      if (sources.isEmpty) return UiSounds.play(UiSound.bump);
      UiSounds.play(UiSound.select);
      final catalog = _catalog;
      await actions.playLive(LiveShare(key: LiveShare.keyOf(sources.first), title: c.name, sources: sources),
          zap: ZapList(_channels, onNow: (x) => catalog?.onNow(x, DateTime.now())?.title), channel: _row);
      return;
    }
    final channel = _embyChannels[c.epgId];
    if (channel == null) return UiSounds.play(UiSound.bump);
    final p = _current;
    final program = p == null ? null : _embyPrograms[p];
    if (program == null || program.isOn(DateTime.now()) || program.end.isBefore(DateTime.now())) {
      UiSounds.play(UiSound.select);
      await actions.play(channel.asItem());
      return;
    }
    UiSounds.play(UiSound.select);
    actions.push(SidePanelPage<String>(program.title, [
      PanelOption(value: 'watch', title: l10n.liveWatch, iconCode: Ic.play),
      program.isRecording
          ? PanelOption(value: 'cancel', title: l10n.liveCancelRecording, iconCode: Ic.close)
          : PanelOption(value: 'record', title: l10n.liveRecord, iconCode: Ic.record),
      if (program.isSeries)
        program.isSeriesRecording
            ? PanelOption(value: 'cancelSeries', title: l10n.liveCancelSeries, iconCode: Ic.close)
            : PanelOption(value: 'series', title: l10n.liveRecordSeries, iconCode: Ic.record),
    ], (choice) => _recordChoice(channel, program, p!, choice)));
  }

  Future<void> _recordChoice(TvChannel channel, TvProgram program, Programme shown, String choice) async {
    actions.pop();
    if (choice == 'watch') {
      await actions.play(channel.asItem());
      return;
    }
    try {
      final TvProgram updated;
      final String done;
      switch (choice) {
        case 'record':
          updated = program.withTimers(timerId: await _tv.record(program), seriesTimerId: program.seriesTimerId);
          done = l10n.liveRecordingScheduled;
        case 'cancel':
          await _tv.cancelRecording(program.timerId!);
          updated = program.withTimers(seriesTimerId: program.seriesTimerId);
          done = l10n.liveRecordingCancelled;
        case 'series':
          updated = program.withTimers(timerId: program.timerId, seriesTimerId: await _tv.recordSeries(program));
          done = l10n.liveSeriesScheduled;
        default:
          await _tv.cancelSeriesRecording(program.seriesTimerId!);
          updated = program.withTimers(timerId: program.timerId);
          done = l10n.liveSeriesCancelled;
      }
      _embyPrograms[shown] = updated;
      actions.toast(done);
      _renderGuide();
    } catch (e) {
      actions.toast(l10n.liveRecordFailed('$e'));
    }
  }

  void _renderPreview(LiveChannel? channel, Programme? p) {
    _preview.clear();
    if (channel == null) return;
    final hm = _hm;
    final on = p != null && p.isOn(_now);
    final text = div('live-preview-text', [
      div('live-preview-channel', [web.Text([if (channel.number != null) '${channel.number}', channel.name].join('  ·  '))]),
      el('h2', cls: 'live-preview-title', text: p?.title ?? l10n.liveNoGuide),
    ]);
    if (p != null) {
      final total = p.end.difference(p.start).inSeconds.clamp(1, 1 << 30);
      final progress = (_now.difference(p.start).inSeconds / total).clamp(0.0, 1.0);
      text.appendChild(div('live-preview-times', [
        if (on) span('live-now', l10n.liveNow.toUpperCase()),
        span('live-time', '${hm.format(p.start.toLocal())} – ${hm.format(p.end.toLocal())}'),
        if (on) div('live-progress', [div('live-progress-fill')..style.width = '${progress * 100}%']),
      ]));
      if (p.description != null) text.appendChild(el('p', cls: 'live-preview-description', text: p.description));
    }
    _preview
      ..appendChild(channelLogo(channel.name, channel.logo, 220, 140))
      ..appendChild(text);
  }
}

class _GuideZone extends Zone {
  _GuideZone(this.page);

  final LiveTvPage page;

  @override
  int get count => page._channels.isEmpty ? 0 : 1;

  @override
  double centerX(int i) => 160 + 250 + 28 + _channelWidth + _gridWidth / 2;

  @override
  bool step(Dir d) => page._step(d);

  @override
  void render() => page._renderGuide();

  @override
  void activate() => page._activate();
}
