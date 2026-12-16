import 'dart:math' as math;



import '../../../lib/app/app_services.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/card_style.dart';
import '../../../lib/data/recommendations.dart';
import '../../../lib/data/moods.dart';
import '../../../lib/data/mood_labels.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/data/tag_titles.dart';
import '../../../lib/data/title_tags.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../cards.dart';
import '../dom.dart';
import '../keys.dart';
import '../media_row.dart';
import '../nav.dart';
import 'title_page.dart';

class BrowseRow {
  BrowseRow(this.title, this.load, {this.style = CardStyle.poster});

  final String title;
  final Future<MixedItems> Function() load;
  final CardStyle style;
}

class BrowsePage extends Page {
  BrowsePage(this.s, this.l10n, this.actions, String title, {this.rail = true}) : super(div('page browse')) {
    root.appendChild(div('browse-viewport', [track]));
    header.appendChild(el('h1', cls: 'headline', text: title));
    track..appendChild(header)..appendChild(rowsHost)..appendChild(message);
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final bool rail;
  final track = div('browse-track');
  final header = div('browse-header');
  final rowsHost = div('browse-rows');
  final message = el('p', cls: 'body browse-message');
  final headerZones = <Zone>[];
  final rows = <MediaRowZone>[];
  final _positions = <Zone, double>{};
  bool disposed = false;
  int _generation = 0;
  double _scroll = 0;

  bool _touched = false;

  @override
  bool get hasRail => rail;

  @override
  bool handleKey(Key key) {
    _touched = true;
    return false;
  }

  @override
  List<Zone> get zones => [...headerZones, ...rows];

  void setRows(List<(String, MixedItems, CardStyle)> values) {
    final oldIndex = rows.indexWhere((row) => row == current);
    final oldTitle = oldIndex < 0 ? null : rows[oldIndex].title;
    final cardIndex = current?.index ?? 0;
    final focused = current?.focused ?? false;
    for (final row in rows) { row.live = false; }
    rows.clear();
    rowsHost.clear();
    final cards = Cards(s, l10n);
    for (final (title, items, style) in values) {
      if (items.isEmpty) continue;
      final row = MediaRowZone(title: title, items: items, cardWidth: cardWidth(style), areaHeight: cardAreaHeight(style),
          build: (data, i) => cards.mixed(data, style, i + 1)..px('top', 14), onActivateItem: actions.open);
      rows.add(row);
      rowsHost.appendChild(row.root);
    }
    if (oldIndex >= 0) {
      current = (_touched ? rows.where((row) => row.title == oldTitle).firstOrNull : rows.firstOrNull)
          ?? (rows.isEmpty ? headerZones.firstOrNull : rows[math.min(oldIndex, rows.length - 1)]);
      if (current != null) {
        current!..index = math.min(cardIndex, current!.count - 1)..visited = true..focused = focused;
      }
    }
    layout();
    if (active && (focused || current == null)) Nav.refocus(this);
  }

  Future<void> loadRows(List<BrowseRow> specs) async {
    final generation = ++_generation;
    message.textContent = l10n.loadingLine1;
    final values = <int, MixedItems>{};
    var next = 0, failures = 0;
    Future<void> worker() async {
      while (!disposed && generation == _generation && next < specs.length) {
        final index = next++;
        try {
          values[index] = await specs[index].load();
        } catch (e) {
          print('[rows] ${specs[index].title}: $e');
          failures++;
          values[index] = const [];
        }
        if (disposed || generation != _generation) return;
        setRows([for (var i = 0; i < specs.length; i++) if (values.containsKey(i)) (specs[i].title, values[i]!, specs[i].style)]);
      }
    }
    await Future.wait([for (var i = 0; i < math.min(3, specs.length); i++) worker()]);
    if (disposed || generation != _generation) return;
    message.textContent = rows.isNotEmpty ? '' : failures > 0 ? l10n.errorUnreachable : l10n.nothingWithFilters;
  }

  void layout() {
    var y = 0.0;
    _positions.clear();
    final focus = rows.indexWhere((row) => row == current);
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      _positions[row] = y;
      row.root.moveTo(0, y);
      row.live = focus < 0 ? i < 2 : i >= focus - 1 && i <= focus + 1;
      row.render();
      y += row.height;
    }
    rowsHost.px('height', y);
    if (current != null) zoneFocused(current!);
  }

  @override
  void zoneFocused(Zone zone) {
    final top = _positions[zone];
    _scroll = top == null ? 0 : math.max(0, rowsHost.offsetTop + top - 120);
    track.moveTo(0, -_scroll);
    final focus = rows.indexWhere((row) => row == zone);
    for (var i = 0; i < rows.length; i++) {
      rows[i].live = focus < 0 ? i < 2 : i >= focus - 1 && i <= focus + 1;
    }
  }

  @override
  void shown() => layout();

  @override
  void dispose() {
    disposed = true;
    for (final row in rows) { row.live = false; }
  }
}

class TagPage extends BrowsePage {
  TagPage(AppServices s, L10n l10n, PageActions actions, TitleTag tag) : super(s, l10n, actions, tagLabel(l10n, tag), rail: false) {
    final r = s.recommender;
    final movies = r.tagged(tag, SeerrMediaType.movie, pages: 3);
    final shows = r.tagged(tag, SeerrMediaType.tv, pages: 3);
    loadRows([
      BrowseRow(l10n.inYourLibrary, () async => [for (final list in await Future.wait([movies, shows])) ...list.whereType<EmbyItem>()], style: CardStyle.landscape),
      if (tag.covers(SeerrMediaType.movie)) BrowseRow(l10n.movies, () => movies),
      if (tag.covers(SeerrMediaType.tv)) BrowseRow(l10n.shows, () => shows, style: CardStyle.landscape),
      if (tag.covers(SeerrMediaType.movie)) BrowseRow(l10n.topRatedMovies, () => r.tagged(tag, SeerrMediaType.movie, topRated: true)),
      if (tag.covers(SeerrMediaType.tv)) BrowseRow(l10n.topRatedShows, () => r.tagged(tag, SeerrMediaType.tv, topRated: true)),
    ]);
  }
}

class DiscoverPage extends BrowsePage {
  DiscoverPage(AppServices s, L10n l10n, PageActions actions) : super(s, l10n, actions, l10n.discover) {
    final seerr = s.seerr;
    final r = s.recommender;
    if (seerr == null) return;
    loadRows([
      BrowseRow(l10n.trendingThisWeek, () => r.mixed((p) => seerr.trending(page: p, timeWindow: 'week'), limit: 10), style: CardStyle.ranked),
      BrowseRow(l10n.trending, () => r.mixed((p) => seerr.trending(page: p + 1), pages: 4)),
      BrowseRow(l10n.popularMovies, () => r.mixed((p) => r.discover(SeerrMediaType.movie, page: p, voteCountGte: 200), pages: 4)),
      BrowseRow(l10n.popularShows, () => r.mixed((p) => r.discover(SeerrMediaType.tv, page: p, voteCountGte: 100), pages: 4), style: CardStyle.landscape),
      BrowseRow(l10n.comingSoon, () => r.mixed((p) => seerr.upcomingMovies(page: p))),
      BrowseRow(l10n.topRatedMovies, () => r.mixed((p) => r.discover(SeerrMediaType.movie, page: p, sortBy: 'vote_average.desc', voteCountGte: 3000))),
      BrowseRow(l10n.topRatedShows, () => r.mixed((p) => r.discover(SeerrMediaType.tv, page: p, sortBy: 'vote_average.desc', voteCountGte: 1500)), style: CardStyle.landscape),
    ]);
  }
}

class MoodPage extends BrowsePage {
  MoodPage(AppServices s, L10n l10n, PageActions actions, Mood mood)
      : super(s, l10n, actions, moodLabels(l10n, mood).title, rail: false) {
    Future<MixedItems> visible(Future<MixedItems> items) async =>
        s.seerr != null ? await items : (await items).whereType<EmbyItem>().toList();
    final movies = visible(mood.items(s.recommender, pages: 3));
    final shows = visible(mood.items(s.recommender, tv: true, pages: 3));
    loadRows([
      BrowseRow(l10n.inYourLibrary, () async => [for (final list in await Future.wait([movies, shows])) ...list.whereType<EmbyItem>()], style: CardStyle.landscape),
      if (mood.movie != null) BrowseRow(l10n.movies, () => movies),
      if (mood.tv != null) BrowseRow(l10n.shows, () => shows, style: mood.movie == null ? CardStyle.poster : CardStyle.landscape),
      if (mood.movie != null) BrowseRow(l10n.topRatedMovies, () => visible(mood.items(s.recommender, topRated: true))),
      if (mood.tv != null) BrowseRow(l10n.topRatedShows, () => visible(mood.items(s.recommender, tv: true, topRated: true))),
    ]);
  }
}
