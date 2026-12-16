import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import 'release_info.dart';
import 'seerr_api.dart';

final class CollectionStop {
  CollectionStop.item(EmbyItem this.item) : media = null;
  CollectionStop.request(SeerrMedia this.media) : item = null;

  final EmbyItem? item;
  final SeerrMedia? media;

  int get year => item?.productionYear ?? item?.premiereDate?.year ?? media?.year ?? 9999;
  DateTime get date => item?.premiereDate ?? DateTime(year);
}

typedef RequestAllResult = ({int done, int total, int waiting, Object? error});

final class CollectionModel extends ChangeNotifier {
  CollectionModel(this._s, this.collection);

  final AppServices _s;
  final EmbyItem collection;

  List<CollectionStop>? stops;
  bool requesting = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  int get owned => stops?.where((x) => x.item != null).length ?? 0;

  String? get years {
    final known = stops?.map((x) => x.year).where((y) => y != 9999).toList() ?? const [];
    if (known.isEmpty) return null;
    return known.first == known.last ? '${known.first}' : '${known.first} – ${known.last}';
  }

  bool get hasMissing => stops?.any((x) => x.media != null) ?? false;

  List<SeerrMedia> get requestable => [
        for (final s in stops ?? const <CollectionStop>[])
          if (s.media != null && RequestStatuses.of(s.media!).canRequest) s.media!,
      ];

  EmbyItem? get firstToPlay {
    final films = stops?.map((s) => s.item).whereType<EmbyItem>().toList() ?? const [];
    return films.where((f) => !f.isPlayed).firstOrNull ?? films.firstOrNull;
  }

  Future<void> load() async {
    final items = await _s.catalog.collectionItems(collection);
    final stops = [for (final i in items) CollectionStop.item(i)];
    final seerr = _s.seerr;
    final tmdbCollection = int.tryParse(collection.providerIds['Tmdb'] ?? '');
    if (seerr != null && tmdbCollection != null) {
      try {
        final parts = await seerr.collectionParts(tmdbCollection);
        final owned = {for (final i in items) ?i.tmdbId};
        for (final p in parts) {
          if (!owned.contains(p.tmdbId) && !p.availability.isOnServer) stops.add(CollectionStop.request(p));
        }
      } catch (_) {}
    }
    stops.sort((a, b) => a.date.compareTo(b.date));
    this.stops = stops;
    _changed();
  }

  Future<RequestAllResult?> requestAll() async {
    final seerr = _s.seerr;
    final films = requestable;
    if (seerr == null || films.isEmpty || requesting) return null;
    requesting = true;
    _changed();
    var done = 0, waiting = 0;
    Object? error;
    for (final m in films) {
      try {
        await seerr.request(m);
        RequestStatuses.record(m, Availability.pending);
        done++;
        if ((await ReleaseInfos.load(seerr, m))?.notOut ?? false) waiting++;
      } catch (e) {
        error ??= e;
      }
    }
    requesting = false;
    _changed();
    return (done: done, total: films.length, waiting: waiting, error: error);
  }
}
