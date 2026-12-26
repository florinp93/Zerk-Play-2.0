import 'dart:math' as math;

import '../../core/host.dart';
import '../dialogue_downmix.dart';
import '../player_settings.dart';
import '../subtitle_style.dart';

Map<String, String> buildMpvOptions({
  int? wid,
  required PlayerSettings settings,
  bool acceptInvalidCertificates = false,
  String? logFile,
  String? osdFontsDir,
  String? userConfigDir,
}) {
  final confDir = settings.useMpvConf ? userConfigDir : null;
  final own = !settings.mpvConfOnly || confDir == null;
  final linux = Host.isLinux;
  return {
    if (wid != null) 'wid': '$wid',
    'log-file': ?logFile,
    'osd-fonts-dir': ?osdFontsDir,
    if (confDir != null) ...{'config': 'yes', 'config-dir': confDir} else 'config': 'no',
    'load-scripts': 'no',
    'osc': 'no',
    'ytdl': 'no',
    'load-console': 'no',
    'load-select': 'no',
    'load-positioning': 'no',
    'load-commands': 'no',
    'load-auto-profiles': confDir != null ? 'yes' : 'no',
    'load-stats-overlay': 'yes',
    'input-default-bindings': 'no',
    'input-builtin-bindings': 'no',
    'input-vo-keyboard': 'yes',
    'input-gamepad': 'no',
    'input-cursor': 'yes',
    'cursor-autohide': '1500',
    'osd-bar': 'no',
    'osd-on-seek': 'no',
    'osd-level': '1',
    if (!linux) 'force-window': 'yes',
    'msg-level': 'ffmpeg=error',
    'keep-open': 'yes',
    'idle': 'yes',

    'vo': linux ? 'libmpv' : 'gpu-next',
    if (!linux) 'gpu-api': 'd3d11',
    if (!linux && own && settings.gpuAdapter.isNotEmpty) 'd3d11-adapter': settings.gpuAdapter,
    if (!linux) 'target-colorspace-hint': settings.hdrPassthrough ? 'yes' : 'no',
    if (!linux && settings.hdrPassthrough && !(own && customDisplayTarget(settings))) 'target-colorspace-hint-mode': 'source',
    if (!linux && !settings.hdrPassthrough && !(own && hdrTargets.contains(settings.targetTrc))) 'd3d11-output-csp': 'srgb',
    'hwdec': 'auto-safe',
    'hwdec-codecs': 'all',
    if (own) ...pictureOptions(settings, linux: linux),

    'cache': 'yes',
    'demuxer-max-bytes': '512MiB',
    'demuxer-max-back-bytes': '128MiB',
    'demuxer-readahead-secs': '60',
    'stream-buffer-size': '4MiB',
    'network-timeout': '30',
    'user-agent': 'ZerkPlay/2.0 (${linux ? 'Linux' : 'Windows'}; libmpv)',
    'tls-verify': acceptInvalidCertificates ? 'no' : 'yes',

    if (own) ...audioOptions(settings, linux: linux),
    'audio-pitch-correction': 'yes',
    'volume': settings.volume.round().toString(),
    'volume-max': '150',

    'sub-auto': 'no',
    'audio-file-auto': 'no',
    ...SubtitleStyle.mpvOptions(settings),
    'sub-fix-timing': 'yes',
    'blend-subtitles': 'no',
  };
}

const liveOptions = ['cache-pause-initial=yes', 'cache-pause-wait=5'];

Map<String, String> audioOptions(PlayerSettings settings, {required bool linux}) {
  final downmix = settings.stereoDownmix;
  final spdif = downmix ? '' : settings.mpvSpdif;
  return {
    'audio-spdif': spdif,
    if (spdif.isNotEmpty) ...{'audio-stream-silence': 'yes', 'audio-buffer': '0.5'},
    if (!linux) 'audio-exclusive': settings.audioExclusive ? 'yes' : 'no',
    if (settings.audioDevice.isNotEmpty) 'audio-device': settings.audioDevice,
    'audio-channels': downmix ? 'stereo' : 'auto',
    if (downmix) 'af': '@${DialogueDownmix.mpvLabel}:${DialogueDownmix.mpvFilter}',
  };
}

Map<String, String> pictureOptions(PlayerSettings settings, {required bool linux}) {
  final bitstream = !settings.stereoDownmix && settings.mpvSpdif.isNotEmpty;
  final cpuDeinterlace = usesCpuDeinterlacer(settings);
  final gpuDeinterlace = usesD3d11Deinterlacer(settings, linux: linux);
  final hwdec = platformHwdec(settings.hwdec, linux: linux);
  return {
    if (!linux) 'vo': settings.videoOutput,
    'hwdec': cpuDeinterlace ? copyBackHwdec(hwdec) : (gpuDeinterlace ? 'd3d11va' : hwdec),
    'video-sync': !settings.smoothMotion ? 'audio' : (bitstream ? 'display-vdrop' : 'display-resample'),
    'interpolation': settings.smoothMotion ? 'yes' : 'no',
    'tscale': settings.interpolationFilter,
    'interpolation-threshold': '${settings.interpolationThreshold}',
    ...switch (settings.videoQuality) {
      VideoQuality.fast => {'profile': 'fast', 'cscale': 'bilinear'},
      VideoQuality.balanced => {'scale': 'spline36', 'cscale': 'spline36', 'dscale': 'mitchell'},
      VideoQuality.high => {'profile': 'high-quality', 'cscale': 'ewa_lanczos'},
    },
    if (settings.scaler != VideoScaler.auto) 'scale': settings.scaler.mpv,
    if (settings.chromaScaler != 'auto') 'cscale': settings.chromaScaler,
    if (settings.downscaler != 'auto') 'dscale': settings.downscaler,
    'scale-antiring': settings.antiRinging ? '0.6' : '0',
    'sigmoid-upscaling': settings.sigmoidUpscaling ? 'yes' : 'no',
    'deinterlace': cpuDeinterlace || gpuDeinterlace ? 'no' : settings.deinterlace,
    if (cpuDeinterlace || gpuDeinterlace) 'vf': deinterlaceFilter(settings.deinterlacer, settings.deinterlace),
    'deband': settings.deband ? 'yes' : 'no',
    'tone-mapping': settings.toneMapping,
    if (settings.hdrComputePeak != 'auto') 'hdr-compute-peak': settings.hdrComputePeak,
    if (settings.hdrPeakPercentile > 0 && hdrPeakDetection(settings)) 'hdr-peak-percentile': '${settings.hdrPeakPercentile}',
    if (settings.hdrContrastRecovery >= 0) 'hdr-contrast-recovery': '${settings.hdrContrastRecovery}',
    if (settings.targetPrim != 'auto') 'target-prim': settings.targetPrim,
    if (settings.targetTrc != 'auto') 'target-trc': settings.targetTrc,
    if (settings.targetPeak > 0) 'target-peak': '${settings.targetPeak}',
  };
}

const hdrTargets = {'pq', 'hlg'};

bool customDisplayTarget(PlayerSettings s) => s.targetPeak > 0 || s.targetTrc != 'auto' || s.targetPrim != 'auto';

bool wantsRtxVideo(PlayerSettings s, {required bool linux}) =>
    !linux && !s.confOnly && (s.rtxSuperResolution || s.rtxVideoHdr);

String? rtxVideoFilter({required double scale, required bool trueHdr}) {
  final upscale = scale > 1.01;
  if (!upscale && !trueHdr) return null;
  final opts = [
    if (upscale) ...['scale=${scale.toStringAsFixed(4)}', 'scaling-mode=nvidia'],
    if (trueHdr) 'nvidia-true-hdr=yes',
  ];
  return '@zrtx:d3d11vpp=${opts.join(':')}';
}

double rtxUpscaleFactor({required int videoW, required int videoH, required int screenW, required int screenH}) {
  if (videoW <= 0 || videoH <= 0 || screenW <= 0 || screenH <= 0) return 1;
  final fit = math.min(screenW / videoW, screenH / videoH);
  return fit.clamp(1.0, 4.0);
}

bool hdrPeakDetection(PlayerSettings s) =>
    s.hdrComputePeak == 'yes' || (s.hdrComputePeak == 'auto' && s.videoQuality != VideoQuality.fast);

bool usesCpuDeinterlacer(PlayerSettings s) =>
    s.deinterlace != 'no' && (s.deinterlacer == 'bwdif' || s.deinterlacer == 'yadif');

bool usesD3d11Deinterlacer(PlayerSettings s, {required bool linux}) =>
    !linux && s.deinterlace != 'no' && s.deinterlacer == 'd3d11vpp';

String? osdDeinterlacer(PlayerSettings s, {required bool linux, bool confOnly = false}) {
  if (confOnly) return null;
  if (usesCpuDeinterlacer(s)) return s.deinterlacer;
  return usesD3d11Deinterlacer(s, linux: linux) ? 'd3d11vpp' : null;
}

String platformHwdec(String hwdec, {required bool linux}) => switch (hwdec) {
      _ when linux && hwdec.startsWith('d3d11') => 'auto-safe',
      'nvdec' when !linux => 'nvdec-copy',
      _ => hwdec,
    };

String copyBackHwdec(String hwdec) => switch (hwdec) {
      'no' => hwdec,
      'auto' => 'auto-copy',
      'auto-safe' => 'auto-copy-safe',
      _ when hwdec.contains('copy') => hwdec,
      _ => '$hwdec-copy',
    };

String deinterlaceFilter(String filter, String mode) => filter == 'd3d11vpp'
    ? '@zdeint:d3d11vpp=deint=yes:interlaced-only=${mode == 'yes' ? 'no' : 'yes'}'
    : '@zdeint:lavfi-$filter=mode=send_field:deint=${mode == 'yes' ? 'all' : 'interlaced'}';
