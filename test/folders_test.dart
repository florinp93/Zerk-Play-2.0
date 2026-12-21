import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/data/folders.dart';

EmbyItem item(
  String id,
  String name, {
  String type = 'Movie',
  bool folder = false,
  bool played = false,
  int? position,
  int? runtime,
  int? unplayed,
  int? recursive,
  DateTime? added,
  DateTime? released,
  String? path,
  Map<String, String> ids = const {},
  String? image,
  DateTime? lastPlayed,
}) =>
    EmbyItem(
      id: id,
      name: name,
      type: type,
      isFolder: folder,
      isPlayed: played,
      playbackPositionTicks: position,
      runTimeTicks: runtime,
      unplayedItemCount: unplayed,
      recursiveItemCount: recursive,
      dateCreated: added,
      premiereDate: released,
      path: path,
      providerIds: ids,
      primaryImageTag: image,
      lastPlayedDate: lastPlayed,
    );

EmbyItem folder(String id, String name, {bool played = false, int? unplayed, int? recursive, DateTime? added}) =>
    item(id, name, type: 'Folder', folder: true, played: played, unplayed: unplayed, recursive: recursive, added: added);

void main() {
  group('extras', () {
    test('recognises the standard extras folder names', () {
      expect(isExtrasFolderName('EXTRAS'), isTrue);
      expect(isExtrasFolderName('Behind The Scenes'), isTrue);
      expect(isExtrasFolderName(' deleted scenes '), isTrue);
      expect(isExtrasFolderName('Season 1'), isFalse);
      expect(isExtrasFolderName('Extras of Doom'), isFalse);
    });

    test('extras folders do not stop a folder being a single movie', () {
      final movie = item('m', 'Heat');
      final kids = [movie, folder('e', 'Extras'), folder('b', 'BEHIND THE SCENES')];
      expect(singleMovie(kids)?.id, 'm');
    });

    test('other subfolders or several videos are not a single movie', () {
      expect(singleMovie([item('m', 'Heat'), folder('f', 'Disc 2')]), isNull);
      expect(singleMovie([item('a', 'A'), item('b', 'B')]), isNull);
      expect(singleMovie([folder('f', 'Disc 2')]), isNull);
      expect(singleMovie(const []), isNull);
    });

    test('a folder with a moderate item count is worth probing', () {
      expect(couldBeMovieFolder(folder('f', 'Heat', recursive: 3)), isTrue);
      expect(couldBeMovieFolder(folder('f', 'Library', recursive: 900)), isFalse);
      expect(couldBeMovieFolder(item('s', 'Show', type: 'Series', folder: true)), isFalse);
    });
  });

  group('next to play', () {
    test('resumes the video in progress before the next unwatched one', () {
      final videos = [
        item('1', 'a', played: true),
        item('2', 'b', position: 600000000, runtime: 3000000000),
        item('3', 'c'),
      ];
      final next = nextToPlay(videos)!;
      expect(next.item.id, '2');
      expect(next.start, const Duration(seconds: 60));
    });

    test('picks the most recently played of several in-progress videos', () {
      final videos = [
        item('1', 'a', position: 10000000, lastPlayed: DateTime(2026, 1, 1)),
        item('2', 'b', position: 10000000, lastPlayed: DateTime(2026, 3, 1)),
      ];
      expect(nextToPlay(videos)!.item.id, '2');
    });

    test('starts the first unwatched video from the beginning', () {
      final next = nextToPlay([item('1', 'a', played: true), item('2', 'b'), item('3', 'c')])!;
      expect(next.item.id, '2');
      expect(next.start, isNull);
    });

    test('everything watched starts over from the first video', () {
      expect(nextToPlay([item('1', 'a', played: true), item('2', 'b', played: true)])!.item.id, '1');
    });

    test('nothing playable gives null', () {
      expect(nextToPlay([folder('f', 'x')]), isNull);
      expect(nextToPlay(const []), isNull);
    });
  });

  group('status', () {
    test('a multi-video folder shows its unwatched count', () {
      final s = statusOf(folder('f', 'Pack', unplayed: 3, recursive: 5));
      expect(s.unwatched, 3);
      expect(s.allWatched, isFalse);
    });

    test('turns into a watched mark when nothing is left', () {
      expect(statusOf(folder('f', 'Pack', unplayed: 0, recursive: 5)).allWatched, isTrue);
      expect(statusOf(folder('f', 'Pack', played: true)).allWatched, isTrue);
    });

    test('a movie folder takes watched state and progress from the movie', () {
      final movie = item('m', 'Heat', position: 5000000000, runtime: 10000000000);
      final s = statusOf(folder('f', 'Heat'), movie: movie);
      expect(s.progress, 0.5);
      expect(s.allWatched, isFalse);
      expect(statusOf(folder('f', 'Heat'), movie: item('m', 'Heat', played: true)).allWatched, isTrue);
    });
  });

  group('sorting', () {
    final a = item('a', 'Alpha', added: DateTime(2026, 1, 1), released: DateTime(2000), played: true);
    final b = item('b', 'The Beta', added: DateTime(2026, 3, 1), released: DateTime(2020));
    final c = item('c', 'Gamma', added: DateTime(2026, 2, 1), released: DateTime(2010));
    final f = folder('f', 'Zed', added: DateTime(2020), unplayed: 1, recursive: 2);

    List<String> ids(FolderSort s) => [for (final i in sortFolderItems([c, a, f, b], s)) i.id];

    test('folders stay ahead of files in every order', () {
      for (final s in FolderSort.values) {
        expect(ids(s).first, 'f');
      }
    });

    test('by name ignores a leading article', () {
      expect(ids(FolderSort.name), ['f', 'a', 'b', 'c']);
    });

    test('by date added puts the newest first', () {
      expect(ids(FolderSort.added), ['f', 'b', 'c', 'a']);
    });

    test('by release date puts the newest first', () {
      expect(ids(FolderSort.released), ['f', 'b', 'c', 'a']);
    });

    test('unwatched puts watched files last', () {
      expect(ids(FolderSort.unwatched), ['f', 'b', 'c', 'a']);
    });
  });

  group('per folder memory', () {
    test('remembers each folder on its own and falls back to the default', () {
      var stored = <String, String>{};
      stored = FolderPrefs.withSort(stored, 'u', 'f1', FolderSort.added);
      stored = FolderPrefs.withSort(stored, 'u', 'f2', FolderSort.unwatched);
      expect(FolderPrefs.sortOf(stored, 'u', 'f1'), FolderSort.added);
      expect(FolderPrefs.sortOf(stored, 'u', 'f2'), FolderSort.unwatched);
      expect(FolderPrefs.sortOf(stored, 'u', 'f3'), FolderSort.name);
      expect(FolderPrefs.sortOf(stored, 'other', 'f1'), FolderSort.name);
    });

    test('keeps the map bounded by dropping the oldest entries', () {
      var stored = <String, String>{};
      for (var i = 0; i < 450; i++) {
        stored = FolderPrefs.withSort(stored, 'u', 'f$i', FolderSort.added);
      }
      expect(stored.length, 400);
      expect(stored.containsKey('u/f0'), isFalse);
      expect(stored.containsKey('u/f449'), isTrue);
    });

    test('library default toggles on and off per user', () {
      var stored = <String>[];
      stored = FolderPrefs.withDefault(stored, 'u', 'lib', true);
      expect(FolderPrefs.isDefault(stored, 'u', 'lib'), isTrue);
      expect(FolderPrefs.isDefault(stored, 'v', 'lib'), isFalse);
      stored = FolderPrefs.withDefault(stored, 'u', 'lib', true);
      expect(stored.length, 1);
      stored = FolderPrefs.withDefault(stored, 'u', 'lib', false);
      expect(stored, isEmpty);
    });
  });

  group('file names', () {
    test('takes the last part of Windows and POSIX paths', () {
      expect(fileNameOf(r'D:\Media\Home\clip 01.mkv'), 'clip 01.mkv');
      expect(fileNameOf('/mnt/media/Home/clip.mp4'), 'clip.mp4');
      expect(fileNameOf('clip.mp4'), 'clip.mp4');
      expect(fileNameOf(null), '');
    });

    test('shows the file name for videos the server could not identify', () {
      final raw = item('v', 'clip', type: 'Video', path: '/mnt/Home/clip 01.mkv');
      expect(displayName(raw), 'clip 01.mkv');
    });

    test('keeps the title for identified videos and for folders', () {
      final known = item('v', 'Heat', path: '/mnt/Heat.mkv', ids: {'Tmdb': '949'});
      expect(displayName(known), 'Heat');
      expect(displayName(folder('f', 'Home videos')), 'Home videos');
      expect(displayName(item('v', 'clip', type: 'Video')), 'clip');
    });
  });

  group('A-Z index', () {
    test('letters ignore articles and accents and collect the rest under #', () {
      expect(letterOf('The Matrix'), 'M');
      expect(letterOf('Éclair'), 'E');
      expect(letterOf('Șoapte'), 'S');
      expect(letterOf('2001: A Space Odyssey'), '#');
      expect(letterOf(''), '#');
    });

    test('the alphabet lists only letters that exist, with # first', () {
      expect(alphabetOf(['Zed', '12 Monkeys', 'Alpha', 'Apple']), ['#', 'A', 'Z']);
    });

    test('finds the first item of a letter', () {
      final names = ['12 Monkeys', 'Alpha', 'Apple', 'Beta', 'The Cat'];
      expect(indexOfLetter(names, 'A'), 1);
      expect(indexOfLetter(names, 'C'), 4);
      expect(indexOfLetter(names, 'Q'), -1);
    });

    test('the bar only shows for large name-sorted folders', () {
      expect(wantsAlphabet(alphabetMinItems, FolderSort.name), isTrue);
      expect(wantsAlphabet(alphabetMinItems - 1, FolderSort.name), isFalse);
      expect(wantsAlphabet(500, FolderSort.added), isFalse);
    });
  });

  group('folder cover', () {
    test('takes the first child by name that has a poster, skipping extras', () {
      final children = [
        item('b', 'Beta', image: 'tb'),
        folder('x', 'Extras'),
        item('a', 'Alpha'),
        item('c', 'Charlie', image: 'tc'),
      ];
      expect(coverFrom(children)?.id, 'b');
    });

    test('prefers a subfolder with its own picture before loose files', () {
      final sub = item('s', 'Zeta', type: 'Folder', folder: true, image: 'ts');
      expect(coverFrom([item('a', 'Alpha', image: 'ta'), sub])?.id, 's');
    });

    test('is empty when nothing inside has a poster', () {
      expect(coverFrom([folder('f', 'Phase One'), item('a', 'Alpha')]), isNull);
    });
  });
}
