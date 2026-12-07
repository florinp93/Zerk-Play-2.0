import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/playback/mpv/mpv_options.dart';
import 'package:zerk_play/playback/mpv_conf.dart';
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
    expect(o.containsKey('hdr-peak-percentile'), isFalse);
    expect(back.hdrPeakPercentile, 99.995);
    expect(o['hdr-contrast-recovery'], '0.0');
  });

  test('mpv.conf only mode leaves the picture options to the file', () {
    const s = PlayerSettings(mpvConfOnly: true, deinterlace: 'yes', hwdec: 'no');
    final o = buildMpvOptions(settings: s, userConfigDir: 'C:/conf');
    expect(o.containsKey('deinterlace'), isFalse);
    expect(o.containsKey('sigmoid-upscaling'), isFalse);
    expect(o['hwdec'], 'auto-safe');
    expect(o['vo'], 'gpu-next');
  });

  test('mpv.conf only mode without a file plays with the app settings', () {
    const s = PlayerSettings(mpvConfOnly: true, deinterlace: 'yes', hwdec: 'no', videoOutput: 'gpu');
    final o = buildMpvOptions(settings: s);
    expect((o['deinterlace'], o['hwdec'], o['vo']), ('yes', 'no', 'gpu'));
  });

  test('a new mpv.conf starts from the current picture settings', () {
    final s = const PlayerSettings(deinterlacer: 'bwdif', deinterlace: 'yes', deband: true).withQuality(VideoQuality.high);
    final conf = MpvConf.seeded(pictureOptions(s, linux: false));
    final lines = conf.split('\n').where((l) => l.isNotEmpty && !l.startsWith('#')).toList();
    expect(lines.first, 'vo=gpu-next');
    expect(lines, containsAllInOrder(['profile=high-quality', 'cscale=ewa_lanczos', 'scale-antiring=0.6']));
    expect(lines, containsAll(['hwdec=auto-copy-safe', 'deband=yes', 'deinterlace=no', 'vf=@zdeint:lavfi-bwdif=mode=send_field:deint=all']));
    final linux = MpvConf.seeded(pictureOptions(s, linux: true));
    expect(linux.split('\n').any((l) => l.startsWith('vo=')), isFalse);
  });

  test('HDR passthrough off asks for an SDR output unless the target is HDR', () {
    expect(buildMpvOptions(settings: const PlayerSettings())['d3d11-output-csp'], isNull);
    final off = buildMpvOptions(settings: const PlayerSettings(hdrPassthrough: false));
    expect((off['target-colorspace-hint'], off['d3d11-output-csp']), ('no', 'srgb'));
    expect(buildMpvOptions(settings: const PlayerSettings(hdrPassthrough: false, targetTrc: 'pq')).containsKey('d3d11-output-csp'), isFalse);
    expect(buildMpvOptions(settings: const PlayerSettings(hdrPassthrough: false, mpvConfOnly: true))['d3d11-output-csp'], 'srgb');
  });

  test('peak percentile only applies while peak detection runs', () {
    const on = PlayerSettings(hdrPeakPercentile: 99.9);
    expect(buildMpvOptions(settings: on)['hdr-peak-percentile'], '99.9');
    expect(buildMpvOptions(settings: on.copyWith(hdrComputePeak: 'no')).containsKey('hdr-peak-percentile'), isFalse);
    expect(hdrPeakDetection(on.withQuality(VideoQuality.fast)), isFalse);
    expect(hdrPeakDetection(on.withQuality(VideoQuality.fast).copyWith(hdrComputePeak: 'yes')), isTrue);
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

  test('the sharpened EWA filters can be picked for chroma', () {
    for (final f in ['ewa_lanczossharp', 'ewa_lanczos4sharpest']) {
      final s = PlayerSettings.fromJson({'cscale': f});
      expect(s.chromaScaler, f);
      expect(buildMpvOptions(settings: s)['cscale'], f);
      expect(buildMpvOptions(settings: s.copyWith(videoQuality: VideoQuality.high))['cscale'], f);
    }
  });

  test('chroma never inherits a sharpened luma scaler', () {
    expect(buildMpvOptions(settings: const PlayerSettings(videoQuality: VideoQuality.high))['cscale'], 'ewa_lanczos');
    expect(buildMpvOptions(settings: const PlayerSettings(videoQuality: VideoQuality.fast))['cscale'], 'bilinear');
    expect(PlayerSettings.fromJson({'cscale': 'ewa_hanning'}).chromaScaler, 'ewa_lanczos');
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

  test('turning mpv.conf off ignores the file and keeps the app settings', () {
    const s = PlayerSettings(useMpvConf: false, mpvConfOnly: true, deinterlace: 'yes', stereoDownmix: true);
    final o = buildMpvOptions(settings: s, userConfigDir: 'C:/conf');
    expect((o['config'], o['config-dir'], o['load-auto-profiles']), ('no', null, 'no'));
    expect((o['deinterlace'], o['audio-channels']), ('yes', 'stereo'));
    expect(PlayerSettings.fromJson({}).useMpvConf, isTrue);
    expect(PlayerSettings.fromJson(s.toJson()).useMpvConf, isFalse);
  });

  test('mpv.conf only mode leaves the audio options to the file', () {
    const s = PlayerSettings(mpvConfOnly: true, stereoDownmix: true, audioExclusive: true);
    final o = buildMpvOptions(settings: s, userConfigDir: 'C:/conf');
    for (final k in ['audio-spdif', 'audio-exclusive', 'audio-channels', 'af', 'audio-stream-silence']) {
      expect(o.containsKey(k), isFalse, reason: k);
    }
    expect(o['volume'], isNotNull);
    expect(buildMpvOptions(settings: s)['audio-channels'], 'stereo');
  });

  test('the D3D11 deinterlacer keeps direct D3D11 decoding on Windows', () {
    const s = PlayerSettings(deinterlacer: 'd3d11vpp', deinterlace: 'auto', hwdec: 'nvdec');
    final o = pictureOptions(s, linux: false);
    expect((o['hwdec'], o['deinterlace'], o['vf']),
        ('d3d11va', 'no', '@zdeint:d3d11vpp=deint=yes:interlaced-only=yes'));
    expect(pictureOptions(s.copyWith(deinterlace: 'yes'), linux: false)['vf'],
        '@zdeint:d3d11vpp=deint=yes:interlaced-only=no');
    expect(osdDeinterlacer(s, linux: false), 'd3d11vpp');
    expect(osdDeinterlacer(s, linux: false, confOnly: true), isNull);
    final linux = pictureOptions(s, linux: true);
    expect((linux['vf'], linux['deinterlace']), (null, 'auto'));
    expect(osdDeinterlacer(s, linux: true), isNull);
    expect(pictureOptions(s.copyWith(deinterlace: 'no'), linux: false)['hwdec'], 'nvdec-copy');
  });
}
