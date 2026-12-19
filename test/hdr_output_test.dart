import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/host.dart';
import 'package:zerk_play/playback/mpv/mpv_options.dart';
import 'package:zerk_play/playback/player_settings.dart';

void main() {
  group('HDR passthrough', () {
    test('sends the video and its metadata to the display by default', () {
      final o = buildMpvOptions(settings: const PlayerSettings());
      if (Host.isLinux) {
        expect(o.containsKey('target-colorspace-hint-mode'), isFalse);
        return;
      }
      expect(o['target-colorspace-hint'], 'yes');
      expect(o['target-colorspace-hint-mode'], 'source');
      expect(o.containsKey('target-peak'), isFalse);
    });

    test('a display target keeps tone mapping in the player', () {
      for (final p in const [
        PlayerSettings(targetPeak: 1000),
        PlayerSettings(targetTrc: 'pq'),
        PlayerSettings(targetPrim: 'dci-p3'),
      ]) {
        final o = buildMpvOptions(settings: p);
        expect(o.containsKey('target-colorspace-hint-mode'), isFalse);
      }
    });

    test('nothing changes with HDR passthrough off', () {
      final o = buildMpvOptions(settings: const PlayerSettings(hdrPassthrough: false));
      expect(o.containsKey('target-colorspace-hint-mode'), isFalse);
    });
  });

  group('RTX Video', () {
    test('settings survive a save and load and are off for new installs', () {
      expect(const PlayerSettings().rtxSuperResolution, isFalse);
      expect(const PlayerSettings().rtxVideoHdr, isFalse);
      final back = PlayerSettings.fromJson(const PlayerSettings(rtxSuperResolution: true, rtxVideoHdr: true).toJson());
      expect(back.rtxSuperResolution, isTrue);
      expect(back.rtxVideoHdr, isTrue);
    });

    test('upscales to fit the screen and never down', () {
      expect(rtxUpscaleFactor(videoW: 1920, videoH: 1080, screenW: 3440, screenH: 1440), closeTo(1.3333, 0.0001));
      expect(rtxUpscaleFactor(videoW: 1280, videoH: 720, screenW: 3840, screenH: 2160), 3);
      expect(rtxUpscaleFactor(videoW: 3840, videoH: 2160, screenW: 2560, screenH: 1440), 1);
      expect(rtxUpscaleFactor(videoW: 640, videoH: 360, screenW: 7680, screenH: 4320), 4);
      expect(rtxUpscaleFactor(videoW: 0, videoH: 0, screenW: 1920, screenH: 1080), 1);
    });

    test('builds the d3d11vpp filter only when there is work to do', () {
      expect(rtxVideoFilter(scale: 1, trueHdr: false), isNull);
      expect(rtxVideoFilter(scale: 1.005, trueHdr: false), isNull);
      expect(rtxVideoFilter(scale: 1.3333, trueHdr: false), '@zrtx:d3d11vpp=scale=1.3333:scaling-mode=nvidia');
      expect(rtxVideoFilter(scale: 1, trueHdr: true), '@zrtx:d3d11vpp=nvidia-true-hdr=yes');
      expect(rtxVideoFilter(scale: 2, trueHdr: true), '@zrtx:d3d11vpp=scale=2.0000:scaling-mode=nvidia:nvidia-true-hdr=yes');
    });

    test('is left to mpv.conf in mpv.conf-only mode', () {
      const on = PlayerSettings(rtxSuperResolution: true);
      expect(wantsRtxVideo(on, linux: false), isTrue);
      expect(wantsRtxVideo(on, linux: true), isFalse);
      expect(wantsRtxVideo(on.copyWith(useMpvConf: true, mpvConfOnly: true), linux: false), isFalse);
      expect(wantsRtxVideo(const PlayerSettings(), linux: false), isFalse);
    });
  });
}
