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
    expect(o['scale-antiring'], '0');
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
    expect(o['cscale'], 'spline36');
    expect(o['sigmoid-upscaling'], 'yes');
    expect(o['deinterlace'], 'auto');
    expect(o.containsKey('hdr-compute-peak'), isFalse);
    expect(o.containsKey('hdr-peak-percentile'), isFalse);
    expect(o.containsKey('hdr-contrast-recovery'), isFalse);
  });

  test('picture options map to mpv and survive a save and load', () {
    final p = const PlayerSettings(videoQuality: VideoQuality.high).copyWith(
      scaler: VideoScaler.ewaLanczos4Sharpest,
      chromaScaler: 'mitchell',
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
    expect(o['cscale'], 'mitchell');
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

  test('a CPU deinterlacer replaces the automatic one and copies frames back', () {
    final o = buildMpvOptions(settings: const PlayerSettings(deinterlacer: 'bwdif', hwdec: 'd3d11va'));
    expect(o['deinterlace'], 'no');
    expect(o['vf'], '@zdeint:lavfi-bwdif=mode=send_field:deint=interlaced');
    expect(o['hwdec'], 'd3d11va-copy');
    final on = buildMpvOptions(settings: const PlayerSettings(deinterlacer: 'yadif', deinterlace: 'yes', hwdec: 'auto-safe'));
    expect(on['vf'], '@zdeint:lavfi-yadif=mode=send_field:deint=all');
    expect(on['hwdec'], 'auto-copy-safe');
    final off = buildMpvOptions(settings: const PlayerSettings(deinterlacer: 'bwdif', deinterlace: 'no', hwdec: 'd3d11va'));
    expect(off.containsKey('vf'), isFalse);
    expect(off['deinterlace'], 'no');
    expect(off['hwdec'], 'd3d11va');
  });

  test('chroma never inherits a sharpened luma scaler', () {
    expect(buildMpvOptions(settings: const PlayerSettings(videoQuality: VideoQuality.high))['cscale'], 'ewa_lanczos');
    expect(buildMpvOptions(settings: const PlayerSettings(videoQuality: VideoQuality.fast))['cscale'], 'bilinear');
    expect(PlayerSettings.fromJson({'cscale': 'ewa_lanczossharp'}).chromaScaler, 'ewa_lanczos');
    expect(PlayerSettings.fromJson({'cscale': 'ewa_lanczos4sharpest'}).chromaScaler, 'ewa_lanczos');
    expect(PlayerSettings.fromJson({'cscale': 'mitchell'}).chromaScaler, 'mitchell');
    expect(PlayerSettings.fromJson({'cscale': 'junk'}).chromaScaler, 'auto');
  });

  test('picking a quality preset sets the rows it controls', () {
    const custom = PlayerSettings(scaler: VideoScaler.lanczos, chromaScaler: 'mitchell', downscaler: 'hermite');
    final high = custom.withQuality(VideoQuality.high);
    expect((high.scaler, high.chromaScaler, high.downscaler), (VideoScaler.auto, 'auto', 'auto'));
    expect((high.antiRinging, high.sigmoidUpscaling), (true, true));
    final fast = custom.withQuality(VideoQuality.fast);
    expect((fast.antiRinging, fast.sigmoidUpscaling), (false, false));
    final o = buildMpvOptions(settings: fast);
    expect(o['profile'], 'fast');
    expect(o['sigmoid-upscaling'], 'no');
    expect(buildMpvOptions(settings: high.copyWith(antiRinging: false))['scale-antiring'], '0');
  });

  test('the user mpv.conf is read by mpv at start-up', () {
    final none = buildMpvOptions(settings: const PlayerSettings());
    expect((none['config'], none['load-auto-profiles'], none.containsKey('config-dir')), ('no', 'no', false));
    final own = buildMpvOptions(settings: const PlayerSettings(), userConfigDir: 'C:/conf');
    expect((own['config'], own['config-dir'], own['load-auto-profiles']), ('yes', 'C:/conf', 'yes'));
  });

  test('NVDEC copies back on Windows, where the renderer is Direct3D 11', () {
    expect(platformHwdec('nvdec', linux: false), 'nvdec-copy');
    expect(platformHwdec('nvdec', linux: true), 'nvdec');
    expect(platformHwdec('d3d11va', linux: true), 'auto-safe');
    expect(platformHwdec('d3d11va', linux: false), 'd3d11va');
  });

  test('the automatic deinterlacer keeps direct hardware decoding', () {
    final o = buildMpvOptions(settings: const PlayerSettings(hwdec: 'd3d11va'));
    expect(o['deinterlace'], 'auto');
    expect(o['hwdec'], 'd3d11va');
    expect(o.containsKey('vf'), isFalse);
  });

  test('interpolation filter and threshold reach mpv and survive a save', () {
    final p = const PlayerSettings(smoothMotion: true).copyWith(interpolationFilter: 'mitchell', interpolationThreshold: -1);
    final back = PlayerSettings.fromJson(p.toJson());
    expect(back.interpolationFilter, 'mitchell');
    expect(back.interpolationThreshold, -1);
    final o = buildMpvOptions(settings: back);
    expect(o['interpolation'], 'yes');
    expect(o['tscale'], 'mitchell');
    expect(o['interpolation-threshold'], '-1.0');
  });
}
