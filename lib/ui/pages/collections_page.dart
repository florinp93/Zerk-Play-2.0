import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../app/hub_link.dart';
import '../../core/emby/models/emby_item.dart';
import '../../l10n/l10n.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../core/cover_text.dart';
import '../widgets/cards.dart';
import '../widgets/collection_cinematic.dart';
import '../widgets/common.dart';
import '../widgets/media_row.dart';
import '../widgets/side_panel.dart';
import 'routes.dart';

enum _Sort {
  custom,
  name,
  added,
  released,
  rating;

  String label(L10n l10n) => switch (this) {
        custom => l10n.sortCustom,
        name => l10n.sortAToZ,
        added => l10n.sortRecentlyAdded,
        released => l10n.sortReleaseDate,
        rating => l10n.sortRating,
      };
}

class CollectionsPage extends StatefulWidget {
  const CollectionsPage({super.key});

  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  Future<List<EmbyItem>>? _load;
  Object? _loadedFor;
  final _grid = RevealController(margin: 120);
  static const _sortKey = 'collections:sort';
  static const _sizeKey = 'collections';

  _Sort _sort = _Sort.name;
  bool _sortLoaded = false;
  bool _hadCustom = false;

  static bool get _hasCustom => HubLink.config?.collections.hasOrder ?? false;

  List<EmbyItem> _sorted(List<EmbyItem> items) {
    int newest(DateTime? a, DateTime? b) => (b ?? DateTime(1900)).compareTo(a ?? DateTime(1900));
    final list = [...items];
    switch (_sort) {
      case _Sort.custom:
        final owner = HubLink.config?.collections;
        if (owner == null || !owner.hasOrder) {
          list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          return list;
        }
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return owner.sorted(list, (c) => OwnerCollections.key(tmdbId: c.tmdbId, id: c.id), owner.order);
      case _Sort.name:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _Sort.added:
        list.sort((a, b) => newest(a.dateCreated, b.dateCreated));
      case _Sort.released:
        list.sort((a, b) => newest(a.premiereDate, b.premiereDate));
      case _Sort.rating:
        list.sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
    }
    return list;
  }

  Future<void> _pickSort(AppServices services) async {
    final l10n = context.l10n;
    final chosen = await showSidePanel<_Sort>(context, title: l10n.sortBy, options: [
      for (final s in _Sort.values)
        if (s != _Sort.custom || _hasCustom) PanelOption(value: s, title: s.label(l10n), selected: s == _sort),
    ]);
    if (chosen == null || chosen == _sort || !mounted) return;
    setState(() => _sort = chosen);
    if (services.isSignedIn) {
      await services.updateSettings(services.settings.withLibraryPick(services.janus.session.userId, _sortKey, chosen.name));
    }
  }

  static String _sizeLabel(L10n l10n, PosterSize v) => switch (v) {
        PosterSize.tiny => l10n.sizeTiny,
        PosterSize.small => l10n.sizeSmall,
        PosterSize.medium => l10n.sizeNormal,
        PosterSize.large => l10n.sizeLarge,
      };

  Future<void> _pickSize(AppServices services) async {
    final l10n = context.l10n;
    final userId = services.janus.session.userId;
    final current = services.settings.posterSizeOverrideOf(userId, _sizeKey);
    final chosen = await showSidePanel<String>(context, title: l10n.posterSize, options: [
      PanelOption(
          value: '',
          title: '${l10n.sizeDefault} (${_sizeLabel(l10n, services.settings.posterSize)})',
          selected: current == null),
      for (final v in PosterSize.values) PanelOption(value: v.name, title: _sizeLabel(l10n, v), selected: v == current),
    ]);
    if (chosen == null || !mounted) return;
    final next = PosterSize.values.asNameMap()[chosen];
    if (next == current) return;
    await services.updateSettings(services.settings.withPosterSizeOverride(userId, _sizeKey, next));
  }

  @override
  void dispose() {
    _grid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppServicesScope.of(context);
    final settings = services.settings;
    final view = settings.collectionsView;
    final covers = view == CollectionsView.covers;
    if (!_sortLoaded) {
      _sortLoaded = true;
      if (services.isSignedIn) {
        final saved = services.settings.libraryPickOf(services.janus.session.userId, _sortKey);
        _sort = _hasCustom ? _Sort.custom : _Sort.values.asNameMap()[saved] ?? _Sort.name;
      }
      _hadCustom = _hasCustom;
    }
    if (_hasCustom && !_hadCustom) _sort = _Sort.custom;
    _hadCustom = _hasCustom;
    if (_sort == _Sort.custom && !_hasCustom) _sort = _Sort.name;
    final l10n = context.l10n;
    final size = services.isSignedIn
        ? services.settings.posterSizeOf(services.janus.session.userId, _sizeKey)
        : settings.posterSize;
    final sizeOverridden =
        services.isSignedIn && services.settings.posterSizeOverrideOf(services.janus.session.userId, _sizeKey) != null;
    final next = CollectionsView.values[(view.index + 1) % CollectionsView.values.length];
    if (_loadedFor != settings.collectionsSource) {
      _loadedFor = settings.collectionsSource;
      _load = services.catalog.allCollections();
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: EdgeInsets.only(left: contentLeft, top: Phone.top(70), right: Phone.right(), bottom: 30),
        child: Row(children: [
          Text(context.l10n.collections, style: Zt.headline),
          const Spacer(),
          FocusZone(
            debugLabel: 'collections-toolbar',
            child: Row(children: [
              TvButton(
                label: _sort.label(l10n),
                icon: Icons.sort_rounded,
                onSelect: () => _pickSort(services),
              ),
              const SizedBox(width: 14),
              if (covers) ...[
                TvButton(
                  label: _sizeLabel(l10n, size),
                  icon: Icons.photo_size_select_large_rounded,
                  collapsed: true,
                  primary: sizeOverridden,
                  onSelect: () => _pickSize(services),
                ),
                const SizedBox(width: 14),
              ],
              TvButton(
                label: switch (next) {
                  CollectionsView.cinematic => context.l10n.viewCinematic,
                  CollectionsView.covers => context.l10n.viewCovers,
                  CollectionsView.wide => context.l10n.viewWide,
                },
                icon: switch (next) {
                  CollectionsView.cinematic => Icons.theaters_rounded,
                  CollectionsView.covers => Icons.grid_view_rounded,
                  CollectionsView.wide => Icons.view_agenda_outlined,
                },
                onSelect: () => services.updateSettings(settings.copyWith(collectionsView: next)),
              ),
            ]),
          ),
        ]),
      ),
      Expanded(
        child: FutureBuilder<List<EmbyItem>>(
          future: _load,
          builder: (context, snap) {
            if (!snap.hasData) {
              return snap.hasError
                  ? Padding(padding: EdgeInsets.only(left: contentLeft), child: Text('${snap.error}', style: Zt.body))
                  : const _BuildProgress();
            }
            final items = _sorted(snap.data!);
            if (items.isEmpty) {
              return Padding(
                padding: EdgeInsets.only(left: contentLeft),
                child: Text(
                    AppServicesScope.read(context).catalog.collections == null
                        ? context.l10n.noCollectionsTmdb
                        : context.l10n.noCollectionsFound,
                    style: Zt.body),
              );
            }
            if (covers) return _posterGrid(items, size);
            if (view == CollectionsView.cinematic) return _cinematicGrid(items);
            return FocusZone(
              debugLabel: 'collections-grid',
              child: GridView.builder(
                key: const ValueKey('wide'),
                controller: _grid,
                clipBehavior: Clip.none,
                scrollCacheExtent: const ScrollCacheExtent.pixels(800),
                padding: EdgeInsets.fromLTRB(contentLeft, 10, Phone.right(), 140),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: Phone.on ? (Phone.portrait ? 1 : 2) : 3,
                  mainAxisSpacing: 36,
                  crossAxisSpacing: 36,
                  childAspectRatio: 1 / 0.42,
                ),
                itemCount: items.length,
                itemBuilder: (context, i) => LayoutBuilder(
                  builder: (context, box) => CollectionCard(
                    item: items[i],
                    width: box.maxWidth,
                    autofocus: i == 0,
                    onSelect: () => openItem(context, items[i]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _cinematicGrid(List<EmbyItem> items) => FocusZone(
        debugLabel: 'collections-grid',
        child: GridView.builder(
          key: const ValueKey('cinematic'),
          controller: _grid,
          clipBehavior: Clip.none,
          scrollCacheExtent: const ScrollCacheExtent.pixels(700),
          padding: EdgeInsets.fromLTRB(contentLeft, 10, Phone.right(), 140),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: Phone.portrait ? 1 : 2,
            mainAxisSpacing: Phone.on ? 24 : 40,
            crossAxisSpacing: 40,
            childAspectRatio: 1 / CinematicCollectionCard.aspect,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) => LayoutBuilder(
            builder: (context, box) => CinematicCollectionCard(
              item: items[i],
              width: box.maxWidth,
              autofocus: i == 0,
              onSelect: () => openItem(context, items[i]),
            ),
          ),
        ),
      );

  Widget _posterGrid(List<EmbyItem> items, PosterSize size) => LayoutBuilder(builder: (context, box) {
        final columns = posterGridColumns(box.maxWidth, size.cardWidth);
        final cardW = posterGridCardWidth(box.maxWidth, columns);
        return FocusZone(
          debugLabel: 'collections-grid',
          child: GridView.builder(
            key: const ValueKey('covers'),
            controller: _grid,
            clipBehavior: Clip.none,
            scrollCacheExtent: const ScrollCacheExtent.pixels(900),
            padding: EdgeInsets.fromLTRB(contentLeft, 10, Phone.right(), 140),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 26,
              crossAxisSpacing: Zs.cardGap,
              childAspectRatio: cardW / (cardW * 1.5 + CoverText.gridSpace(context)),
            ),
            itemCount: items.length,
            itemBuilder: (context, i) => Align(
              alignment: Alignment.topLeft,
              child: LayoutBuilder(
                builder: (context, box) => PosterCard(
                  item: items[i],
                  width: box.maxWidth,
                  autofocus: i == 0,
                  onSelect: () => openItem(context, items[i]),
                ),
              ),
            ),
          ),
        );
      });
}

class _BuildProgress extends StatelessWidget {
  const _BuildProgress();

  @override
  Widget build(BuildContext context) {
    final index = AppServicesScope.read(context).catalog.collections;
    if (index == null) return const SizedBox.shrink();
    return ValueListenableBuilder<double?>(
      valueListenable: index.progress,
      builder: (context, p, _) => p == null
          ? const SizedBox.shrink()
          : Padding(
              padding: EdgeInsets.only(left: contentLeft),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.l10n.buildingCollections((p * 100).round()), style: Zt.body),
                const SizedBox(height: 16),
                SizedBox(
                  width: 420,
                  child: ClipRRect(borderRadius: BorderRadius.circular(3), child: ProgressStrip(p, height: 6)),
                ),
              ]),
            ),
    );
  }
}
