import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/playback/device_profile.dart';
import 'package:zerk_play/playback/player_settings.dart';

const caps = <String, Object?>{
  'passthrough': {'ac3': true, 'eac3': true, 'eac3joc': true, 'dts': true, 'dtshd': true, 'truehd': true},
};

List<Object?> stereoCaps(Map<String, Object?> profile) => [
      for (final p in profile['CodecProfiles'] as List)
        if ((p as Map)['Type'] == 'VideoAudio') p['Codec'],
    ];

String transcodeChannels(Map<String, Object?> profile) =>
    ((profile['TranscodingProfiles'] as List).first as Map)['MaxAudioChannels'] as String;

void main() {
  test('nothing ticked follows the HDMI sink', () {
    final profile = buildAndroidDeviceProfile(caps);
    expect(stereoCaps(profile), isEmpty);
    expect(transcodeChannels(profile), '6');
    expect(androidEncodesAc3(caps, const {}), isFalse);
  });

  test('optical chains get other surround audio as AC-3 5.1', () {
    const output = {PassthroughCodec.ac3, PassthroughCodec.dts};
    expect(androidEncodesAc3(caps, output), isTrue);
    expect(stereoCaps(buildAndroidDeviceProfile(caps, output: output)), isEmpty);
  });

  test('optical chains without AC-3 output keep other audio in stereo', () {
    const output = {PassthroughCodec.dts};
    expect(androidEncodesAc3(caps, output), isFalse);
    final profile = buildAndroidDeviceProfile(caps, output: output);
    expect(stereoCaps(profile), isNotEmpty);
    expect(transcodeChannels(profile), '2');
  });

  for (final lossless in [PassthroughCodec.truehd, PassthroughCodec.dtshd]) {
    test('${lossless.name} means an HDMI receiver that takes multichannel PCM', () {
      final output = {lossless, PassthroughCodec.ac3, PassthroughCodec.eac3};
      expect(androidEncodesAc3(caps, output), isFalse);
      final profile = buildAndroidDeviceProfile(caps, output: output);
      expect(stereoCaps(profile), isEmpty);
      expect(transcodeChannels(profile), '6');
      expect(transcodeChannels(buildAndroidDeviceProfile(caps, output: {lossless})), '6');
    });
  }
}
