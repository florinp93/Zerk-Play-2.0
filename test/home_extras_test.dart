import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_settings.dart';
import 'package:zerk_play/app/home_rows.dart';
import 'package:zerk_play/data/emby_live_tv.dart';
import 'package:zerk_play/services/updater/updater.dart';
import 'package:zerk_play/ui/widgets/image_disk_cache.dart';

List<String> ids(List<HomeRowDef> rows) => [for (final r in rows) r.id];

void main() {
  group('Home rows', () {
    test('My Media is on and Live TV off by default, Live TV only with server channels', () {
      final plain = HomeRowIds.defaults();
      expect(ids(plain), contains(HomeRowIds.myMedia));
      expect(ids(plain), isNot(contains(HomeRowIds.liveChannels)));
      expect(ids(const HomeRowLayout().visible(plain)).take(4),
          [HomeRowIds.continueWatching, HomeRowIds.latestMovies, HomeRowIds.latestShows, HomeRowIds.myMedia]);
      final tv = HomeRowIds.defaults(liveTv: true);
      expect(ids(tv), contains(HomeRowIds.liveChannels));
      expect(ids(const HomeRowLayout().visible(tv)), isNot(contains(HomeRowIds.liveChannels)));
    });

    test('the library layout shows continue watching, My Media and one row per library', () {
      final defaults = HomeRowIds.defaults(seerr: true, moods: true, tags: true, libraries: ['m', 's']);
      final layout = HomeRowLayout.libraryLayout(defaults);
      expect(ids(layout.visible(defaults)), [
        HomeRowIds.continueWatching,
        HomeRowIds.myMedia,
        HomeRowIds.latestIn('m'),
        HomeRowIds.latestIn('s'),
      ]);
      final round = HomeRowLayout.fromJson(layout.toJson());
      expect(round, layout);
    });

    test('the library layout keeps a separate Next up row when the user had it', () {
      final defaults = HomeRowIds.defaults(libraries: ['m']);
      final layout = HomeRowLayout.libraryLayout(defaults).toggled(HomeRowIds.nextUp, true);
      expect(ids(layout.visible(defaults)).take(3), [HomeRowIds.continueWatching, HomeRowIds.nextUp, HomeRowIds.myMedia]);
    });
  });

  group('Live TV programs', () {
    test('read images and recording state from the server', () {
      final p = TvProgram.fromJson({
        'Id': 'p1',
        'ChannelId': 'c1',
        'Name': 'News',
        'StartDate': '2026-12-05T18:00:00Z',
        'EndDate': '2026-12-05T19:00:00Z',
        'ImageTags': {'Primary': 'a', 'Thumb': 'b'},
        'BackdropImageTags': ['c'],
        'IsSeries': true,
        'TimerId': 't1',
        'SeriesTimerId': '',
      })!;
      expect(p.imageTag, 'a');
      expect(p.thumbTag, 'b');
      expect(p.backdropTag, 'c');
      expect(p.isSeries, isTrue);
      expect(p.isRecording, isTrue);
      expect(p.isSeriesRecording, isFalse);
      final cleared = p.withTimers();
      expect(cleared.isRecording, isFalse);
      expect(cleared.title, 'News');
    });
  });

  group('Image cache', () {
    Uint8List bytes(List<int> head, List<int> tail, {int pad = 40}) =>
        Uint8List.fromList([...head, ...List.filled(pad, 0), ...tail]);

    test('accepts complete images', () {
      expect(looksLikeImage(bytes([0xFF, 0xD8, 0xFF, 0xE0], [0xFF, 0xD9])), isTrue);
      expect(looksLikeImage(bytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], [0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])), isTrue);
      final webp = Uint8List(64)
        ..setAll(0, [0x52, 0x49, 0x46, 0x46, 56, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);
      expect(looksLikeImage(webp), isTrue);
    });

    test('rejects empty, cut short and non-image answers', () {
      expect(looksLikeImage(Uint8List(0)), isFalse);
      expect(looksLikeImage(bytes([0xFF, 0xD8, 0xFF, 0xE0], [0x00, 0x00], pad: 200)), isFalse);
      expect(looksLikeImage(Uint8List.fromList('<?xml version="1.0"?><Error/>'.codeUnits)), isFalse);
      expect(looksLikeImage(Uint8List.fromList('<svg xmlns="http://www.w3.org/2000/svg"></svg>'.codeUnits)), isFalse);
      final cut = Uint8List(64)
        ..setAll(0, [0x52, 0x49, 0x46, 0x46, 200, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);
      expect(looksLikeImage(cut), isFalse);
    });
  });

  group('Update feed', () {
    test('takes the newest release from the GitHub feed', () {
      const atom = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Release notes from Zerk-Play-2.0</title>
  <entry>
    <id>tag:github.com,2008:Repository/1/v2-beta.19</id>
    <link rel="alternate" type="text/html" href="https://github.com/florinp93/Zerk-Play-2.0/releases/tag/v2-beta.19"/>
    <title>Zerk Play 2 beta 19 &amp; more</title>
  </entry>
  <entry>
    <link rel="alternate" type="text/html" href="https://github.com/florinp93/Zerk-Play-2.0/releases/tag/v2-beta.18"/>
    <title>Zerk Play 2 beta 18</title>
  </entry>
</feed>''';
      final latest = Updater.latestFromFeed(atom)!;
      expect(latest.tag, 'v2-beta.19');
      expect(latest.name, 'Zerk Play 2 beta 19 & more');
      expect(Updater.latestFromFeed('<feed></feed>'), isNull);
    });
  });

  group('Episode order', () {
    test('is kept per series and survives a save', () async {
      SharedPreferences.setMockInitialValues({});
      final s = const AppSettings().withNewestFirst('a', true).withNewestFirst('b', true).withNewestFirst('a', false);
      expect(s.newestFirst('a'), isFalse);
      expect(s.newestFirst('b'), isTrue);
      await s.save();
      expect((await AppSettings.load()).newestFirst('b'), isTrue);
    });
  });

  group('Menu style', () {
    test('a pinned side menu from before carries over', () async {
      SharedPreferences.setMockInitialValues({'flutter.app.settings.v2': '{"pinSideMenu": true}'});
      expect((await AppSettings.load()).menuLayout, MenuLayout.pinned);
      SharedPreferences.setMockInitialValues({'flutter.app.settings.v2': '{}'});
      expect((await AppSettings.load()).menuLayout, MenuLayout.side);
    });

    test('the top bar survives a save', () async {
      SharedPreferences.setMockInitialValues({});
      await const AppSettings(menuLayout: MenuLayout.top).save();
      expect((await AppSettings.load()).menuLayout, MenuLayout.top);
    });
  });
}
