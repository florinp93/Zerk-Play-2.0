import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/folders.dart';
import '../../data/folders_api.dart';
import '../../data/libraries.dart';
import '../../data/library_model.dart' show LibraryKind;
import '../../l10n/l10n.dart';
import '../core/artwork.dart';
import '../core/card_marks.dart';
import '../core/navigation.dart';
import '../core/playback_launcher.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import '../widgets/common.dart';
import '../widgets/item_menu.dart';
import '../widgets/media_row.dart';
import '../widgets/net_image.dart';
import '../widgets/side_panel.dart';
import 'details_parts.dart';
import 'library_page.dart';
import 'routes.dart';

typedef FolderCrumb = ({String id, String name});

void openFolders(BuildContext context, String libraryId, String title) =>
    Navigator.of(context).push(foldersRoute(libraryId, title));

Route<void> foldersRoute(String libraryId, String title, {bool replaceable = false}) => tvRoute(
    FoldersPage(parentId: libraryId, libraryId: libraryId, title: title, trail: [(id: libraryId, name: title)], replaceable: replaceable),
    name: 'folders:$libraryId');

class FoldersPage extends StatefulWidget {
  const FoldersPage({
    super.key,
    required this.parentId,
    required this.libraryId,
    required this.title,
    required this.trail,
    this.replaceable = false,
  });

  final String parentId;
  final String libraryId;
  final String title;
  final List<FolderCrumb> trail;
  final bool replaceable;

  @override
  State<FoldersPage> createState() => _FoldersPageState();
}

class _FoldersPageState extends State<FoldersPage> {
  late final AppServices _services = AppServicesScope.read(context);
  final _grid = RevealController(margin: 120);
  final _nodes = <String, FocusNode>{};
  final _movies = <String, EmbyItem>{};
  final _covers = <String, EmbyItem>{};

  List<EmbyItem> _children = const [];
  List<EmbyItem> _shown = const [];
  bool _loaded = false;
  int _generation = 0;
  int _resets = 0;
  late FolderSort _sort;
  String? _lastOpened;
  int _columns = 1;
  double _rowExtent = 300;

  bool get _isRoot => widget.parentId == widget.libraryId;

  String get _userId => _services.isSignedIn ? _services.janus.session.userId : '';

  @override
  void initState() {
    super.initState();
    _sort = FolderPrefs.sortOf(_services.settings.folderSorts, _userId, widget.parentId);
    _services.libraryChanged.addListener(_onChanged);
    _load();
  }

  @override
  void dispose() {
    _services.libraryChanged.removeListener(_onChanged);
    _grid.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _onChanged() {
    if (mounted) _load(keep: true);
  }

  FocusNode _nodeOf(String id) => _nodes.putIfAbsent(id, FocusNode.new);

  void _arrange() => _shown = sortFolderItems(_children, _sort);

  Future<void> _load({bool keep = false}) async {
    final generation = ++_generation;
    try {
      final children = await folderChildren(_services, widget.parentId);
      if (!mounted || generation != _generation) return;
      setState(() {
        _children = children;
        _arrange();
        _loaded = true;
        if (!keep) _resets++;
      });
      final fetched = await prefetchMovieFolders(_services, children);
      if (!mounted || generation != _generation) return;
      setState(() {
        for (final c in children) {
          final found = fetched[c.id];
          final movie = found == null ? null : singleMovie(found);
          if (movie != null) {
            _movies[c.id] = movie;
          } else {
            _movies.remove(c.id);
          }
        }
      });
      final covers = await folderCovers(_services, [for (final c in children) if (!_movies.containsKey(c.id)) c],
          known: fetched);
      if (!mounted || generation != _generation) return;
      setState(() => _covers
        ..clear()
        ..addAll(covers));
    } catch (e) {
      debugPrint('[folders] ${widget.parentId}: $e');
      if (mounted && generation == _generation) setState(() => _loaded = true);
    }
  }

  Future<void> _pickSort() async {
    final l10n = context.l10n;
    final chosen = await showSidePanel<FolderSort>(context, title: l10n.sortBy, options: [
      for (final s in FolderSort.values) PanelOption(value: s, title: _sortLabel(l10n, s), selected: s == _sort),
    ]);
    if (chosen == null || chosen == _sort || !mounted) return;
    setState(() {
      _sort = chosen;
      _arrange();
      _resets++;
    });
    if (_services.isSignedIn) {
      final settings = _services.settings;
      await _services.updateSettings(
          settings.copyWith(folderSorts: FolderPrefs.withSort(settings.folderSorts, _userId, widget.parentId, chosen)));
    }
  }

  static String _sortLabel(L10n l10n, FolderSort s) => switch (s) {
        FolderSort.added => l10n.sortRecentlyAdded,
        FolderSort.name => l10n.sortAToZ,
        FolderSort.released => l10n.sortReleaseDate,
        FolderSort.unwatched => l10n.foldersSortUnwatched,
      };

  Future<void> _toggleDefault() async {
    if (!_services.isSignedIn) return;
    final settings = _services.settings;
    final on = FolderPrefs.isDefault(settings.folderDefaults, _userId, widget.libraryId);
    await _services.updateSettings(
        settings.copyWith(folderDefaults: FolderPrefs.withDefault(settings.folderDefaults, _userId, widget.libraryId, !on)));
  }

  void _standardView() {
    final library = _services.knownLibraries.where((l) => l.id == widget.libraryId).firstOrNull;
    if (library == null) return;
    final kind = Libraries.isMovies(library)
        ? LibraryKind.movies
        : Libraries.isShows(library)
            ? LibraryKind.shows
            : LibraryKind.folder;
    Navigator.of(context).pushReplacement(
        tvRoute(LibraryPage(kind: kind, parentId: library.id, title: library.name), name: 'library:${library.id}'));
  }

  Future<void> _playMovie(EmbyItem movie) async {
    await playItem(context, movie, start: movie.resumePosition);
  }

  Future<void> _playFrom(List<EmbyItem> videos) async {
    final next = nextToPlay(videos);
    if (next == null) return;
    await playItem(context, next.item, start: next.start, queue: videos.length > 1 ? videos : const []);
  }

  Future<void> _playFolder(EmbyItem folder) async {
    try {
      var videos = await folderVideos(_services, folder.id);
      if (videos.isEmpty) videos = await folderVideos(_services, folder.id, recursive: true);
      if (!mounted) return;
      await _playFrom(videos);
    } catch (e) {
      debugPrint('[folders] play ${folder.id}: $e');
    }
  }

  Future<void> _openFolder(EmbyItem folder) async {
    _lastOpened = folder.id;
    await Navigator.of(context).push(tvRoute(
        FoldersPage(
          parentId: folder.id,
          libraryId: widget.libraryId,
          title: folder.name,
          trail: [...widget.trail, (id: folder.id, name: folder.name)],
        ),
        name: 'folders:${folder.id}'));
    if (mounted) _restoreFocus();
  }

  void _restoreFocus() {
    final id = _lastOpened;
    if (id == null) return;
    final index = _shown.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final node = _nodes[id];
    if (node != null && node.context != null) {
      if (!node.hasFocus) node.requestFocus();
      return;
    }
    _jumpToIndex(index, focus: id);
  }

  void _jumpToIndex(int index, {String? focus}) {
    if (_grid.hasClients) {
      final target = ((index ~/ _columns) * _rowExtent - 80).clamp(0.0, _grid.position.maxScrollExtent);
      _grid.jumpTo(target);
    }
    final id = focus ?? (index < _shown.length ? _shown[index].id : null);
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = _nodes[id];
      if (mounted && node != null && node.context != null) node.requestFocus();
    });
  }

  void _select(EmbyItem item) {
    final movie = _movies[item.id];
    if (opensAsSubfolder(item)) {
      if (movie != null) {
        _playMovie(movie);
      } else {
        _openFolder(item);
      }
      return;
    }
    openItem(context, item);
  }

  Future<void> _menu(EmbyItem item) async {
    final l10n = context.l10n;
    final movie = _movies[item.id];
    final choice = await showSidePanel<String>(context, title: item.name, options: [
      if (movie != null) ...[
        PanelOption(value: 'play', title: l10n.play, icon: Icons.play_arrow_rounded),
        PanelOption(value: 'details', title: l10n.foldersDetails, icon: Icons.info_outline_rounded),
      ] else ...[
        PanelOption(value: 'next', title: l10n.foldersPlayNext, icon: Icons.play_arrow_rounded),
      ],
      PanelOption(value: 'open', title: l10n.foldersOpen, icon: Icons.folder_open_rounded),
    ]);
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'play':
        await _playMovie(movie!);
      case 'details':
        openItem(context, movie!);
      case 'next':
        await _playFolder(item);
      case 'open':
        await _openFolder(item);
    }
  }

  List<EmbyItem> get _directVideos => [for (final c in _children) if (isVideoItem(c)) c];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final services = AppServicesScope.of(context);
    final settings = services.settings;
    final isDefault = FolderPrefs.isDefault(settings.folderDefaults, _userId, widget.libraryId);
    final videos = _directVideos;
    final crumbs = widget.trail.map((c) => c.name).join('  ›  ');
    final names = [for (final i in _shown) displayName(i)];
    final alphabet = wantsAlphabet(_shown.length, _sort) ? alphabetOf(names) : const <String>[];
    return Stack(children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.only(left: contentLeft, top: Phone.top(70), right: Phone.right(), bottom: 6),
          child: Row(children: [
            Flexible(
              fit: Phone.on ? FlexFit.tight : FlexFit.loose,
              child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.headline),
            ),
            const SizedBox(width: 18),
            if (_loaded && !Phone.on) Text('${_shown.length}', style: Zt.title.copyWith(color: Zc.textFaint)),
            if (!Phone.on) const Spacer(),
            FocusZone(
              debugLabel: 'folders-toolbar',
              child: Row(children: [
                if (videos.isNotEmpty) ...[
                  TvButton(
                    label: l10n.foldersPlayNext,
                    icon: Icons.play_arrow_rounded,
                    primary: true,
                    collapsed: true,
                    onSelect: () => _playFrom(videos),
                  ),
                  const SizedBox(width: 14),
                ],
                TvButton(label: _sortLabel(l10n, _sort), icon: Icons.sort_rounded, onSelect: _pickSort),
                if (_isRoot) ...[
                  const SizedBox(width: 14),
                  TvButton(
                    label: l10n.foldersDefault,
                    icon: isDefault ? Icons.folder_rounded : Icons.folder_outlined,
                    primary: isDefault,
                    collapsed: true,
                    onSelect: _toggleDefault,
                  ),
                  if (widget.replaceable) ...[
                    const SizedBox(width: 14),
                    TvButton(
                      label: l10n.foldersStandardView,
                      icon: Icons.grid_view_rounded,
                      collapsed: true,
                      onSelect: _standardView,
                    ),
                  ],
                ],
              ]),
            ),
          ]),
        ),
        Padding(
          padding: EdgeInsets.only(left: contentLeft, right: Phone.right(), bottom: 18),
          child: Text(crumbs, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.meta),
        ),
        Expanded(
          child: _loaded && _shown.isEmpty
              ? Padding(padding: EdgeInsets.only(left: contentLeft, top: 40), child: Text(l10n.folderEmpty, style: Zt.body))
              : LayoutBuilder(builder: (context, box) {
                  final letters = Phone.on && alphabet.isNotEmpty ? 30.0 : 0.0;
                  final columns = posterGridColumns(box.maxWidth - letters, settings.posterSize.cardWidth);
                  final cardW = posterGridCardWidth(box.maxWidth - letters, columns);
                  final caption = captionSpace(context, 66);
                  _columns = columns;
                  _rowExtent = cardW * 1.5 + caption + 26;
                  return FocusZone(
                    debugLabel: 'folders-grid',
                    child: GridView.builder(
                      key: ValueKey('$_resets:${widget.parentId}'),
                      controller: _grid,
                      clipBehavior: Clip.none,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(900),
                      padding: EdgeInsets.fromLTRB(contentLeft, 16, alphabet.isEmpty ? Phone.right() : Phone.right(150) + letters, 140),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 26,
                        crossAxisSpacing: Zs.cardGap,
                        childAspectRatio: cardW / (cardW * 1.5 + caption),
                      ),
                      itemCount: _loaded ? _shown.length : 12,
                      itemBuilder: (context, i) {
                        if (!_loaded) return SkeletonBox(width: cardW, height: cardW * 1.5);
                        final item = _shown[i];
                        return Align(
                          key: ValueKey(item.id),
                          alignment: Alignment.topLeft,
                          child: LayoutBuilder(
                            builder: (context, c) => FolderCard(
                              item: item,
                              movie: _movies[item.id],
                              cover: _covers[item.id],
                              width: c.maxWidth,
                              autofocus: i == 0,
                              focusNode: _nodeOf(item.id),
                              onSelect: () => _select(item),
                              onMenu: item.isFolder ? () => _menu(item) : itemMenuCallback(context, item),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                }),
        ),
      ]),
      if (alphabet.isNotEmpty)
        Positioned(
          right: Phone.on ? 6 : 36,
          top: 150,
          bottom: 60,
          width: 44,
          child: FocusZone(
            debugLabel: 'folders-az',
            child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final letter in alphabet)
                Flexible(
                  child: TvFocusable(
                    reveal: false,
                    onSelect: () => _jumpToIndex(indexOfLetter(names, letter)),
                    builder: (context, focused) => Container(
                      width: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: focused ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(letter,
                          style: Zt.caption.copyWith(
                              fontSize: 16, fontWeight: FontWeight.w800, color: focused ? Colors.black : Zc.textMuted)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
    ]);
  }
}

class FolderCard extends StatelessWidget {
  const FolderCard({
    super.key,
    required this.item,
    required this.width,
    this.movie,
    this.cover,
    this.onSelect,
    this.onMenu,
    this.autofocus = false,
    this.focusNode,
  });

  final EmbyItem item;
  final EmbyItem? movie;
  final EmbyItem? cover;
  final double width;
  final VoidCallback? onSelect;
  final VoidCallback? onMenu;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final catalog = AppServicesScope.read(context).catalog;
    final art = item.primaryImageTag == null ? movie ?? cover ?? item : item;
    final status = statusOf(item, movie: movie);
    final identified = movie != null && !isUnidentified(movie!);
    final title = identified ? movie!.name : displayName(movie ?? item);
    final stamp = (movie ?? item).dateCreated ?? item.dateCreated;
    final multi = item.isFolder && movie == null;
    final count = item.recursiveItemCount ?? item.childCount;
    final subtitle = multi && count != null ? l10n.foldersItems(count) : (stamp == null ? null : l10n.foldersAdded(formatDate(l10n, stamp)));
    return TvFocusable(
      autofocus: autofocus,
      focusNode: focusNode,
      onSelect: onSelect,
      onMenu: onMenu,
      builder: (context, focused) => SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FocusFrame(
            focused: focused,
            child: SizedBox(
              width: width,
              height: width * 1.5,
              child: Stack(fit: StackFit.expand, children: [
                NetImage(
                  url: catalog.poster(art, width: width),
                  width: width,
                  fallback: TitleArt(
                    title: title,
                    icon: multi ? Icons.folder_rounded : Icons.movie_outlined,
                  ),
                ),
                if (multi && item.primaryImageTag == null)
                  const Positioned(left: 10, top: 10, child: Icon(Icons.folder_rounded, size: 26, color: Colors.white70)),
                Positioned(
                  top: 10,
                  right: 10,
                  child: status.allWatched
                      ? const _Badge(child: Icon(Icons.check_rounded, size: 22, color: Colors.white))
                      : multi && status.unwatched > 0
                          ? _Badge(
                              child: Text('${status.unwatched}',
                                  style: Zt.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w800)))
                          : const SizedBox.shrink(),
                ),
                if (status.progress != null) Positioned(left: 0, right: 0, bottom: 0, child: ProgressStrip(status.progress!)),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  maxLines: Phone.on ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: Zt.label.copyWith(color: focused ? Zc.text : Zc.textMuted)),
              if (subtitle != null) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.caption),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Zc.accent,
          borderRadius: BorderRadius.circular(CardMarks.rounded ? 17 : 4),
        ),
        child: child,
      );
}
