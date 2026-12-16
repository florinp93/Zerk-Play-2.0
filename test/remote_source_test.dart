import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/core/emby/models/media_source.dart';
import 'package:zerk_play/l10n/app_localizations_en.dart';
import 'package:zerk_play/ui/pages/hero.dart';

MediaSourceInfo source(Map<String, Object?> extra) =>
    MediaSourceInfo.fromJson({'Id': 'a', 'Container': 'mkv', 'SupportsDirectPlay': true, ...extra});

EmbyItem episode(int season, int number, String name) => EmbyItem.fromJson(
    {'Id': '$season-$number', 'Name': name, 'Type': 'Episode', 'ParentIndexNumber': season, 'IndexNumber': number});

void main() {
  test('http sources play from their own address', () {
    final s = source({'Protocol': 'Http', 'IsRemote': true, 'Path': 'https://cdn.example.com/a/b.mkv?t=1'});
    expect(s.remoteUrl.toString(), 'https://cdn.example.com/a/b.mkv?t=1');
  });

  test('file, header-protected, live and non-http sources go through the server', () {
    expect(source({'Protocol': 'File', 'Path': '/mnt/media/a.mkv'}).remoteUrl, isNull);
    expect(source({'Protocol': 'Http', 'Path': 'https://x.example/a.mkv', 'RequiredHttpHeaders': {'Cookie': 'c'}}).remoteUrl,
        isNull);
    expect(source({'Protocol': 'Http', 'Path': 'https://x.example/a.ts', 'LiveStreamId': 'l'}).remoteUrl, isNull);
    expect(source({'Protocol': 'Http', 'Path': 'rtsp://x.example/a'}).remoteUrl, isNull);
    expect(source({'Protocol': 'Http'}).remoteUrl, isNull);
  });

  test('specials inside a season are labelled, not numbered', () {
    final l10n = L10nEn();
    expect(episodeListTitle(l10n, episode(0, 2, 'Oscar Special'), marksSpecials: true), 'Special - Oscar Special');
    expect(episodeListTitle(l10n, episode(2, 3, 'Snitch'), marksSpecials: true), '3. Snitch');
    expect(episodeListTitle(l10n, episode(0, 2, 'Oscar Special')), '2. Oscar Special');
  });
}
