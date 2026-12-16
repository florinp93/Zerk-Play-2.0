import 'package:flutter/foundation.dart';

import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';
import 'recommendations.dart';
import 'release_info.dart';
import 'seerr_api.dart';
import 'title_tags.dart';

final class RequestModel extends ChangeNotifier {
  RequestModel(this._s, this.media, {required this.l10n});

  final AppServices _s;
  final L10n Function() l10n;

  SeerrMedia media;
  EmbyItem? libraryItem;
  final selectedSeasons = <int>{};
  bool busy = false;
  String? message;
  bool messageIsError = false;
  List<TitleTag> tags = const [];
  MixedItems similar = const [];
  List<SeerrQuality> qualities = const [];
  SeerrQuality? quality;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void start() {
    refresh();
    final m = media;
    _s.titleTags?.of(m.tmdbId, m.type).then((v) {
      tags = v;
      _changed();
    });
    _s.seerr?.qualities(m.type).then((v) {
      qualities = v;
      _changed();
    }).catchError((Object e) {
      debugPrint('[request] qualities: $e');
    });
    _s.recommender.moreLikeThis(tmdbId: m.tmdbId, type: m.type, animated: m.genreIds.contains(16)).then((v) {
      similar = v;
      _changed();
    }).catchError((Object e) {
      debugPrint('[request] more like ${m.key}: $e');
    });
  }

  Future<void> refresh() async {
    final seerr = _s.seerr;
    if (seerr == null) return;
    try {
      final details = await seerr.details(media.tmdbId, media.type);
      EmbyItem? lib;
      if (details.availability.isOnServer) {
        try {
          lib = details.embyItemId != null
              ? await _s.catalog.item(details.embyItemId!)
              : await _s.catalog.byTmdbId(details.tmdbId, series: details.isTv);
        } catch (_) {}
      }
      RequestStatuses.record(details, details.availability);
      ReleaseInfos.record(details);
      media = details;
      libraryItem = lib;
      selectedSeasons
        ..clear()
        ..addAll(requestableSeasons);
      _changed();
    } catch (e) {
      message = l10n().couldNotLoadDetails('$e');
      messageIsError = true;
      _changed();
    }
  }

  Iterable<int> get requestableSeasons =>
      media.seasons.where((s) => s.number > 0 && s.availability == Availability.none).map((s) => s.number);

  bool get canRequest => media.availability.canRequest && (!media.isTv || requestableSeasons.isNotEmpty);

  bool get requested => switch (RequestStatuses.of(media)) {
        Availability.pending || Availability.processing => true,
        _ => false,
      };

  SeerrQuality? get shownQuality => quality ?? qualities.where((q) => q.isDefault).firstOrNull;

  void chooseQuality(SeerrQuality q) {
    quality = q;
    _changed();
  }

  void toggleSeason(int number) {
    if (!selectedSeasons.remove(number)) selectedSeasons.add(number);
    _changed();
  }

  Future<bool> request() async {
    final seerr = _s.seerr;
    if (seerr == null || busy) return false;
    if (media.isTv && selectedSeasons.isEmpty) {
      message = l10n().pickSeason;
      messageIsError = true;
      _changed();
      return false;
    }
    busy = true;
    _changed();
    try {
      await seerr.request(media, seasons: media.isTv ? (selectedSeasons.toList()..sort()) : null, quality: quality);
      RequestStatuses.record(media, Availability.pending);
      final waits = ReleaseInfos.of(media)?.notOut ?? false;
      message = waits ? null : l10n().requestedMessage;
      messageIsError = false;
      await refresh();
      return true;
    } on SeerrException catch (e) {
      message = e.status == 403 ? l10n().requestNotAllowed : e.message;
      messageIsError = true;
      return false;
    } catch (e) {
      message = '$e';
      messageIsError = true;
      return false;
    } finally {
      busy = false;
      _changed();
    }
  }
}
