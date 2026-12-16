import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';

enum SpotlightKind { resume, nextUp, latest }

class SpotlightEntry {
  const SpotlightEntry(this.item, this.kind);

  final EmbyItem item;
  final SpotlightKind kind;

  String eyebrow(L10n l10n) => switch (kind) {
        SpotlightKind.resume => l10n.continueWatching,
        SpotlightKind.nextUp => [l10n.homeRowNextUp, item.episodeCode].whereType<String>().join('  ·  '),
        SpotlightKind.latest => l10n.spotlightNew,
      };

  String get title => item.isEpisode ? item.seriesName ?? item.name : item.name;

  static Future<List<SpotlightEntry>> load(AppServices s) async {
    final c = s.catalog;
    List<EmbyItem> none(Object _) => const [];
    final (resume, nextUp, latest) = await (
      c.resume(limit: 4).catchError(none),
      c.nextUp(limit: 4).catchError(none),
      c.latest(types: ['Movie', 'Series'], limit: 8).catchError(none),
    ).wait;
    final seen = <String>{};
    bool fresh(EmbyItem i) => seen.add(i.seriesId ?? i.id);
    return [
      ...resume.where((i) => !i.isEpisode && fresh(i)).take(1).map((i) => SpotlightEntry(i, SpotlightKind.resume)),
      ...[...resume.where((i) => i.isEpisode), ...nextUp].where(fresh).take(1).map((i) => SpotlightEntry(i, SpotlightKind.nextUp)),
      ...latest.where(fresh).take(3).map((i) => SpotlightEntry(i, SpotlightKind.latest)),
    ];
  }
}
