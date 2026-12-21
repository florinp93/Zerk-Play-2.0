import '../core/emby/models/emby_item.dart';
import '../l10n/app_localizations.dart';

String? formatRuntime(L10n l10n, Duration? d) {
  if (d == null || d.inMinutes <= 0) return null;
  final h = d.inHours, m = d.inMinutes % 60;
  return h > 0 ? (m > 0 ? l10n.runtimeHoursMinutes(h, m) : l10n.runtimeHours(h)) : l10n.runtimeMinutes(m);
}

String episodeListTitle(L10n l10n, EmbyItem e, {bool marksSpecials = false}) {
  if (marksSpecials && e.parentIndexNumber == 0) return '${l10n.specialEpisode} - ${e.name}';
  final end = e.indexNumberEnd != null && e.indexNumberEnd != e.indexNumber ? '-${e.indexNumberEnd}' : '';
  return '${e.indexNumber ?? '•'}$end. ${e.name}';
}
