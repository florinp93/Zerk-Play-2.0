import '../../../lib/app/app_services.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/anime_rows.dart';
import '../../../lib/data/card_style.dart';
import '../../../lib/data/library_model.dart';
import '../../../lib/data/recommendations.dart' show MixedItems;
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../dom.dart';
import '../hero.dart';
import '../icons.dart';
import '../nav.dart';
import '../widgets.dart';
import 'browse.dart';
import 'library.dart';
import 'title_page.dart';

HeroInfo animeHero(L10n l10n, AppServices s, Object data) {
  final base = HeroInfo.of(l10n, s, data);
  if (data is! EmbyItem || data.isEpisode) return base;
  return HeroInfo(
    key: base.key,
    title: base.title,
    backdrop: base.backdrop,
    logo: base.logo,
    meta: AnimeShelf.heroMeta(l10n, data),
    rating: data.communityRating,
    overview: data.overview,
    progress: base.progress,
    badge: base.badge,
    pill: AnimeShelf.heroPill(l10n, data),
    steps: AnimeShelf.heroSteps(data),
  );
}

class AnimePage extends BrowsePage {
  AnimePage(AppServices s, L10n l10n, PageActions actions)
      : _index = s.anime,
        super(s, l10n, actions, l10n.anime, hero: true, heroOf: (data) => animeHero(l10n, s, data)) {
    header.appendChild(_count);
    _buildButtons();
    s.addListener(_onServices);
    s.refreshAnime();
    _load();
  }

  final _count = el('span', cls: 'library-count');
  final _buttons = div('anime-buttons');
  ElementsZone? _zone;
  Object _index;
  late AnimeShelf _shelf;

  void _onServices() {
    if (disposed || identical(s.anime, _index)) return;
    _index = s.anime;
    _buildButtons();
    _load();
  }

  void _buildButtons() {
    final index = s.anime;
    _count.textContent = '${index.total}';
    final specs = <(String, int, bool, void Function())>[
      (l10n.animeAllFilter, Ic.gridView, true, () => _browse(l10n.anime)),
      if (index.series.isNotEmpty && index.movies.isNotEmpty) ...[
        (l10n.series, Ic.tv, false, () => _browse(l10n.animeSeries, types: const ['Series'])),
        (l10n.animeFilmsShort, Ic.movie, false, () => _browse(l10n.animeFilms, types: const ['Movie'])),
      ],
      (l10n.animeAiringFilter, Ic.calendar, false, () => _browse(l10n.animeAiring, filter: const AnimeFilter(airing: true))),
      (l10n.animeStudios, Ic.animeSpark, false, _pickStudio),
      (l10n.animeSeasons, Ic.calendar, false, _pickYear),
    ];
    final buttons = [for (final b in specs) tvButton(b.$2, b.$1, primary: b.$3)];
    _buttons.clear();
    for (final b in buttons) {
      _buttons.appendChild(b);
    }
    if (_buttons.parentNode == null) header.appendChild(_buttons);
    final old = _zone;
    final zone = _zone = ElementsZone(buttons, onActivate: (i) => specs[i].$4());
    headerZones
      ..remove(old)
      ..insert(0, zone);
    if (old != null && current == old) {
      current = null;
      Nav.focusZone(this, zone);
    }
  }

  void _load() {
    final shelf = _shelf = AnimeShelf(s);
    final all = shelf.all;
    final genres = all.then((items) => [for (final g in AnimeShelf.genreRows(items, rows: 2)) AnimeGroup(g.genre, g.items)]);
    final studios = all.then((items) => AnimeShelf.studioRows(items));
    final years = all.then((items) => AnimeShelf.yearRows(items));
    const chip = AnimeShelf.chipFor;
    BrowseRow group(Future<List<AnimeGroup>> groups, int index, String Function(String) title,
        {CardStyle style = CardStyle.poster}) {
      return _NamedRow(() async {
        final found = await groups;
        if (found.length <= index) return (name: '', items: const <Object>[]);
        return (name: title(found[index].name), items: found[index].items);
      }, style: style);
    }

    loadRows([
      BrowseRow(l10n.animeAiring, shelf.airingRow, chip: chip),
      BrowseRow(l10n.continueWatching, shelf.continueWatching, style: CardStyle.landscape, chip: chip),
      BrowseRow(l10n.animeNewEpisodes, shelf.newEpisodes, style: CardStyle.landscape, chip: chip),
      BrowseRow(l10n.animeRecentlyAdded, () => all.then(AnimeShelf.recentlyAdded), chip: chip),
      BrowseRow(l10n.animeFilms, shelf.filmsRow, chip: chip),
      BrowseRow(l10n.animePopular, shelf.popularRow, chip: chip),
      _NamedRow(() async {
        final found = await shelf.because();
        return found == null ? (name: '', items: const <Object>[]) : (name: l10n.becauseYouWatched(found.name), items: found.items);
      }, style: CardStyle.landscape),
      group(studios, 0, l10n.animeFromStudio, style: CardStyle.landscape),
      group(years, 0, l10n.animeFromYear),
      BrowseRow(l10n.animeTopRated, shelf.topRatedRow, style: CardStyle.landscape, chip: chip),
      group(studios, 1, l10n.animeFromStudio),
      group(years, 1, l10n.animeFromYear),
      group(genres, 0, (n) => n),
      group(genres, 1, (n) => n, style: CardStyle.landscape),
      BrowseRow(l10n.somethingUnseen, () => all.then((items) => AnimeShelf.unseen(items)), chip: chip),
    ]);
  }

  void _browse(String title, {List<String>? types, AnimeFilter filter = const AnimeFilter()}) {
    UiSounds.play(UiSound.select);
    actions.push(LibraryPage(s, l10n, LibraryKind.anime, actions, title: title, animeTypes: types, animeFilter: filter));
  }

  Future<void> _pickStudio() async {
    final studios = AnimeShelf.studiosOf(await _shelf.all);
    if (disposed || studios.isEmpty) return;
    actions.push(SidePanelPage<String>(l10n.animeStudios, [for (final x in studios) PanelOption(value: x, title: x)], (chosen) {
      actions.pop();
      _browse(chosen, filter: AnimeFilter(studio: chosen));
    }));
  }

  Future<void> _pickYear() async {
    final years = AnimeShelf.yearsOf(await _shelf.all);
    if (disposed || years.isEmpty) return;
    actions.push(SidePanelPage<int>(l10n.animeSeasons, [for (final y in years) PanelOption(value: y, title: '$y')], (chosen) {
      actions.pop();
      _browse('$chosen', filter: AnimeFilter(year: chosen));
    }));
  }

  @override
  void dispose() {
    s.removeListener(_onServices);
    super.dispose();
  }
}

class _NamedRow extends BrowseRow {
  _NamedRow(Future<({String name, MixedItems items})> Function() named, {super.style})
      : super('', () async => const [], chip: AnimeShelf.chipFor) {
    _named = named;
  }

  late final Future<({String name, MixedItems items})> Function() _named;
  String _title = '';

  @override
  String get title => _title;

  @override
  Future<MixedItems> Function() get load => () async {
        final found = await _named();
        _title = found.name;
        return found.items;
      };
}
