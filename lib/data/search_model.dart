import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import 'catalog_api.dart';
import 'seerr_api.dart';

class SearchModel extends ChangeNotifier {
  SearchModel(this.s);

  final AppServices s;
  String query = '';
  bool searching = false;
  List<EmbyItem> movies = const [], shows = const [], episodes = const [], collections = const [];
  List<SeerrMedia> requestable = const [];
  bool _disposed = false;
  int _generation = 0;

  bool get empty => movies.isEmpty && shows.isEmpty && episodes.isEmpty && collections.isEmpty && requestable.isEmpty;

  Future<void> search(String text) async {
    final q = text.trim();
    if (q == query) return;
    query = q;
    final generation = ++_generation;
    movies = shows = episodes = collections = const [];
    requestable = const [];
    searching = q.length >= 2;
    notifyListeners();
    if (!searching) return;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (_disposed || generation != _generation) return;
    final c = s.catalog;
    final external = s.tmdb == null && s.seerr == null ? null : s.recommender.search(q).then(s.recommender.resolve)
        .catchError((Object e) {
          debugPrint('[search] discovery: $e');
          return <Object>[];
        });
    final results = await Future.wait([
      for (final type in ['Movie', 'Series', 'Episode'])
        c.query(searchTerm: q, types: [type], limit: 30, sortBy: 'SortName').then((p) => p.items)
            .catchError((Object _) => <EmbyItem>[]),
      matchingCollections(c, q),
    ]);
    if (_disposed || generation != _generation) return;
    movies = [...results[0]];
    shows = [...results[1]];
    episodes = results[2];
    collections = results[3];
    searching = external != null;
    notifyListeners();
    if (external == null) return;
    final resolved = await external;
    if (_disposed || generation != _generation) return;
    final have = {for (final i in [...movies, ...shows]) i.id};
    for (final item in resolved.whereType<EmbyItem>()) {
      if (have.add(item.id)) (item.isSeries ? shows : movies).add(item);
    }
    final owned = {for (final i in [...movies, ...shows]) ?i.tmdbId};
    requestable = s.seerr == null ? const [] : [
      for (final m in resolved.whereType<SeerrMedia>())
        if (!m.availability.isOnServer && !owned.contains(m.tmdbId)) m,
    ];
    searching = false;
    notifyListeners();
  }

  static Future<List<EmbyItem>> matchingCollections(CatalogApi c, String q) async {
    final words = _fold(q).split(' ').where((w) => w.isNotEmpty).toList();
    try {
      final all = await c.allCollections().timeout(const Duration(seconds: 8));
      return [for (final col in all) if (words.every(_fold(col.name).contains)) col].take(30).toList();
    } catch (e) {
      debugPrint('[search] collections: $e');
      return const [];
    }
  }

  static const _accents = {'ă': 'a', 'â': 'a', 'á': 'a', 'à': 'a', 'ä': 'a', 'î': 'i', 'í': 'i', 'ș': 's', 'ş': 's',
      'ț': 't', 'ţ': 't', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ó': 'o', 'ö': 'o', 'ô': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c'};

  static String _fold(String s) =>
      s.toLowerCase().split('').map((ch) => _accents[ch] ?? ch).join().replaceAll(RegExp(r'[^a-z0-9]+'), ' ');

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
