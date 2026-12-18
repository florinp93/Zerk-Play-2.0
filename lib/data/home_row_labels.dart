import '../app/home_rows.dart';
import '../l10n/app_localizations.dart';
import 'catalog_api.dart' show ServerLibrary;
import 'season_events.dart';

String homeRowLabel(L10n l, String id,
    {Map<String, ServerLibrary> libraries = const {}, List<SeasonEvent> events = const []}) {
  if (HomeRowIds.libraryOf(id) case final library?) return l.latestIn(libraries[library]?.name ?? library);
  if (HomeRowIds.eventOf(id) case final event?) return events.where((x) => x.id == event).firstOrNull?.name ?? event;
  if (HomeRowIds.generated(id) case (:final kind, :final index)) {
    final name = switch (kind) {
      HomeRowIds.becauseMovie => l.homeRowBecauseMovie,
      HomeRowIds.becauseShow => l.homeRowBecauseShow,
      HomeRowIds.starring => l.homeRowStarring,
      HomeRowIds.directedBy => l.homeRowDirectedBy,
      HomeRowIds.tag => l.homeRowTaste,
      HomeRowIds.genre => l.homeRowGenre,
      _ => kind,
    };
    return kind == HomeRowIds.directedBy ? name : l.homeRowNumbered(name, index + 1);
  }
  return switch (id) {
    HomeRowIds.continueWatching => l.continueWatching,
    HomeRowIds.nextUp => l.homeRowNextUp,
    HomeRowIds.myMedia => l.myMedia,
    HomeRowIds.liveChannels => l.homeRowLiveTv,
    HomeRowIds.homeCollections => l.homeCollections,
    HomeRowIds.myList => l.myList,
    HomeRowIds.latestMovies => l.latestMovies,
    HomeRowIds.moods => l.moodShelfTitle,
    HomeRowIds.latestShows => l.latestShows,
    HomeRowIds.anime => l.homeRowAnime,
    HomeRowIds.trending => l.trendingThisWeek,
    HomeRowIds.forYou => l.recommendedForYou,
    HomeRowIds.collections => l.collections,
    HomeRowIds.topMovies => l.topRatedMovies,
    HomeRowIds.favorites => l.yourFavorites,
    HomeRowIds.recentlyReleased => l.recentlyReleased,
    HomeRowIds.topShows => l.topRatedShows,
    HomeRowIds.unseen => l.somethingUnseen,
    HomeRowIds.popularToRequest => l.popularToRequest,
    _ => id,
  };
}
