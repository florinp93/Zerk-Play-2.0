import 'dart:async';

import 'package:intl/intl.dart';
import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/data/release_calendar.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/data/tmdb_api.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';
import '../hero.dart';
import '../icons.dart';
import '../nav.dart';
import '../widgets.dart';
import 'title_page.dart';

String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String? _relative(L10n l10n, DateTime day) {
  final now = DateTime.now();
  final days = DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (days) {
    0 => l10n.calendarToday,
    1 => l10n.calendarTomorrow,
    -1 => l10n.calendarYesterday,
    > 1 && <= 21 => l10n.calendarInDays(days),
    < -1 => l10n.calendarDaysAgo(-days),
    _ => null,
  };
}

String? _subtitle(L10n l10n, CalendarEntry e) => e.isTv
    ? [e.episodeCode, e.episodeName ?? (e.episodeCount > 1 ? l10n.calendarEpisodes(e.episodeCount) : null)].nonNulls.join('  ·  ')
    : switch (e.homeRelease) {
        HomeRelease.digital => l10n.calendarDigital,
        HomeRelease.disc => l10n.calendarDisc,
        HomeRelease.tv => l10n.calendarTv,
        null => null,
      };

class _DaysZone extends GridZone {
  _DaysZone(super.elements, {required this.onEdge, super.onActivate, super.onMove}) : super(columns: 7);

  final bool Function(int delta, int row) onEdge;

  @override
  bool step(Dir d) {
    if (d == Dir.left && index % 7 == 0) return onEdge(-1, index ~/ 7);
    if (d == Dir.right && index % 7 == 6) return onEdge(1, index ~/ 7);
    return super.step(d);
  }
}

class CalendarPage extends Page {
  CalendarPage(this.s, this.l10n, this.actions) : super(div('page calendar')) {
    root
      ..appendChild(_backdrop.root)
      ..appendChild(div('calendar-main', [
        div('eyebrow', [web.Text(l10n.calendar.toUpperCase())]),
        div('calendar-header', [
          icon(Ic.chevronLeft, cls: 'calendar-arrow'),
          icon(Ic.chevronRight, cls: 'calendar-arrow'),
          _monthTitle,
          _undatedHost,
        ]),
        _weekdays,
        _gridHost,
      ]))
      ..appendChild(_panel);
    s.libraryChanged.addListener(_reload);
    RequestStatuses.changed.addListener(_reload);
    _reload();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final _backdrop = Backdrop();
  final _monthTitle = el('h1', cls: 'headline calendar-month');
  final _undatedHost = div('calendar-undated');
  final _weekdays = div('calendar-weekdays');
  final _gridHost = div('calendar-grid');
  final _panel = div('calendar-panel');
  Map<DateTime, List<CalendarEntry>> _byDay = const {};
  List<CalendarEntry> _undated = const [];
  List<CalendarEntry>? _entries;
  DateTime? _loadedAt;
  bool _loading = false;
  late DateTime _month = _thisMonth;
  DateTime? _day;
  ElementsZone? _undatedZone;
  _DaysZone? _days;
  List<DateTime> _shownDays = const [];
  Timer? _backdropTimer;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime get _thisMonth => DateTime(_today.year, _today.month);

  @override
  List<Zone> get zones => [?_undatedZone, ?_days];

  Future<void> _reload() async {
    if (_loading) return;
    _loading = true;
    final calendar = ReleaseCalendar(catalog: s.catalog, seerr: s.seerr, tmdb: s.tmdb, language: s.settings.tmdbLanguage);
    List<CalendarEntry> entries;
    try {
      entries = await calendar.load();
    } catch (e) {
      print('[calendar] $e');
      entries = _entries ?? const [];
    }
    _loading = false;
    _entries = entries;
    _byDay = {};
    for (final e in entries) {
      if (e.date != null) (_byDay[e.date!] ??= []).add(e);
    }
    _undated = [for (final e in entries) if (e.date == null) e];
    _loadedAt = DateTime.now();
    _build();
    final day = _day;
    if (day != null) _backdrop.show(_art(_byDay[day]?.firstOrNull));
  }

  @override
  void shown() {
    final at = _loadedAt;
    if (at == null || _loading) return;
    final now = DateTime.now();
    if (now.day != at.day || now.difference(at) > const Duration(minutes: 30)) _reload();
  }

  DateTime get _firstMonth => DateTime(_thisMonth.year, _thisMonth.month - 1);

  DateTime get _lastMonth {
    final last = _byDay.keys.fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final m = last == null ? _thisMonth : DateTime(last.year, last.month);
    return m.isAfter(_thisMonth) ? m : _thisMonth;
  }

  bool _canTurn(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    return !next.isBefore(_firstMonth) && !next.isAfter(_lastMonth);
  }

  int get _firstWeekday => (DateFormat('', l10n.localeName).dateSymbols.FIRSTDAYOFWEEK + 1) % 7;

  DateTime _gridStart(DateTime month) {
    final offset = (month.weekday % 7 - _firstWeekday + 7) % 7;
    return DateTime(month.year, month.month, 1 - offset);
  }

  int _weeks(DateTime month) {
    final offset = DateTime(month.year, month.month).difference(_gridStart(month)).inDays;
    final days = DateTime(month.year, month.month + 1, 0).day;
    return ((offset + days) / 7).ceil();
  }

  Uri? _art(CalendarEntry? e) {
    if (e == null) return null;
    final item = e.libraryItem;
    return e.backdropPath != null
        ? TmdbApi.imageUrl(e.backdropPath!, width: 1280, backdrop: true)
        : (item != null ? s.catalog.backdrop(item, width: 1280) : null);
  }

  void _open(CalendarEntry e) {
    final item = e.libraryItem;
    if (item != null) return actions.open(item);
    final media = e.media;
    if (media != null && s.seerr != null) actions.open(media);
  }

  void _choose(String title, List<CalendarEntry> entries) {
    if (entries.isEmpty) return;
    if (entries.length == 1) return _open(entries.first);
    UiSounds.play(UiSound.select);
    actions.push(SidePanelPage<CalendarEntry>(title, [
      for (final e in entries)
        PanelOption(value: e, title: e.title, subtitle: _subtitle(l10n, e), iconCode: e.isTv ? Ic.tv : Ic.movieOutlined),
    ], (chosen) {
      actions.pop();
      _open(chosen);
    }));
  }

  void _focusDay(DateTime day) {
    _day = day;
    _renderPanel();
    final first = _byDay[day]?.firstOrNull;
    if (first == null) return;
    _backdropTimer?.cancel();
    _backdropTimer = Timer(const Duration(milliseconds: 180), () => _backdrop.show(_art(first)));
  }

  int get _lastDay => DateTime(_month.year, _month.month + 1, 0).day;

  void _turn(int delta, {int? row, int? column}) {
    if (!_canTurn(delta)) return;
    _month = DateTime(_month.year, _month.month + delta);
    _build(focusRow: row, focusColumn: column);
  }

  void _build({int? focusRow, int? focusColumn}) {
    _monthTitle.textContent = _capitalize(l10n.calendarMonth(_month));
    final arrows = root.querySelectorAll('.calendar-arrow');
    (arrows.item(0) as web.HTMLElement).toggle('disabled', !_canTurn(-1));
    (arrows.item(1) as web.HTMLElement).toggle('disabled', !_canTurn(1));
    _undatedHost.clear();
    final hadUndated = current != null && current == _undatedZone;
    if (_undated.isNotEmpty) {
      final button = tvButton(Ic.eventBusy, '${l10n.calendarNoDate}  ·  ${_undated.length}');
      _undatedHost.appendChild(button);
      _undatedZone = ElementsZone([button], onActivate: (_) => _choose(l10n.calendarNoDate, _undated));
    } else {
      _undatedZone = null;
    }
    final start = _gridStart(_month);
    final format = DateFormat.E(l10n.localeName);
    _weekdays.clear();
    for (var i = 0; i < 7; i++) {
      _weekdays.appendChild(span('weekday', format.format(start.add(Duration(days: i))).toUpperCase()));
    }
    final weeks = _weeks(_month);
    final today = _today;
    const gridHeight = 1080.0 - 252 - 40;
    final cellHeight = gridHeight / weeks - 8;
    final coverHeight = (cellHeight - 52).clamp(0.0, 200.0);
    final days = <DateTime>[];
    final cells = <web.HTMLElement>[];
    _gridHost.clear();
    for (var w = 0; w < weeks; w++) {
      final row = div('calendar-week')..px('height', gridHeight / weeks);
      for (var d = 0; d < 7; d++) {
        final day = DateTime(start.year, start.month, start.day + w * 7 + d);
        final entries = _byDay[day] ?? const <CalendarEntry>[];
        final cell = el('button', cls: 'day-cell${day.month == _month.month ? '' : ' outside'}${day == today ? ' today' : ''}${entries.isEmpty ? ' empty' : ''}', children: [
          span('day-number', '${day.day}'),
          if (entries.isNotEmpty && coverHeight > 30) _covers(entries, coverHeight),
        ])
          ..tabIndex = -1;
        days.add(day);
        cells.add(cell);
        row.appendChild(cell);
      }
      _gridHost.appendChild(row);
    }
    final old = _days;
    _shownDays = days;
    final zone = _days = _DaysZone(
      cells,
      onMove: (i) {
        if (identical(days, _shownDays)) _focusDay(days[i]);
      },
      onActivate: (i) {
        final entries = _byDay[days[i]] ?? const <CalendarEntry>[];
        if (entries.isEmpty) return;
        _choose(_capitalize(l10n.calendarDay(days[i])), entries);
      },
      onEdge: (delta, row) {
        if (!_canTurn(delta)) return false;
        _turn(delta, row: row, column: delta < 0 ? 6 : 0);
        return true;
      },
    );
    if (focusRow != null && focusColumn != null) {
      var i = focusRow.clamp(0, weeks - 1) * 7 + focusColumn;
      if (days[i].month != _month.month) i = days.indexWhere((d) => d.month == _month.month && d.day == (i < 7 ? 1 : _lastDay));
      zone
        ..index = i
        ..visited = true;
    } else if (old != null) {
      zone
        ..index = old.index.clamp(0, cells.length - 1)
        ..visited = true;
    } else {
      final i = days.indexOf(today);
      zone
        ..index = i < 0 ? 0 : i
        ..visited = true;
    }
    _focusDay(days[zone.index]);
    if (!active) return;
    current = null;
    if (hadUndated && _undatedZone != null) {
      Nav.focusZone(this, _undatedZone!);
    } else {
      Nav.focusZone(this, zone);
    }
  }

  web.HTMLElement _covers(List<CalendarEntry> entries, double height) {
    final width = height * 2 / 3;
    final shown = entries.take(3).toList();
    final more = entries.length - shown.length;
    final host = div('day-covers')..px('height', height);
    for (final (i, e) in shown.indexed.toList().reversed) {
      final item = e.libraryItem;
      final url = e.posterPath != null
          ? TmdbApi.imageUrl(e.posterPath!, width: (width * 2).round())
          : (item != null ? s.catalog.poster(item, width: width) : null);
      host.appendChild(div('day-cover${item == null ? ' requested' : ''}', [
        netImage(url, titleArt(e.title, iconCode: e.isTv ? Ic.tv : Ic.movieOutlined)),
      ])
        ..px('left', i * width * 0.42)
        ..px('width', width)
        ..px('height', height));
    }
    if (more > 0) host.appendChild(div('day-more', [pill(l10n.calendarMore(more), color: 'rgba(0, 0, 0, .75)')]));
    return host;
  }

  void _renderPanel() {
    _panel.clear();
    final entries = _entries;
    if (entries != null && entries.isEmpty) {
      _panel.appendChild(el('p', cls: 'body', text: l10n.calendarEmpty));
      return;
    }
    final d = _day;
    if (d == null) return;
    final list = _byDay[d] ?? const <CalendarEntry>[];
    final relative = _relative(l10n, d);
    _panel.appendChild(div('panel-day', [
      span('title', _capitalize(l10n.calendarDay(d))),
      if (relative != null) pill(relative.toUpperCase(), color: relative == l10n.calendarToday ? 'var(--accent)' : 'var(--surface-top)'),
    ]));
    if (list.isEmpty) {
      _panel.appendChild(el('p', cls: 'body', text: l10n.calendarNothingThisDay));
      return;
    }
    _panel.appendChild(_featured(list.first));
    for (final e in list.skip(1).take(6)) {
      final sub = _subtitle(l10n, e);
      _panel.appendChild(div('panel-entry', [
        div('label', [web.Text(e.title)]),
        if (sub != null && sub.isNotEmpty) div('caption-text', [web.Text(sub)]),
      ]));
    }
    if (list.length > 7) _panel.appendChild(el('p', cls: 'caption-text', text: l10n.calendarMore(list.length - 7)));
  }

  web.HTMLElement _featured(CalendarEntry e) {
    final item = e.libraryItem;
    final logo = e.logoPath != null ? TmdbApi.imageUrl(e.logoPath!, width: 500, logo: true) : (item != null ? s.catalog.logo(item) : null);
    final status = item == null && e.requested != null ? requestStatusLabel(l10n, e.requested!) : null;
    final highlight = switch (e) {
      CalendarEntry(finale: true) => l10n.calendarFinale,
      CalendarEntry(premiere: true, season: 1) => l10n.calendarSeriesPremiere,
      CalendarEntry(premiere: true) => l10n.calendarSeasonPremiere,
      _ => null,
    };
    final title = el('h2', cls: 'display featured-title', text: e.title);
    final sub = _subtitle(l10n, e);
    web.HTMLElement heading = title;
    if (logo != null) {
      late final web.HTMLImageElement image;
      final box = div('featured-logo');
      image = img(logo, onError: () {
        image.remove();
        box.appendChild(title);
      });
      box.appendChild(image);
      heading = box;
    }
    return div('featured', [
      heading,
      div('featured-meta', [
        if (!e.isTv) pill(l10n.calendarMovie),
        if (highlight != null) pill(highlight, color: 'var(--accent)'),
        if (status != null) pill(status.$1, color: status.$2, textColor: 'var(--background)'),
        if (sub != null && sub.isNotEmpty) span('meta', sub),
      ]),
      if (e.overview != null) el('p', cls: 'body featured-overview', text: e.overview),
    ]);
  }

  @override
  void dispose() {
    _backdropTimer?.cancel();
    s.libraryChanged.removeListener(_reload);
    RequestStatuses.changed.removeListener(_reload);
  }
}
