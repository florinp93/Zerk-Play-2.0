import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_settings.dart' hide LibraryView;
import 'package:zerk_play/data/libraries.dart';
import 'package:zerk_play/data/catalog_api.dart';
import 'package:zerk_play/ui/widgets/media_row.dart';

void main() {
  test('a page override beats the global cover size and can be cleared', () {
    final base = const AppSettings().copyWith(posterSize: PosterSize.large);
    expect(base.posterSizeOf('u', 'movies'), PosterSize.large);
    final set = base.withPosterSizeOverride('u', 'movies', PosterSize.tiny);
    expect(set.posterSizeOf('u', 'movies'), PosterSize.tiny);
    expect(set.posterSizeOf('u', 'favorites'), PosterSize.large);
    expect(set.posterSizeOf('v', 'movies'), PosterSize.large);
    expect(set.withPosterSizeOverride('u', 'movies', null).posterSizes, isEmpty);
  });

  test('overrides survive saving and loading', () async {
    SharedPreferences.setMockInitialValues({});
    await const AppSettings().withPosterSizeOverride('u', 'favorites', PosterSize.small).save();
    final loaded = await AppSettings.load();
    expect(loaded.posterSizeOverrideOf('u', 'favorites'), PosterSize.small);
  });

  test('the number of columns follows the width, so a lower interface scale shrinks covers', () {
    expect(posterGridColumns(1920, PosterSize.medium.cardWidth), 7);
    expect(posterGridColumns(1920, PosterSize.large.cardWidth), 5);
    expect(posterGridColumns(1920 / 0.7, PosterSize.medium.cardWidth), greaterThan(7));
    expect(posterGridColumns(1920, PosterSize.tiny.cardWidth), greaterThan(posterGridColumns(1920, PosterSize.small.cardWidth)));
  });

  test('the Movies tab only covers movie libraries', () {
    const movies = LibraryView(id: 'm', name: 'Movies', collectionType: 'movies');
    const home = LibraryView(id: 'h', name: 'Home videos', collectionType: 'homevideos');
    const mixed = LibraryView(id: 'x', name: 'Mixed');
    const hiddenMovies = LibraryView(id: 'k', name: 'Kids', collectionType: 'movies');
    final ids = [for (final l in Libraries.ofKind([movies, home, mixed, hiddenMovies], {'k'}, shows: false)) l.id];
    expect(ids, ['m']);
  });
}
