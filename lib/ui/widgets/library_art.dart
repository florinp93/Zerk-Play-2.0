import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/catalog_api.dart';
import '../../l10n/l10n.dart';
import '../core/artwork.dart';
import '../core/card_marks.dart';
import '../theme/tokens.dart';
import 'net_image.dart';

enum LibraryKind { movies, shows, music, audiobooks, books, photos, homeVideos, musicVideos, collections, mixed }

final class LibraryArt {
  const LibraryArt({required this.kind, this.backdrop, this.covers = const [], this.total = 0});

  final LibraryKind kind;
  final Uri? backdrop;
  final List<Uri> covers;
  final int total;

  bool get usesCovers => switch (kind) {
        LibraryKind.music || LibraryKind.audiobooks || LibraryKind.books || LibraryKind.photos => true,
        _ => false,
      };

  static final _cache = <String, Future<LibraryArt>>{};

  static LibraryKind kindOf(ServerLibrary l) => switch (l.collectionType?.toLowerCase()) {
        'movies' => LibraryKind.movies,
        'tvshows' => LibraryKind.shows,
        'music' => LibraryKind.music,
        'audiobooks' => LibraryKind.audiobooks,
        'books' => LibraryKind.books,
        'photos' => LibraryKind.photos,
        'homevideos' => LibraryKind.homeVideos,
        'musicvideos' => LibraryKind.musicVideos,
        'boxsets' => LibraryKind.collections,
        _ => LibraryKind.mixed,
      };

  static List<String> _types(LibraryKind kind) => switch (kind) {
        LibraryKind.movies => ['Movie'],
        LibraryKind.shows => ['Series'],
        LibraryKind.music => ['MusicAlbum'],
        LibraryKind.audiobooks || LibraryKind.books => ['AudioBook', 'Book'],
        LibraryKind.photos => ['Photo'],
        LibraryKind.homeVideos => ['Video'],
        LibraryKind.musicVideos => ['MusicVideo'],
        LibraryKind.collections => ['BoxSet'],
        LibraryKind.mixed => ['Movie', 'Series'],
      };

  static Future<LibraryArt> of(AppServices s, ServerLibrary library) =>
      _cache.putIfAbsent('${s.janus.session.serverUrl}|${library.id}', () => _load(s, library).catchError((Object e) {
            _cache.remove('${s.janus.session.serverUrl}|${library.id}');
            return LibraryArt(kind: kindOf(library));
          }));

  static Future<LibraryArt> _load(AppServices s, ServerLibrary library) async {
    final kind = kindOf(library);
    final art = LibraryArt(kind: kind);
    final page = await s.catalog.query(
      parentId: library.id,
      types: _types(kind),
      sortBy: 'DateCreated',
      descending: true,
      limit: 24,
      imageTypes: art.usesCovers ? 'Primary' : 'Backdrop',
    );
    if (art.usesCovers) {
      return LibraryArt(
        kind: kind,
        total: page.total,
        covers: [
          for (final i in page.items.take(4))
            ?(kind == LibraryKind.music ? s.catalog.albumCover(i, width: 360) : s.catalog.poster(i, width: 240)),
        ],
      );
    }
    final items = [...page.items]..sort((a, b) => _score(b).compareTo(_score(a)));
    final pick = items.take(6).toList();
    final chosen = pick.isEmpty ? null : pick[DateTime.now().day % pick.length];
    return LibraryArt(kind: kind, total: page.total, backdrop: chosen == null ? null : s.catalog.backdrop(chosen, width: 1280));
  }

  static int _score(EmbyItem i) =>
      (i.localizedBackdropPath != null ? 4 : 0) + (i.backdropImageTags.isNotEmpty ? 2 : 0) + ((i.communityRating ?? 0) >= 7 ? 1 : 0);

  static String label(L10n l10n, LibraryKind kind) => switch (kind) {
        LibraryKind.movies => l10n.movies,
        LibraryKind.shows => l10n.shows,
        LibraryKind.music => l10n.libraryMusic,
        LibraryKind.audiobooks => l10n.libraryAudiobooks,
        LibraryKind.books => l10n.libraryBooks,
        LibraryKind.photos => l10n.libraryPhotos,
        LibraryKind.homeVideos => l10n.libraryHomeVideos,
        LibraryKind.musicVideos => l10n.libraryMusicVideos,
        LibraryKind.collections => l10n.collections,
        LibraryKind.mixed => l10n.libraryMixed,
      };

  static IconData icon(LibraryKind kind) => switch (kind) {
        LibraryKind.movies => Icons.movie_rounded,
        LibraryKind.shows => Icons.tv_rounded,
        LibraryKind.music => Icons.library_music_rounded,
        LibraryKind.audiobooks => Icons.headphones_rounded,
        LibraryKind.books => Icons.menu_book_rounded,
        LibraryKind.photos => Icons.photo_library_rounded,
        LibraryKind.homeVideos => Icons.videocam_rounded,
        LibraryKind.musicVideos => Icons.music_video_rounded,
        LibraryKind.collections => Icons.collections_bookmark_rounded,
        LibraryKind.mixed => Icons.video_library_rounded,
      };

  static Color tint(LibraryKind kind) => switch (kind) {
        LibraryKind.movies => const Color(0xFF6C63FF),
        LibraryKind.shows => const Color(0xFF3FA7FF),
        LibraryKind.music => const Color(0xFFFF5E8A),
        LibraryKind.audiobooks || LibraryKind.books => const Color(0xFFF5B544),
        LibraryKind.photos => const Color(0xFF3DDC97),
        LibraryKind.homeVideos => const Color(0xFFFF8F6B),
        LibraryKind.musicVideos => const Color(0xFFC86BFF),
        LibraryKind.collections => const Color(0xFF8E87FF),
        LibraryKind.mixed => const Color(0xFF6C63FF),
      };
}

class LibraryArtView extends StatelessWidget {
  const LibraryArtView({super.key, required this.library, required this.width, required this.height});

  final ServerLibrary library;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final services = AppServicesScope.read(context);
    final kind = LibraryArt.kindOf(library);
    return FutureBuilder<LibraryArt>(
      future: LibraryArt.of(services, library),
      builder: (context, snap) => _Art(
        name: library.name,
        art: snap.data ?? LibraryArt(kind: kind),
        width: width,
        height: height,
      ),
    );
  }
}

class _Art extends StatelessWidget {
  const _Art({required this.name, required this.art, required this.width, required this.height});

  final String name;
  final LibraryArt art;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tint = LibraryArt.tint(art.kind);
    final scale = width / 380;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(fit: StackFit.expand, children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(tint, Zc.background, 0.55)!, Color.lerp(tint, Zc.background, 0.88)!],
            ),
          ),
        ),
        if (art.backdrop != null)
          NetImage(url: art.backdrop, width: width, height: height),
        if (art.usesCovers && art.covers.isNotEmpty) _Covers(covers: art.covers, height: height),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Colors.black.withValues(alpha: 0.82), Colors.black.withValues(alpha: 0.35), Colors.transparent],
              stops: const [0, 0.55, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.center,
              colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
            ),
          ),
        ),
        Positioned(
          left: 22 * scale,
          right: 22 * scale,
          bottom: 18 * scale,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Container(width: 4 * scale, height: 16 * scale, color: tint),
              SizedBox(width: 8 * scale),
              Icon(LibraryArt.icon(art.kind), size: 17 * scale, color: Colors.white.withValues(alpha: 0.85)),
              SizedBox(width: 6 * scale),
              Flexible(
                child: Text(
                  [LibraryArt.label(l10n, art.kind).toUpperCase(), if (art.total > 0) l10n.libraryTitles(art.total)].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Zt.caption.copyWith(
                    fontSize: 14 * scale,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6 * scale,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ]),
            SizedBox(height: 6 * scale),
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Zt.headline.copyWith(fontSize: 36 * scale, fontWeight: FontWeight.w800, height: 1.0, letterSpacing: -0.8 * scale),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Covers extends StatelessWidget {
  const _Covers({required this.covers, required this.height});

  final List<Uri> covers;
  final double height;

  @override
  Widget build(BuildContext context) {
    final size = height * 0.62;
    final n = math.min(covers.length, 3);
    return Align(
      alignment: const Alignment(0.95, -0.35),
      child: SizedBox(
        width: size * (1 + 0.55 * (n - 1)),
        height: size * 1.1,
        child: Stack(clipBehavior: Clip.none, children: [
          for (var i = n - 1; i >= 0; i--)
            Positioned(
              right: i * size * 0.55,
              top: size * 0.05,
              child: Transform.rotate(
                angle: (i - (n - 1) / 2) * -0.08,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(CardMarks.rounded ? 8 : 0),
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: NetImage(url: covers[i], width: size, height: size, fallback: const ColoredBox(color: Zc.surfaceHigh)),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
