import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/app/app_settings.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/data/library_model.dart';

EmbyItem film(String name, double rating) =>
    EmbyItem.fromJson({'Id': name, 'Name': name, 'Type': 'Movie', 'CommunityRating': rating});

void main() {
  test('a stored sort keeps its direction and falls back when it is not offered', () {
    const sorts = [LibrarySort.name, LibrarySort.rating];
    final up = SortChoice.of(LibrarySort.rating).flipped;
    expect(up.stored, 'rating:asc');
    final read = SortChoice.parse(up.stored, sorts)!;
    expect((read.sort, read.descending), (LibrarySort.rating, false));
    expect(SortChoice.parse('added:desc', sorts), isNull);
    expect(SortChoice.parse(null, sorts), isNull);
  });

  test('the menu entry and the library share one key when there is one library', () {
    expect(SortChoice.pageKey(kind: 'movies', libraryIds: ['7'], anime: false), 'library:7');
    expect(SortChoice.pageKey(kind: 'movies', libraryIds: ['7', '8'], anime: false), 'movies');
    expect(SortChoice.pageKey(kind: 'anime', libraryIds: ['7'], anime: true), 'anime');
  });

  test('local ordering follows the direction', () {
    final items = [film('The Beta', 5), film('Alpha', 9), film('Gamma', 7)];
    SortChoice.of(LibrarySort.name).order(items);
    expect([for (final i in items) i.name], ['Alpha', 'The Beta', 'Gamma']);
    SortChoice.of(LibrarySort.name).flipped.order(items);
    expect([for (final i in items) i.name], ['Gamma', 'The Beta', 'Alpha']);
    SortChoice.of(LibrarySort.rating).flipped.order(items);
    expect([for (final i in items) i.communityRating], [5, 7, 9]);
  });

  test('settings remember it per user and library', () {
    final s = const AppSettings().withLibrarySort('u1', 'library:7', 'rating:asc');
    expect(s.librarySortOf('u1', 'library:7'), 'rating:asc');
    expect(s.librarySortOf('u2', 'library:7'), isNull);
  });
}
