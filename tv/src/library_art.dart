import 'package:web/web.dart' as web;

import '../../lib/app/app_services.dart';
import '../../lib/core/emby/models/emby_item.dart';
import '../../lib/data/catalog_api.dart';
import '../../lib/l10n/app_localizations.dart';
import '../../lib/ui/core/artwork.dart';
import 'cards.dart' show netImage;
import 'dom.dart';
import 'icons.dart';

enum ArtKind { movies, shows, music, audiobooks, books, photos, homeVideos, musicVideos, collections, mixed }

final class TvLibraryArt {
  const TvLibraryArt({required this.kind, this.backdrop, this.covers = const [], this.total = 0});

  final ArtKind kind;
  final Uri? backdrop;
  final List<Uri> covers;
  final int total;

  bool get usesCovers => switch (kind) {
        ArtKind.music || ArtKind.audiobooks || ArtKind.books || ArtKind.photos => true,
        _ => false,
      };

  static final _cache = <String, Future<TvLibraryArt>>{};

  static ArtKind kindOf(ServerLibrary l) => switch (l.collectionType?.toLowerCase()) {
        'movies' => ArtKind.movies,
        'tvshows' => ArtKind.shows,
        'music' => ArtKind.music,
        'audiobooks' => ArtKind.audiobooks,
        'books' => ArtKind.books,
        'photos' => ArtKind.photos,
        'homevideos' => ArtKind.homeVideos,
        'musicvideos' => ArtKind.musicVideos,
        'boxsets' => ArtKind.collections,
        _ => ArtKind.mixed,
      };

  static List<String> _types(ArtKind kind) => switch (kind) {
        ArtKind.movies => ['Movie'],
        ArtKind.shows => ['Series'],
        ArtKind.music => ['MusicAlbum'],
        ArtKind.audiobooks || ArtKind.books => ['AudioBook', 'Book'],
        ArtKind.photos => ['Photo'],
        ArtKind.homeVideos => ['Video'],
        ArtKind.musicVideos => ['MusicVideo'],
        ArtKind.collections => ['BoxSet'],
        ArtKind.mixed => ['Movie', 'Series'],
      };

  static Future<TvLibraryArt> of(AppServices s, ServerLibrary library) =>
      _cache.putIfAbsent(library.id, () => _load(s, library).catchError((Object e) {
            _cache.remove(library.id);
            return TvLibraryArt(kind: kindOf(library));
          }));

  static Future<TvLibraryArt> _load(AppServices s, ServerLibrary library) async {
    final kind = kindOf(library);
    final covers = TvLibraryArt(kind: kind).usesCovers;
    final page = await s.catalog.query(
      parentId: library.id,
      types: _types(kind),
      sortBy: 'DateCreated',
      descending: true,
      limit: 24,
      imageTypes: covers ? 'Primary' : 'Backdrop',
    );
    if (covers) {
      return TvLibraryArt(kind: kind, total: page.total, covers: [
        for (final i in page.items.take(3))
          ?(kind == ArtKind.music ? s.catalog.albumCover(i, width: 300) : s.catalog.poster(i, width: 240)),
      ]);
    }
    final items = [...page.items]..sort((a, b) => _score(b).compareTo(_score(a)));
    final pick = items.take(6).toList();
    final chosen = pick.isEmpty ? null : pick[DateTime.now().day % pick.length];
    return TvLibraryArt(kind: kind, total: page.total, backdrop: chosen == null ? null : s.catalog.backdrop(chosen, width: 1280));
  }

  static int _score(EmbyItem i) =>
      (i.localizedBackdropPath != null ? 4 : 0) + (i.backdropImageTags.isNotEmpty ? 2 : 0) + ((i.communityRating ?? 0) >= 7 ? 1 : 0);

  static String label(L10n l10n, ArtKind kind) => switch (kind) {
        ArtKind.movies => l10n.movies,
        ArtKind.shows => l10n.shows,
        ArtKind.music => l10n.libraryMusic,
        ArtKind.audiobooks => l10n.libraryAudiobooks,
        ArtKind.books => l10n.libraryBooks,
        ArtKind.photos => l10n.libraryPhotos,
        ArtKind.homeVideos => l10n.libraryHomeVideos,
        ArtKind.musicVideos => l10n.libraryMusicVideos,
        ArtKind.collections => l10n.collections,
        ArtKind.mixed => l10n.libraryMixed,
      };

  static int icon(ArtKind kind) => switch (kind) {
        ArtKind.movies => Ic.movie,
        ArtKind.shows => Ic.tv,
        ArtKind.music => Ic.libraryMusic,
        ArtKind.audiobooks || ArtKind.books => Ic.menuBook,
        ArtKind.photos => Ic.photoLibrary,
        ArtKind.homeVideos => Ic.videocam,
        ArtKind.musicVideos => Ic.musicVideo,
        ArtKind.collections => Ic.collections,
        ArtKind.mixed => Ic.folder,
      };

  static String tint(ArtKind kind) => switch (kind) {
        ArtKind.movies || ArtKind.mixed => '#6C63FF',
        ArtKind.shows => '#3FA7FF',
        ArtKind.music => '#FF5E8A',
        ArtKind.audiobooks || ArtKind.books => '#F5B544',
        ArtKind.photos => '#3DDC97',
        ArtKind.homeVideos => '#FF8F6B',
        ArtKind.musicVideos => '#C86BFF',
        ArtKind.collections => '#8E87FF',
      };
}

web.HTMLElement libraryArtTile(AppServices s, L10n l10n, ServerLibrary library) {
  final kind = TvLibraryArt.kindOf(library);
  final tint = TvLibraryArt.tint(kind);
  final media = div('lib-art-media');
  final kindLine = el('span', text: TvLibraryArt.label(l10n, kind).toUpperCase());
  final root = div('lib-art', [
    media,
    div('lib-art-shade'),
    div('lib-art-text', [
      div('lib-art-kind', [
        div('lib-art-bar')..style.background = tint,
        icon(TvLibraryArt.icon(kind)),
        kindLine,
      ]),
      el('div', cls: 'lib-art-name', text: library.name),
    ]),
  ]);
  root.style.setProperty('background-image', 'linear-gradient(135deg, ${tint}73, #0b0b10 88%)');
  TvLibraryArt.of(s, library).then((art) {
    if (art.total > 0) kindLine.textContent = '${TvLibraryArt.label(l10n, kind).toUpperCase()}  ·  ${l10n.libraryTitles(art.total)}';
    if (art.backdrop != null) {
      media.appendChild(netImage(art.backdrop, div(''), cls: 'lib-art-backdrop'));
    } else if (art.usesCovers && art.covers.isNotEmpty) {
      final n = art.covers.length;
      media.appendChild(div('lib-art-covers', [
        for (var i = n - 1; i >= 0; i--)
          netImage(art.covers[i], div(''), cls: 'lib-art-cover')
            ..style.right = '${i * 22}%'
            ..style.transform = 'rotate(${((i - (n - 1) / 2) * -4.6).toStringAsFixed(1)}deg)',
      ]));
    }
  });
  return root;
}
