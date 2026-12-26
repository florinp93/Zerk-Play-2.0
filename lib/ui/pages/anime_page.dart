import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/anime_rows.dart';
import '../../data/library_model.dart' show LibraryKind;
import '../../l10n/l10n.dart';
import '../core/navigation.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../widgets/common.dart';
import '../widgets/mixed_cards.dart';
import '../widgets/side_panel.dart';
import 'hero.dart';
import 'library_page.dart';
import 'mixed_rows_view.dart';

HeroInfo _animeHero(L10n l10n, AppServices s, EmbyItem item) {
  final base = HeroInfo.fromItem(l10n, s, item);
  if (item.isEpisode) return base;
  return HeroInfo(
    key: base.key,
    title: base.title,
    backdrop: base.backdrop,
    logo: base.logo,
    meta: AnimeShelf.heroMeta(l10n, item),
    rating: item.communityRating,
    overview: item.overview,
    progress: base.progress,
    badge: base.badge,
    pill: AnimeShelf.heroPill(l10n, item),
    steps: AnimeShelf.heroSteps(item),
  );
}

class AnimePage extends StatefulWidget {
  const AnimePage({super.key});

  @override
  State<AnimePage> createState() => _AnimePageState();
}

class _AnimePageState extends State<AnimePage> {
  late final AppServices _services = AppServicesScope.read(context);
  late AnimeShelf _shelf = AnimeShelf(_services);
  late List<MixedRowSpec> _rows = _build(_shelf);

  @override
  void initState() {
    super.initState();
    _services.addListener(_onServices);
    _services.refreshAnime();
  }

  @override
  void dispose() {
    _services.removeListener(_onServices);
    super.dispose();
  }

  void _onServices() {
    if (!mounted || _services.anime == _shelf.index) return;
    setState(() {
      _shelf = AnimeShelf(_services);
      _rows = _build(_shelf);
    });
  }

  static MixedRowSpec _group(Future<List<AnimeGroup>> groups, int index, String Function(L10n, String) title,
      {CardStyle style = CardStyle.poster}) {
    var name = '';
    return MixedRowSpec(
      (l) => title(l, name),
      groups.then((found) {
        if (found.length <= index) return const <Object>[];
        name = found[index].name;
        return found[index].items;
      }),
      style: style,
      chip: AnimeShelf.chipFor,
    );
  }

  static MixedRowSpec _because(AnimeShelf shelf) {
    var name = '';
    return MixedRowSpec(
      (l) => l.becauseYouWatched(name),
      shelf.because().then((found) {
        if (found == null) return const <Object>[];
        name = found.name;
        return found.items;
      }),
      style: CardStyle.landscape,
      chip: AnimeShelf.chipFor,
    );
  }

  static List<MixedRowSpec> _build(AnimeShelf shelf) {
    final all = shelf.all;
    final genres = all.then((items) => [
          for (final g in AnimeShelf.genreRows(items, rows: 2)) AnimeGroup(g.genre, g.items),
        ]);
    final studios = all.then((items) => AnimeShelf.studioRows(items));
    final years = all.then((items) => AnimeShelf.yearRows(items));
    return [
      MixedRowSpec((l) => l.animeAiring, shelf.airingRow(), chip: AnimeShelf.chipFor),
      MixedRowSpec((l) => l.continueWatching, shelf.continueWatching(), style: CardStyle.landscape, chip: AnimeShelf.chipFor),
      MixedRowSpec((l) => l.animeNewEpisodes, shelf.newEpisodes(), style: CardStyle.landscape, chip: AnimeShelf.chipFor),
      MixedRowSpec((l) => l.animeRecentlyAdded, all.then(AnimeShelf.recentlyAdded), chip: AnimeShelf.chipFor),
      MixedRowSpec((l) => l.animeFilms, shelf.filmsRow(), chip: AnimeShelf.chipFor),
      MixedRowSpec((l) => l.animePopular, shelf.popularRow(), chip: AnimeShelf.chipFor),
      _because(shelf),
      _group(studios, 0, (l, n) => l.animeFromStudio(n), style: CardStyle.landscape),
      _group(years, 0, (l, n) => l.animeFromYear(n)),
      MixedRowSpec((l) => l.animeTopRated, shelf.topRatedRow(), style: CardStyle.landscape, chip: AnimeShelf.chipFor),
      _group(studios, 1, (l, n) => l.animeFromStudio(n)),
      _group(years, 1, (l, n) => l.animeFromYear(n)),
      _group(genres, 0, (l, n) => n),
      _group(genres, 1, (l, n) => n, style: CardStyle.landscape),
      MixedRowSpec((l) => l.somethingUnseen, all.then((items) => AnimeShelf.unseen(items)), chip: AnimeShelf.chipFor),
    ];
  }

  void _browse(String title, {List<String>? types, AnimeFilter filter = const AnimeFilter()}) =>
      Navigator.of(context).push(tvRoute(LibraryPage(kind: LibraryKind.anime, types: types, title: title, animeFilter: filter),
          name: 'anime:${types?.join() ?? 'all'}:${filter.key}'));

  Future<void> _pickStudio() async {
    final studios = AnimeShelf.studiosOf(await _shelf.all);
    if (!mounted || studios.isEmpty) return;
    final chosen = await showSidePanel<String>(context, title: context.l10n.animeStudios, options: [
      for (final s in studios) PanelOption(value: s, title: s),
    ]);
    if (chosen != null && mounted) _browse(chosen, filter: AnimeFilter(studio: chosen));
  }

  Future<void> _pickYear() async {
    final years = AnimeShelf.yearsOf(await _shelf.all);
    if (!mounted || years.isEmpty) return;
    final chosen = await showSidePanel<int>(context, title: context.l10n.animeSeasons, options: [
      for (final y in years) PanelOption(value: y, title: '$y'),
    ]);
    if (chosen != null && mounted) _browse('$chosen', filter: AnimeFilter(year: chosen));
  }

  Widget _header(List<Widget> children) => Phone.on
      ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: children))
      : Row(children: children);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final index = AppServicesScope.of(context).anime;
    return MixedRowsView(
      key: ValueKey(_shelf),
      rows: _rows,
      hero: _animeHero,
      header: _header([
        Text(l10n.anime, style: Zt.headline),
        const SizedBox(width: 18),
        Text('${index.total}', style: Zt.title.copyWith(color: Zc.textFaint)),
        const SizedBox(width: 36),
        FocusZone(
          debugLabel: 'anime-browse',
          child: Row(children: [
            TvButton(label: l10n.animeAllFilter, icon: Icons.grid_view_rounded, primary: true, onSelect: () => _browse(l10n.anime)),
            if (index.series.isNotEmpty && index.movies.isNotEmpty) ...[
              const SizedBox(width: 12),
              TvButton(label: l10n.series, onSelect: () => _browse(l10n.animeSeries, types: const ['Series'])),
              const SizedBox(width: 12),
              TvButton(label: l10n.animeFilmsShort, onSelect: () => _browse(l10n.animeFilms, types: const ['Movie'])),
            ],
            const SizedBox(width: 12),
            TvButton(label: l10n.animeAiringFilter, onSelect: () => _browse(l10n.animeAiring, filter: const AnimeFilter(airing: true))),
            const SizedBox(width: 12),
            TvButton(label: l10n.animeStudios, onSelect: _pickStudio),
            const SizedBox(width: 12),
            TvButton(label: l10n.animeSeasons, onSelect: _pickYear),
          ]),
        ),
      ]),
    );
  }
}
