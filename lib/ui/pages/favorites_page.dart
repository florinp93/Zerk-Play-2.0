import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../core/emby/models/emby_item.dart';
import '../../l10n/l10n.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../core/cover_text.dart';
import '../widgets/cards.dart';
import '../widgets/common.dart';
import '../widgets/media_row.dart';
import '../widgets/rows_scroll_view.dart';
import '../widgets/side_panel.dart';
import 'routes.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

typedef _Favorites = ({List<EmbyItem> movies, List<EmbyItem> shows, List<EmbyItem> episodes});

class _FavoritesPageState extends State<FavoritesPage> {
  late final AppServices _services = AppServicesScope.read(context);
  _Favorites? _items;

  @override
  void initState() {
    super.initState();
    _services.libraryChanged.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _services.libraryChanged.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final c = _services.catalog;
    Future<List<EmbyItem>> of(String type) =>
        c.query(types: [type], filters: 'IsFavorite', limit: 300).then((p) => p.items);
    try {
      final results = await Future.wait([of('Movie'), of('Series'), of('Episode')]);
      if (mounted) setState(() => _items = (movies: results[0], shows: results[1], episodes: results[2]));
    } catch (e) {
      debugPrint('[favorites] $e');
      if (mounted) setState(() => _items ??= (movies: const [], shows: const [], episodes: const []));
    }
  }

  static const _sizeKey = 'favorites';

  static String _sizeLabel(L10n l10n, PosterSize v) => switch (v) {
        PosterSize.tiny => l10n.sizeTiny,
        PosterSize.small => l10n.sizeSmall,
        PosterSize.medium => l10n.sizeNormal,
        PosterSize.large => l10n.sizeLarge,
      };

  Future<void> _pickSize() async {
    final l10n = context.l10n;
    final s = _services;
    final userId = s.janus.session.userId;
    final current = s.settings.posterSizeOverrideOf(userId, _sizeKey);
    final chosen = await showSidePanel<String>(context, title: l10n.posterSize, options: [
      PanelOption(
          value: '', title: '${l10n.sizeDefault} (${_sizeLabel(l10n, s.settings.posterSize)})', selected: current == null),
      for (final v in PosterSize.values) PanelOption(value: v.name, title: _sizeLabel(l10n, v), selected: v == current),
    ]);
    if (chosen == null || !mounted) return;
    final next = PosterSize.values.asNameMap()[chosen];
    if (next == current) return;
    await s.updateSettings(s.settings.withPosterSizeOverride(userId, _sizeKey, next));
  }

  static Widget _count(int n) => Text('$n', style: Zt.meta.copyWith(color: Zc.textFaint));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final services = AppServicesScope.of(context);
    final userId = services.janus.session.userId;
    final size = services.settings.posterSizeOf(userId, _sizeKey);
    final posterW = size.cardWidth;
    final items = _items;
    final empty = items != null && items.movies.isEmpty && items.shows.isEmpty && items.episodes.isEmpty;
    final firstRow = items == null
        ? null
        : [items.movies, items.shows, items.episodes].where((l) => l.isNotEmpty).firstOrNull;
    Widget posters(String title, List<EmbyItem> list) => Padding(
          padding: const EdgeInsets.only(bottom: Zs.rowGap),
          child: MediaRow(
            title: title,
            trailingTitle: _count(list.length),
            height: posterW * 1.5 + 24 + CoverText.rowExtent,
            itemCount: list.length,
            idOf: (i) => list[i].id,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(top: 12),
              child: PosterCard(
                item: list[i],
                width: posterW,
                autofocus: i == 0 && identical(list, firstRow),
                onSelect: () => openItem(context, list[i]),
              ),
            ),
          ),
        );
    return PageScrollView(
      padding: EdgeInsets.only(top: Phone.top(70), bottom: 120),
      children: [
        Padding(
          padding: EdgeInsets.only(left: contentLeft, right: Phone.right(), bottom: 26),
          child: Row(children: [
            Text(l10n.favorites, style: Zt.headline),
            const Spacer(),
            if (items != null && !empty)
              FocusZone(
                debugLabel: 'favorites-toolbar',
                child: TvButton(
                  label: _sizeLabel(l10n, size),
                  icon: Icons.photo_size_select_large_rounded,
                  collapsed: true,
                  primary: services.settings.posterSizeOverrideOf(userId, _sizeKey) != null,
                  onSelect: _pickSize,
                ),
              ),
          ]),
        ),
        if (items == null)
          SkeletonRow(cardWidth: posterW, cardHeight: posterW * 1.5)
        else if (empty)
          Padding(
            padding: EdgeInsets.only(left: contentLeft, right: Phone.right()),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Text(l10n.favoritesEmpty, style: Zt.body),
            ),
          )
        else ...[
          if (items.movies.isNotEmpty) posters(l10n.movies, items.movies),
          if (items.shows.isNotEmpty) posters(l10n.shows, items.shows),
          if (items.episodes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Zs.rowGap),
              child: MediaRow(
                title: l10n.episodes,
                trailingTitle: _count(items.episodes.length),
                height: Zs.landscapeWidth * 9 / 16 + 110,
                itemCount: items.episodes.length,
                idOf: (i) => items.episodes[i].id,
                itemBuilder: (context, i) {
                  final e = items.episodes[i];
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SizedBox(
                      width: Zs.landscapeWidth,
                      child: LandscapeCard(
                        item: e,
                        autofocus: i == 0 && identical(items.episodes, firstRow),
                        title: e.seriesName ?? e.name,
                        subtitle: [e.episodeCode, e.name].whereType<String>().join('  '),
                        onSelect: () => openItem(context, e),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ],
    );
  }
}
