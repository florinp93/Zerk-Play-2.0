import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/playback/display_refresh.dart';
import 'package:zerk_play/playback/player_settings.dart';

void main() {
  const monitor = {23, 24, 25, 29, 30, 50, 59, 60, 100, 119, 120, 143, 144, 165, 239, 240};
  const tv = {23, 24, 25, 29, 30, 50, 59, 60};

  test('refresh matching picks the film rate itself', () {
    expect(DisplayRefreshMatcher.pickRate(tv, 23.976), 23);
    expect(DisplayRefreshMatcher.pickRate(monitor, 23.976), 23);
    expect(DisplayRefreshMatcher.pickRate(tv, 25), 25);
    expect(DisplayRefreshMatcher.pickRate({60, 75}, 23.976), isNull);
  });

  test('the beam simulator picks the highest repeating rate', () {
    expect(DisplayRefreshMatcher.pickRate(monitor, 23.976, highest: true), 239);
    expect(DisplayRefreshMatcher.pickRate(monitor, 59.94, highest: true), 239);
    expect(DisplayRefreshMatcher.pickRate(monitor, 25, highest: true), 100);
    expect(DisplayRefreshMatcher.pickRate(tv, 59.94, highest: true), isNull);
    expect(DisplayRefreshMatcher.pickRate(tv, 23.976, highest: true), isNull);
  });

  test('a rate fits only as a multiple, and twice or more for the beam', () {
    expect(DisplayRefreshMatcher.fits(120, 24), isTrue);
    expect(DisplayRefreshMatcher.fits(24, 24), isTrue);
    expect(DisplayRefreshMatcher.fits(24, 24, highest: true), isFalse);
    expect(DisplayRefreshMatcher.fits(240, 23.976), isFalse);
    expect(DisplayRefreshMatcher.fits(DisplayRefreshMatcher.actualHz(239), 23.976, highest: true), isTrue);
    expect(DisplayRefreshMatcher.multipleOf(DisplayRefreshMatcher.actualHz(239), 59.94), 4);
  });

  test('beam simulator settings survive a save', () {
    const s = PlayerSettings(beamSimulator: true, beamGain: 0.5, beamReverse: true);
    final back = PlayerSettings.fromJson(s.toJson());
    expect(back.beamSimulator, isTrue);
    expect(back.beamGain, 0.5);
    expect(back.beamReverse, isTrue);
    expect(PlayerSettings.fromJson(const {}).beamSimulator, isFalse);
  });
}
