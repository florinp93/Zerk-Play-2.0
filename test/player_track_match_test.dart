import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/playback/player_backend.dart';
import 'package:zerk_play/playback/track_policy.dart';

void main() {
  test('a file track is matched by its place among the file tracks', () {
    const tracks = [
      PlayerTrack(id: '0:0', type: 'audio', ordinal: 1),
      PlayerTrack(id: '1:0', type: 'sub', ordinal: 1),
      PlayerTrack(id: '2:0', type: 'sub', ordinal: 2),
    ];
    expect(TrackPolicy.playerTrack(tracks, 'sub', 4, ordinal: 2, fromFile: true)?.id, '2:0');
  });

  test('a converted stream only matches the subtitles its playlist lists', () {
    const listed = [
      PlayerTrack(id: '1:0', type: 'sub', ordinal: 1, ffIndex: 3),
      PlayerTrack(id: '1:1', type: 'sub', ordinal: 2, ffIndex: 4),
    ];
    expect(TrackPolicy.playerTrack(listed, 'sub', 4, ordinal: 2, fromFile: false)?.id, '1:1');
    expect(TrackPolicy.playerTrack(listed, 'sub', 5, ordinal: 1, fromFile: false), isNull);
  });

  test('the caption track of a converted stream is never taken for a file subtitle', () {
    const captions = [PlayerTrack(id: '2:0', type: 'sub', ordinal: 1)];
    expect(TrackPolicy.playerTrack(captions, 'sub', 3, ordinal: 1, fromFile: false), isNull);
    expect(TrackPolicy.playerTrack(const [PlayerTrack(id: '2:0', type: 'sub')], 'sub', 3, ordinal: 1, fromFile: true), isNull);
  });
}
