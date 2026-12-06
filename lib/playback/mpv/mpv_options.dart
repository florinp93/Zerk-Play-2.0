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
  final downmix = settings.stereoDownmix;
  final spdif = downmix ? '' : settings.mpvSpdif;
  final bitstream = spdif.isNotEmpty;
  final own = !settings.mpvConfOnly || userConfigDir == null;
  final linux = Host.isLinux;
  return {
    if (wid != null) 'wid': '$wid',
    'log-file': ?logFile,
    'osd-fonts-dir': ?osdFontsDir,
    if (userConfigDir != null) ...{'config': 'yes', 'config-dir': userConfigDir} else 'config': 'no',
    'load-scripts': 'no',
    'osc': 'no',
    'ytdl': 'no',
    'load-console': 'no',
    'load-select': 'no',
    'load-positioning': 'no',
    'load-commands': 'no',
    'load-auto-profiles': userConfigDir != null ? 'yes' : 'no',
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
    if (!linux) 'target-colorspace-hint': settings.hdrPassthrough ? 'yes' : 'no',
    if (!linux && !settings.hdrPassthrough && !(own && hdrTargets.contains(settings.targetTrc))) 'd3d11-output-csp': 'srgb',
    'hwdec': 'auto-safe',
    if (own) ...pictureOptions(settings, linux: linux),

    'cache': 'yes',
    'demuxer-max-bytes': '512MiB',
    'demuxer-max-back-bytes': '128MiB',
    'demuxer-readahead-secs': '60',
    'stream-buffer-size': '4MiB',
    'network-timeout': '30',
    'user-agent': 'ZerkPlay/2.0 (${linux ? 'Linux' : 'Windows'}; libmpv)',
    'tls-verify': acceptInvalidCertificates ? 'no' : 'yes',

    'audio-spdif': spdif,
    if (bitstream) ...{'audio-stream-silence': 'yes', 'audio-buffer': '0.5'},
    if (!linux) 'audio-exclusive': settings.audioExclusive ? 'yes' : 'no',
    'audio-channels': downmix ? 'stereo' : 'auto',
    if (downmix) 'af': '@${DialogueDownmix.mpvLabel}:${DialogueDownmix.mpvFilter}',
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

Map<String, String> pictureOptions(PlayerSettings settings, {required bool linux}) {
  final bitstream = !settings.stereoDownmix && settings.mpvSpdif.isNotEmpty;
  final cpuDeinterlace = usesCpuDeinterlacer(settings);
  final hwdec = platformHwdec(settings.hwdec, linux: linux);
  return {
    if (!linux) 'vo': settings.videoOutput,
    'hwdec': cpuDeinterlace ? copyBackHwdec(hwdec) : hwdec,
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
    'deinterlace': cpuDeinterlace ? 'no' : settings.deinterlace,
    if (cpuDeinterlace) 'vf': deinterlaceFilter(settings.deinterlacer, settings.deinterlace),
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

bool hdrPeakDetection(PlayerSettings s) =>
    s.hdrComputePeak == 'yes' || (s.hdrComputePeak == 'auto' && s.videoQuality != VideoQuality.fast);

bool usesCpuDeinterlacer(PlayerSettings s) =>
    s.deinterlace != 'no' && (s.deinterlacer == 'bwdif' || s.deinterlacer == 'yadif');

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

String deinterlaceFilter(String filter, String mode) =>
    '@zdeint:lavfi-$filter=mode=send_field:deint=${mode == 'yes' ? 'all' : 'interlaced'}';
