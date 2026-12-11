import 'dart:math';

import 'recommendations.dart';
import 'seerr_api.dart';
import 'title_tags.dart';

final class Mood {
  const Mood(
    this.id, {
    this.backdrop,
    this.movie,
    this.tv,
    this.hints = const [],
    this.hours,
    this.weekend = false,
    this.months,
    this.color = 0xFF6C63FF,
    this.label,
  });

  factory Mood.forYou(TitleTag tag) => Mood(
        'tag:${tag.key}',
        movie: {...tag.filter, _votes: '150'},
        tv: {...tag.filter, _votes: '40'},
        color: _palette[tag.key.hashCode.abs() % _palette.length],
        label: tag.name,
      );

  static const _palette = [0xFF6C63FF, 0xFF2E9E8F, 0xFFD9779B, 0xFFE08E3C, 0xFF3D7BD9, 0xFF8E44AD, 0xFF2F8F5B, 0xFFB5651D];

  final String id;

  final String? backdrop;

  final String? label;

  bool get forYou => label != null;

  Uri? backdropUrl({int width = 780}) =>
      backdrop == null ? null : Uri.parse('https://image.tmdb.org/t/p/${width > 780 ? 'w1280' : 'w780'}$backdrop');

  Set<int> get keywordIds => {
        for (final q in [?movie, ?tv])
          for (final k in (q[_kw] ?? '').split(RegExp('[|,]'))) ?int.tryParse(k),
      };

  final List<int>? months;

  final Map<String, String>? movie;
  final Map<String, String>? tv;

  final List<String> hints;

  final (int, int)? hours;

  final bool weekend;

  final int color;

  bool availableAt(DateTime t) {
    if (months case final m? when !m.contains(t.month)) return false;
    final h = hours;
    if (h == null) return true;
    final (from, to) = h;
    return from <= to ? t.hour >= from && t.hour < to : t.hour >= from || t.hour < to;
  }

  Future<MixedItems> items(Recommender r, {bool tv = false, bool topRated = false, int pages = 2}) {
    final query = tv ? this.tv : movie;
    if (query == null) return Future.value(const []);
    final extra = {
      ...query,
      if (topRated) 'sort_by': 'vote_average.desc',
      if (topRated) 'vote_count.gte': '${max(int.tryParse(query['vote_count.gte'] ?? '') ?? 0, tv ? 300 : 800)}',
    };
    return r.mixed(
      (p) => r.discover(tv ? SeerrMediaType.tv : SeerrMediaType.movie, page: p, extra: extra),
      pages: pages,
    );
  }

  static const _kw = 'with_keywords';
  static const _votes = 'vote_count.gte';

  static final _twoYearsAgo = DateTime.now().subtract(const Duration(days: 730)).toIso8601String().substring(0, 10);

  static final all = <Mood>[
    Mood('trueStory',
        backdrop: '/neeNHeXjMF5fXoCJRsOmkNGC7q.jpg',
        movie: {_kw: '9672', _votes: '300'},
        tv: {_kw: '9672', _votes: '100'},
        hints: ['histor', 'istor', 'biogra', 'drama', 'dramă'],
        color: 0xFFB08D57),
    Mood('heist',
        backdrop: '/ncoqdHs1poUaBqyKic9YI8ai7MP.jpg',
        movie: {_kw: '10051|191845', _votes: '200'},
        tv: {_kw: '10051', _votes: '50'},
        hints: ['crime', 'crim', 'thriller'],
        color: 0xFF2E9E8F),
    Mood('whodunit',
        backdrop: '/4HWAQu28e2yaWrtupFPGFkdNU7V.jpg',
        movie: {_kw: '12570|381354', _votes: '100'},
        tv: {_kw: '12570|381354', _votes: '50'},
        hints: ['myster', 'mister', 'crime', 'crim'],
        color: 0xFF7B5EA7),
    Mood('mindBending',
        backdrop: '/8ZTVqvKDQ8emSGUEMjsS4yHAwrp.jpg',
        movie: {'with_genres': '878', _votes: '3000', 'sort_by': 'vote_average.desc'},
        hints: ['science', 'sci-fi', 'sf', 'fantas'],
        color: 0xFF3D7BD9),
    Mood('space',
        backdrop: '/8sNiAPPYU14PUepFNeSNGUTiHW.jpg',
        movie: {_kw: '9882|3801', _votes: '300'},
        tv: {_kw: '9882|3801', _votes: '100'},
        hints: ['science', 'sci-fi', 'sf'],
        color: 0xFF4A3FB5),
    Mood('survival',
        backdrop: '/gqrnQA6Xppdl8vIb2eJc58VC1tW.jpg',
        movie: {_kw: '10349', _votes: '300'},
        tv: {_kw: '10349', _votes: '100'},
        hints: ['action', 'acțiune', 'actiune', 'aventur', 'adventure', 'thriller'],
        color: 0xFF7A8B3C),
    Mood('revenge',
        backdrop: '/ff2ti5DkA9UYLzyqhQfI2kZqEuh.jpg',
        movie: {_kw: '9748', _votes: '300'},
        hints: ['action', 'acțiune', 'actiune', 'thriller', 'crime'],
        color: 0xFFA8322D),
    Mood('conspiracy',
        backdrop: '/qiBILuWhv7ipF0pxiEqIJdkQzj8.jpg',
        movie: {_kw: '10410', _votes: '200'},
        tv: {_kw: '10410', _votes: '100'},
        hints: ['thriller', 'myster', 'mister', 'politic'],
        color: 0xFF4F6D7A),
    Mood('roadTrip',
        backdrop: '/twdtjJm31AExNx73DXaD4KRNU9c.jpg',
        movie: {_kw: '7312', _votes: '200'},
        hints: ['comed', 'aventur', 'adventure'],
        color: 0xFFE08E3C),
    Mood('comingOfAge',
        backdrop: '/yjGllQUm28R4X9xD9T5xMszirgw.jpg',
        movie: {_kw: '10683', _votes: '300'},
        tv: {_kw: '10683', _votes: '100'},
        hints: ['drama', 'dramă', 'comed'],
        color: 0xFFD9779B),
    Mood('feelGood',
        backdrop: '/jK65srQczOKTpW62wPxwwKztGgE.jpg',
        movie: {'with_genres': '35', 'vote_average.gte': '7', _votes: '1500'},
        tv: {'with_genres': '35', 'vote_average.gte': '7.5', _votes: '300'},
        hints: ['comed', 'romance', 'romant', 'family', 'famil'],
        weekend: true,
        color: 0xFFF2B33D),
    Mood('serialKiller',
        backdrop: '/i5H7zusQGsysGQ8i6P361Vnr0n2.jpg',
        movie: {_kw: '10714', _votes: '300'},
        tv: {_kw: '10714', _votes: '100'},
        hints: ['crime', 'crim', 'thriller', 'horror', 'groază'],
        hours: (19, 4),
        color: 0xFF8E1F2F),
    Mood('lateNightHorror',
        backdrop: '/AdKA2F1SzYPhSZdEbjH1Zh75UVQ.jpg',
        movie: {'with_genres': '27', _votes: '800'},
        tv: {'with_genres': '9648', _kw: '315058|6152', _votes: '50'},
        hints: ['horror', 'groază', 'groaza'],
        hours: (20, 4),
        color: 0xFF5A1A2B),
    Mood('classics',
        backdrop: '/5bzPWQ2dFUl2aZKkp7ILJVVkRed.jpg',
        movie: {'primary_release_date.gte': '1980-01-01', 'primary_release_date.lte': '1999-12-31', _votes: '3000',
            'sort_by': 'vote_average.desc'},
        tv: {'first_air_date.gte': '1980-01-01', 'first_air_date.lte': '1999-12-31', _votes: '500',
            'sort_by': 'vote_average.desc'},
        color: 0xFFB5651D),
    Mood('hiddenGems',
        backdrop: '/mvUAo9ACgmLpS4Ofc2IwD4n7WCt.jpg',
        movie: {'vote_average.gte': '7.2', _votes: '300', 'vote_count.lte': '2500', 'with_original_language': 'en',
            'without_genres': '99|10751|10770', 'primary_release_date.lte': _twoYearsAgo},
        tv: {'vote_average.gte': '7.8', _votes: '150', 'vote_count.lte': '1000', 'with_original_language': 'en',
            'without_genres': '99|10762|10751', 'first_air_date.lte': _twoYearsAgo},
        color: 0xFF2F8F5B),
    Mood('quickWatch',
        backdrop: '/fRGxZuo7jJUWQsVg9PREb98Aclp.jpg',
        movie: {'with_runtime.lte': '95', 'with_runtime.gte': '60', 'vote_average.gte': '7', _votes: '1000'},
        hours: (17, 24),
        color: 0xFF3AA6B9),
    Mood('bingeWorthy',
        backdrop: '/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg',
        tv: {'vote_average.gte': '8', _votes: '1000', 'with_status': '3', 'sort_by': 'vote_average.desc'},
        weekend: true,
        color: 0xFF6C63FF),
    Mood('timeTravel',
        movie: {_kw: '4379|10854', _votes: '300'},
        tv: {_kw: '4379|10854', _votes: '80'},
        hints: ['science', 'sci-fi', 'sf', 'fantas'],
        color: 0xFF2A9DB5),
    Mood('dystopia',
        movie: {_kw: '4565|4458', _votes: '400'},
        tv: {_kw: '4565|4458', _votes: '100'},
        hints: ['science', 'sci-fi', 'sf', 'action', 'acțiune'],
        color: 0xFF6B7A3A),
    Mood('machines',
        movie: {_kw: '389723|12190', _votes: '200'},
        tv: {_kw: '389723|12190', _votes: '60'},
        hints: ['science', 'sci-fi', 'sf'],
        color: 0xFF00A8C6),
    Mood('undead',
        movie: {_kw: '12377|3133', _votes: '300'},
        tv: {_kw: '12377|3133', _votes: '80'},
        hints: ['horror', 'groază', 'groaza'],
        hours: (19, 4),
        color: 0xFF4E6B2F),
    Mood('hauntings',
        movie: {_kw: '3358|163053', _votes: '200'},
        tv: {_kw: '3358', _votes: '40'},
        hints: ['horror', 'groază', 'groaza', 'myster', 'mister'],
        hours: (20, 4),
        color: 0xFF3C2A4D),
    Mood('spies',
        movie: {_kw: '470|5265', _votes: '300'},
        tv: {_kw: '470|5265', _votes: '80'},
        hints: ['action', 'acțiune', 'actiune', 'thriller'],
        color: 0xFF2F4858),
    Mood('gangsters',
        movie: {_kw: '3149|10391', _votes: '300'},
        tv: {_kw: '3149|10391', _votes: '80'},
        hints: ['crime', 'crim', 'drama', 'dramă'],
        color: 0xFF7A3B2E),
    Mood('courtroom',
        movie: {_kw: '33519|10909', _votes: '200'},
        tv: {_kw: '33519|10909', _votes: '60'},
        hints: ['drama', 'dramă', 'crime', 'crim'],
        color: 0xFF8C6D46),
    Mood('martialArts',
        movie: {_kw: '779', _votes: '200'},
        tv: {_kw: '779', _votes: '40'},
        hints: ['action', 'acțiune', 'actiune'],
        color: 0xFFC0392B),
    Mood('war',
        movie: {'with_genres': '10752', _votes: '800'},
        tv: {'with_genres': '10768', _votes: '150'},
        hints: ['war', 'războ', 'razbo', 'histor', 'istor'],
        color: 0xFF5D5D3A),
    Mood('westerns',
        movie: {'with_genres': '37', _votes: '400'},
        tv: {'with_genres': '37', _votes: '50'},
        hints: ['western'],
        color: 0xFFB9770E),
    Mood('underdogs',
        movie: {_kw: '6075|240', _votes: '300'},
        tv: {_kw: '6075', _votes: '60'},
        hints: ['drama', 'dramă', 'comed', 'family', 'famil'],
        color: 0xFF2E8B57),
    Mood('disaster',
        movie: {_kw: '10617', _votes: '300'},
        tv: {_kw: '10617', _votes: '50'},
        hints: ['action', 'acțiune', 'actiune', 'thriller', 'aventur', 'adventure'],
        color: 0xFFD35400),
    Mood('highSeas',
        movie: {_kw: '12988|6956|339', _votes: '300'},
        tv: {_kw: '12988|6956', _votes: '50'},
        hints: ['aventur', 'adventure', 'action'],
        color: 0xFF1F6F8B),
    Mood('darkComedy',
        movie: {_kw: '10123|8201', _votes: '400'},
        tv: {_kw: '10123|8201', _votes: '100'},
        hints: ['comed', 'crime', 'crim'],
        color: 0xFF8E44AD),
    Mood('christmas',
        movie: {_kw: '207317', _votes: '150'},
        tv: {_kw: '207317', _votes: '30'},
        hints: ['comed', 'family', 'famil', 'romance', 'romant'],
        months: [12],
        color: 0xFFB22222),
  ];

  static final _launch = Random().nextInt(1 << 30);

  static List<Mood> pick({
    required List<String> favoriteGenres,
    List<TitleTag> taste = const [],
    DateTime? now,
    int count = 12,
    int forYou = 3,
  }) {
    final t = now ?? DateTime.now();
    final random = Random(_launch);
    final genres = [for (final g in favoriteGenres.take(5)) g.toLowerCase()];
    final weekend = t.weekday >= DateTime.saturday;
    final tasteIds = {for (final tag in taste) ?tag.id};
    final scored = [
      for (final m in all)
        if (m.availableAt(t))
          (
            mood: m,
            score: random.nextDouble() * 2 +
                [
                  for (final (i, g) in genres.indexed)
                    if (m.hints.any(g.contains)) 1.5 - i * 0.2,
                ].fold(0.0, (a, b) => a + b).clamp(0.0, 2.5) +
                (m.keywordIds.any(tasteIds.contains) ? 2.0 : 0) +
                (m.hours != null ? 1.2 : 0) +
                (m.months != null ? 3.0 : 0) +
                (m.weekend && weekend ? 1.0 : 0),
          ),
    ]..sort((a, b) => b.score.compareTo(a.score));
    final curated = [for (final s in scored) s.mood];
    final covered = {for (final m in curated) ...m.keywordIds};
    final personal = [
      for (final tag in taste)
        if (tag.isKeyword && !covered.contains(tag.id)) Mood.forYou(tag),
    ].take(forYou).toList();
    final picked = curated.take(count - personal.length).toList();
    for (final (i, m) in personal.indexed) {
      picked.insert(min(picked.length, 1 + i * 3), m);
    }
    return picked;
  }
}
