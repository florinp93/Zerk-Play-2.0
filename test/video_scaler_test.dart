import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/playback/mpv/mpv_options.dart';
import 'package:zerk_play/playback/player_settings.dart';

void main() {
  test('new installs keep the scaler the quality preset picks', () {
    final p = PlayerSettings.fromJson({});
    expect(p.scaler, VideoScaler.auto);
    expect(p.antiRinging, isFalse);
    final o = buildMpvOptions(settings: p);
    expect(o['scale'], 'spline36');
    expect(o.containsKey('scale-antiring'), isFalse);
  });

  test('scaler choices survive a save and load', () {
    final p = const PlayerSettings().copyWith(scaler: VideoScaler.ewaLanczos, antiRinging: true);
    final back = PlayerSettings.fromJson(p.toJson());
    expect(back.scaler, VideoScaler.ewaLanczos);
    expect(back.antiRinging, isTrue);
  });

  test('a chosen scaler is applied after the high quality profile', () {
    final p = const PlayerSettings(videoQuality: VideoQuality.high, scaler: VideoScaler.lanczos, antiRinging: true);
    final keys = buildMpvOptions(settings: p).keys.toList();
    expect(keys.indexOf('scale'), greaterThan(keys.indexOf('profile')));
    expect(keys.indexOf('scale-antiring'), greaterThan(keys.indexOf('profile')));
    final o = buildMpvOptions(settings: p);
    expect(o['scale'], 'lanczos');
    expect(o['scale-antiring'], '0.6');
  });

  test('old saved scaler values still load', () {
    expect(PlayerSettings.fromJson({'scaler': 'ewaLanczos'}).scaler, VideoScaler.ewaLanczos);
    expect(PlayerSettings.fromJson({'scaler': 'lanczos'}).scaler, VideoScaler.lanczos);
    expect(PlayerSettings.fromJson({'scaler': 'gone'}).scaler, VideoScaler.auto);
  });

  test('automatic picture options leave the quality preset alone', () {
    final o = buildMpvOptions(settings: const PlayerSettings());
    expect(o['dscale'], 'mitchell');
    expect(o.containsKey('cscale'), isFalse);
    expect(o['sigmoid-upscaling'], 'yes');
    expect(o['deinterlace'], 'auto');
    expect(o.containsKey('hdr-compute-peak'), isFalse);
    expect(o.containsKey('hdr-peak-percentile'), isFalse);
    expect(o.containsKey('hdr-contrast-recovery'), isFalse);
  });

  test('picture options map to mpv and survive a save and load', () {
    final p = const PlayerSettings(videoQuality: VideoQuality.high).copyWith(
      scaler: VideoScaler.ewaLanczos4Sharpest,
      chromaScaler: 'ewa_lanczossharp',
      downscaler: 'catmull_rom',
      sigmoidUpscaling: false,
      deinterlace: 'yes',
      hdrComputePeak: 'no',
      hdrPeakPercentile: 99.995,
      hdrContrastRecovery: 0.0,
    );
    final back = PlayerSettings.fromJson(p.toJson());
    final o = buildMpvOptions(settings: back);
    final keys = o.keys.toList();
    expect(o['scale'], 'ewa_lanczos4sharpest');
    expect(o['cscale'], 'ewa_lanczossharp');
    expect(o['dscale'], 'catmull_rom');
    expect(keys.indexOf('dscale'), greaterThan(keys.indexOf('profile')));
    expect(o['sigmoid-upscaling'], 'no');
    expect(o['deinterlace'], 'yes');
    expect(o['hdr-compute-peak'], 'no');
    expect(o['hdr-peak-percentile'], '99.995');
    expect(o['hdr-contrast-recovery'], '0.0');
  });

  test('mpv.conf only mode sets none of the picture options', () {
    final o = buildMpvOptions(settings: const PlayerSettings(mpvConfOnly: true, deinterlace: 'yes'));
    expect(o.containsKey('deinterlace'), isFalse);
    expect(o.containsKey('sigmoid-upscaling'), isFalse);
  });
}
