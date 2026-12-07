import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/core/emby/models/media_source.dart';
import 'package:zerk_play/playback/device_profile.dart';
import 'package:zerk_play/playback/player_settings.dart';
import 'package:zerk_play/playback/track_memory.dart';
import 'package:zerk_play/playback/track_policy.dart';

void main() {
  test('the desktop profile lets mpv show teletext subtitles itself', () {
    final subs = (buildDesktopDeviceProfile()['SubtitleProfiles'] as List).cast<Map<String, Object?>>();
    expect(subs.where((s) => s['Method'] == 'Embed').map((s) => s['Format']), containsAll(['dvb_teletext', 'teletext']));
    expect(subs.where((s) => s['Method'] == 'External').map((s) => s['Format']), isNot(contains('dvb_teletext')));
  });

  test('a subtitle choice is remembered for the next play', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await TrackMemory.load('series1'), isNull);
    await TrackMemory.save('series1', StickyLanguages(audio: 'eng', subtitlesOff: true));
    final back = await TrackMemory.load('series1');
    expect((back?.audio, back?.subtitle, back?.subtitlesOff, back?.subtitleForced), ('eng', null, true, false));

    final source = MediaSourceInfo(id: 'm', chapters: const [], streams: [
      MediaStream(index: 0, type: MediaStreamType.video),
      MediaStream(index: 1, type: MediaStreamType.audio, language: 'eng'),
      MediaStream(index: 2, type: MediaStreamType.subtitle, language: 'eng', codec: 'dvb_teletext'),
    ]);
    const settings = PlayerSettings(subtitleMode: SubtitleMode.always, preferredSubtitleLanguage: 'eng');
    expect(TrackPolicy.choose(source, settings).subtitleIndex, 2);
    expect(TrackPolicy.choose(source, settings, sticky: back).subtitleIndex, isNull);
  });
}
