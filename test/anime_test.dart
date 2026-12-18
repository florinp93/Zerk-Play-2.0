import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/data/anime.dart';
import 'package:zerk_play/data/anime_rows.dart';
import 'package:zerk_play/data/catalog_api.dart';

AnimeCandidate _c(Map<String, dynamic> json, {bool library = false}) =>
    AnimeCandidate.fromJson({'Id': '1', 'Type': 'Series', ...json}, inAnimeLibrary: library)!;

EmbyItem _item(Map<String, dynamic> json) => EmbyItem.fromJson({'Type': 'Series', ...json});

void main() {
  group('candidate parsing', () {
    test('reads the Emby shape with TagItems and GenreItems', () {
      final c = _c({
        'Genres': ['Animation', 'Action'],
        'GenreItems': [
          {'Name': 'Animation', 'Id': 12},
          {'Name': 'Action', 'Id': 13},
        ],
        'TagItems': [
          {'Name': 'Anime', 'Id': 501},
        ],
        'ProviderIds': {'Tvdb': '267440', 'Tmdb': '1429', 'AniDB': '9541'},
        'ProductionLocations': ['Japan'],
      });
      expect(c.genres, {'animation', 'action'});
      expect(c.tags, {'anime'});
      expect(c.providers, containsAll(['tvdb', 'tmdb', 'anidb']));
      expect(c.countries, {'japan'});
      expect(c.tmdbKey, 'tv:1429');
    });

    test('reads the Jellyfin shape with plain Tags', () {
      final c = AnimeCandidate.fromJson({
        'Id': 'b0d4c1b8f2a94c7e9a3d5e6f70812345',
        'Type': 'Movie',
        'Genres': ['Animation', 'Fantasy'],
        'Tags': ['anime', 'based on manga'],
        'ProviderIds': {'Tmdb': '129', 'Imdb': 'tt0245429', 'AniList': '199'},
        'ProductionLocations': ['JP'],
      })!;
      expect(c.series, isFalse);
      expect(c.tags, contains('anime'));
      expect(c.providers, contains('anilist'));
      expect(c.tmdbKey, 'movie:129');
    });

    test('skips other item types and broken records', () {
      expect(AnimeCandidate.fromJson({'Id': '1', 'Type': 'Episode'}), isNull);
      expect(AnimeCandidate.fromJson({'Type': 'Series'}), isNull);
      expect(AnimeCandidate.fromJson('x'), isNull);
    });
  });

  group('rules', () {
    test('anime genre, tag, provider id and library each say yes', () {
      expect(AnimeRules.judge(_c({'Genres': ['Anime']})), AnimeVerdict.yes);
      expect(AnimeRules.judge(_c({'Tags': ['Anime']})), AnimeVerdict.yes);
      expect(AnimeRules.judge(_c({'ProviderIds': {'MyAnimeList': '20'}})), AnimeVerdict.yes);
      expect(AnimeRules.judge(_c({'Genres': ['Drama']}, library: true)), AnimeVerdict.yes);
    });

    test('the not-anime tag wins over every other signal', () {
      final c = _c({
        'Genres': ['Anime'],
        'Tags': ['not-anime'],
        'ProviderIds': {'AniDB': '1'},
        'ProductionLocations': ['Japan'],
      }, library: true);
      expect(AnimeRules.judge(c), AnimeVerdict.no);
    });

    test('animation follows the country', () {
      expect(AnimeRules.judge(_c({'Genres': ['Animation'], 'ProductionLocations': ['Japan']})), AnimeVerdict.yes);
      expect(AnimeRules.judge(_c({'Genres': ['Animație'], 'ProductionLocations': ['Japonia']})), AnimeVerdict.yes);
      expect(AnimeRules.judge(_c({'Genres': ['Animation'], 'ProductionLocations': ['Japan', 'United States of America']})),
          AnimeVerdict.unclear);
      expect(AnimeRules.judge(_c({'Genres': ['Animation'], 'ProductionLocations': ['United States of America']})),
          AnimeVerdict.no);
      expect(AnimeRules.judge(_c({'Genres': ['Animation']})), AnimeVerdict.unclear);
    });

    test('live action from Japan is not anime', () {
      expect(AnimeRules.judge(_c({'Genres': ['Drama'], 'ProductionLocations': ['Japan']})), AnimeVerdict.no);
    });

    test('a folder named anime above the title counts like a library', () {
      expect(AnimeRules.folderNamed('/mnt/plex/TV - Anime/Naruto (2002)'), isTrue);
      expect(AnimeRules.folderNamed(r'D:\Media\anime\Akira (1988)\Akira.mkv'), isTrue);
      expect(AnimeRules.folderNamed('/mnt/plex/TV/Anime Crimes Division (2017)'), isFalse);
      expect(AnimeRules.folderNamed('/mnt/plex/Movies/Anime Supremacy (2022)/film.mkv'), isFalse);
      expect(AnimeRules.folderNamed(null), isFalse);
      expect(AnimeRules.judge(_c({'Genres': ['Dramă'], 'Path': '/mnt/plex/TV - Anime/Monster (2004)'})), AnimeVerdict.yes);
    });

    test('animation genres in other spellings', () {
      for (final g in ['Animaţie', 'Animație', 'Animación', 'Animacja', 'Zeichentrick']) {
        expect(AnimeRules.judge(_c({'Genres': [g]})), AnimeVerdict.unclear, reason: g);
      }
    });

    test('library names', () {
      for (final name in ['TV - Anime', 'Anime Movies', 'animes', 'Animé', 'アニメ']) {
        expect(AnimeRules.libraryNamed(name), isTrue, reason: name);
      }
      for (final name in ['TV', 'Animated', 'Animation', 'Kids', 'Animex']) {
        expect(AnimeRules.libraryNamed(name), isFalse, reason: name);
      }
    });

    test('TMDB details', () {
      expect(
          AnimeRules.tmdbSays({
            'genres': [
              {'id': 16, 'name': 'Animation'},
            ],
            'original_language': 'ja',
            'origin_country': ['JP'],
            'keywords': {'results': <Object>[]},
          }),
          isTrue);
      expect(
          AnimeRules.tmdbSays({
            'genres': [
              {'id': 16},
            ],
            'original_language': 'zh',
            'keywords': {
              'keywords': [
                {'id': 210024, 'name': 'anime'},
              ],
            },
          }),
          isTrue);
      expect(
          AnimeRules.tmdbSays({
            'genres': [
              {'id': 16},
            ],
            'original_language': 'en',
            'production_countries': [
              {'iso_3166_1': 'US'},
            ],
          }),
          isFalse);
      expect(
          AnimeRules.tmdbSays({
            'genres': [
              {'id': 18},
            ],
            'original_language': 'ja',
            'origin_country': ['JP'],
          }),
          isFalse);
    });
  });

  group('finder', () {
    const shows = LibraryView(id: 'tv', name: 'TV', collectionType: 'tvshows');
    const anime = LibraryView(id: 'an', name: 'TV - Anime', collectionType: 'tvshows');
    const music = LibraryView(id: 'mu', name: 'Music', collectionType: 'music');

    final content = <String, List<Map<String, dynamic>>>{
      'tv': [
        {'Id': 'cartoon', 'Type': 'Series', 'Genres': ['Animation'], 'ProductionLocations': ['United States of America']},
        {'Id': 'unclearYes', 'Type': 'Series', 'Genres': ['Animation'], 'ProviderIds': {'Tmdb': '100'}},
        {'Id': 'unclearNo', 'Type': 'Series', 'Genres': ['Animation'], 'ProviderIds': {'Tmdb': '200'}},
        {'Id': 'noTmdb', 'Type': 'Series', 'Genres': ['Animation']},
        {'Id': 'film', 'Type': 'Movie', 'Genres': ['Animation'], 'ProductionLocations': ['Japan']},
        {'Id': 'drama', 'Type': 'Series', 'Genres': ['Drama']},
      ],
      'an': [
        {'Id': 'inLibrary', 'Type': 'Series', 'Genres': ['Drama']},
        {'Id': 'excluded', 'Type': 'Series', 'Genres': ['Anime'], 'TagItems': [{'Name': 'not-anime'}]},
      ],
    };

    test('combines server signals, TMDB lookups and the cache', () async {
      final scanned = <String>[];
      final asked = <int>[];
      final finder = AnimeFinder(
        scan: (id) async {
          scanned.add(id);
          return content[id]!;
        },
        tmdbDetails: (series, id) async {
          asked.add(id);
          return {
            'genres': [
              {'id': 16},
            ],
            'original_language': id == 100 ? 'ja' : 'en',
          };
        },
      );
      final index = await finder.find(const [shows, anime, music]);
      expect(scanned, unorderedEquals(['tv', 'an']));
      expect(index.series, {'unclearYes', 'inLibrary'});
      expect(index.movies, {'film'});
      expect(asked, unorderedEquals([100, 200]));
      expect(finder.known, {'tv:100': true, 'tv:200': false});

      asked.clear();
      final again = AnimeFinder(
        scan: (id) async => content[id]!,
        tmdbDetails: (series, id) async {
          asked.add(id);
          return null;
        },
        known: finder.known,
      );
      expect(await again.find(const [shows, anime]), index);
      expect(asked, isEmpty);
    });

    test('works without a TMDB key and survives failed lookups', () async {
      final plain = await AnimeFinder(scan: (id) async => content[id]!).find(const [shows, anime]);
      expect(plain.series, {'inLibrary'});

      final failing = AnimeFinder(
        scan: (id) async => content[id]!,
        tmdbDetails: (series, id) async => throw StateError('offline'),
      );
      expect((await failing.find(const [shows, anime])).series, {'inLibrary'});
      expect(failing.known, isEmpty);
    });
  });

  group('index', () {
    const index = AnimeIndex(series: {'s1'}, movies: {'m1'});

    test('matches series, films and episodes of a series', () {
      expect(index.has(_item({'Id': 's1'})), isTrue);
      expect(index.has(_item({'Id': 'm1', 'Type': 'Movie'})), isTrue);
      expect(index.has(_item({'Id': 'e9', 'Type': 'Episode', 'SeriesId': 's1'})), isTrue);
      expect(index.has(_item({'Id': 'e8', 'Type': 'Episode', 'SeriesId': 's2'})), isFalse);
    });

    test('round trips and hides the section below five titles', () {
      expect(AnimeIndex.fromJson(index.toJson()), index);
      expect(index.shown, isFalse);
      expect(const AnimeIndex(series: {'a', 'b', 'c'}, movies: {'d', 'e'}).shown, isTrue);
      expect(AnimeIndex.fromJson(null), AnimeIndex.empty);
    });
  });

  group('rows', () {
    test('new episodes keep the newest one per anime series', () {
      final episodes = [
        _item({'Id': 'e3', 'Type': 'Episode', 'SeriesId': 's1'}),
        _item({'Id': 'e2', 'Type': 'Episode', 'SeriesId': 's1'}),
        _item({'Id': 'x1', 'Type': 'Episode', 'SeriesId': 'other'}),
        _item({'Id': 'v1', 'Type': 'Episode', 'SeriesId': 's2', 'LocationType': 'Virtual'}),
        _item({'Id': 'e7', 'Type': 'Episode', 'SeriesId': 's2'}),
      ];
      final kept = AnimeShelf.latestPerSeries(episodes, const AnimeIndex(series: {'s1', 's2'}));
      expect([for (final e in kept) e.id], ['e3', 'e7']);
    });

    test('airing, films and top rated', () {
      final all = [
        _item({'Id': 'a', 'Status': 'Continuing', 'PremiereDate': '2026-10-01T00:00:00Z', 'CommunityRating': 8.4}),
        _item({'Id': 'b', 'Status': 'Ended', 'PremiereDate': '2020-01-01T00:00:00Z', 'CommunityRating': 9.0}),
        _item({'Id': 'c', 'Status': 'Continuing', 'PremiereDate': '1999-10-20T00:00:00Z', 'CommunityRating': 7.0}),
        _item({'Id': 'f', 'Type': 'Movie', 'PremiereDate': '2001-07-20T00:00:00Z', 'CommunityRating': 8.5}),
      ];
      expect([for (final i in AnimeShelf.airing(all)) i.id], ['a', 'c']);
      expect([for (final i in AnimeShelf.films(all)) i.id], ['f']);
      expect([for (final i in AnimeShelf.topRated(all)) i.id], ['b', 'f', 'a']);
    });

    test('genre rows skip the genres every anime has', () {
      final all = [
        for (var i = 0; i < 8; i++) _item({'Id': 'a$i', 'Genres': ['Animation', 'Anime', 'Action']}),
        for (var i = 0; i < 6; i++) _item({'Id': 'r$i', 'Genres': ['Animation', 'Romance']}),
        _item({'Id': 'h', 'Genres': ['Animation', 'Horror']}),
      ];
      final rows = AnimeShelf.genreRows(all);
      expect([for (final r in rows) r.genre], ['Action', 'Romance']);
      expect(rows.first.items, hasLength(8));
    });
  });

  group('studios, years and filters', () {
    final all = [
      for (var i = 0; i < 4; i++)
        _item({'Id': 'a$i', 'ProductionYear': 2026, 'Studios': [{'Name': 'Aozora'}], 'CommunityRating': 5.0 + i, 'Status': 'Continuing'}),
      for (var i = 0; i < 3; i++) _item({'Id': 'b$i', 'ProductionYear': 2019, 'Studios': [{'Name': 'Kuma'}, {'Name': 'Aozora'}]}),
      _item({'Id': 'c', 'ProductionYear': 2001, 'Studios': [{'Name': 'Solo'}]}),
    ];

    test('studio rows need three titles and sort by rating', () {
      final rows = AnimeShelf.studioRows(all);
      expect([for (final r in rows) r.name], ['Aozora', 'Kuma']);
      expect(rows.first.items.first.id, 'a3');
      expect(AnimeShelf.studiosOf(all).first, 'Aozora');
    });

    test('year rows list the newest years with enough titles', () {
      final rows = AnimeShelf.yearRows(all);
      expect([for (final r in rows) r.name], ['2026', '2019']);
      expect(AnimeShelf.yearsOf(all), [2026, 2019, 2001]);
    });

    test('grid filters', () {
      expect(all.where(const AnimeFilter(airing: true).matches), hasLength(4));
      expect(all.where(const AnimeFilter(studio: 'Kuma').matches), hasLength(3));
      expect(all.where(const AnimeFilter(year: 2001).matches), hasLength(1));
      expect(all.where(const AnimeFilter().matches), hasLength(all.length));
    });
  });

  test('id chunks stay under the URL budget', () {
    final ids = [for (var i = 0; i < 400; i++) 'b0d4c1b8f2a94c7e9a3d5e6f7081${i.toString().padLeft(4, '0')}'];
    final chunks = CatalogApi.idChunks(ids);
    expect(chunks.expand((c) => c), ids);
    expect(chunks.length, greaterThan(1));
    for (final c in chunks) {
      expect(c.join(',').length, lessThanOrEqualTo(3000));
    }
    expect(CatalogApi.idChunks(const []), isEmpty);
  });
}
