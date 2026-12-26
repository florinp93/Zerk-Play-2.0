import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/host.dart';
import 'subtitle_style.dart';
import 'transcode_quality.dart';

enum SkipMode { off, button, auto }

enum AutoCropMode { off, start, continuous }

enum TrickplayMode { off, single, filmstrip }

enum SubtitleMode {
  off,

  smart,

  forced,

  always,
}

enum PassthroughCodec { ac3, eac3, dts, dtshd, truehd }

enum VideoQuality {
  fast,

  balanced,

  high,
}

enum VideoScaler {
  auto(''),
  lanczos('lanczos'),
  ewaLanczos('ewa_lanczos'),
  ewaLanczosSharp('ewa_lanczossharp'),
  ewaLanczos4Sharpest('ewa_lanczos4sharpest');

  const VideoScaler(this.mpv);

  final String mpv;
}

final class PlayerSettings {
  const PlayerSettings({
    this.preferredAudioLanguage = '',
    this.preferredSubtitleLanguage = '',
    this.subtitleMode = SubtitleMode.smart,
    this.maxStreamingBitrate = 0,
    this.transcodeBitrate = 0,
    this.passthrough = const {},
    this.audioExclusive = false,
    this.audioDevice = '',
    this.stereoDownmix = false,
    this.hdrPassthrough = true,
    this.autoHdr = true,
    this.matchRefreshRate = false,
    this.smoothMotion = false,
    this.interpolationFilter = 'oversample',
    this.interpolationThreshold = 0.01,
    this.beamSimulator = false,
    this.beamGain = 0.7,
    this.beamReverse = false,
    this.subtitleScale = 1.0,
    this.subtitleBottomMargin = 40,
    this.overrideAssStyles = false,
    this.subtitleBackground = false,
    this.subtitleBackgroundOpacity = 0.6,
    this.subtitleColor = SubtitleStyle.white,
    this.subtitleBold = false,
    this.volume = 100,
    this.skipIntro = SkipMode.button,
    this.skipCredits = SkipMode.button,
    this.autoPlayNextEpisode = true,
    this.showTimeRemaining = false,
    this.seekForwardSeconds = 10,
    this.seekBackSeconds = 10,
    this.keepRefreshRate = false,
    this.keepHdr = false,
    this.hwdec = 'auto-safe',
    this.gpuAdapter = '',
    this.videoQuality = VideoQuality.balanced,
    this.scaler = VideoScaler.auto,
    this.antiRinging = false,
    this.chromaScaler = 'auto',
    this.downscaler = 'auto',
    this.sigmoidUpscaling = true,
    this.deinterlace = 'auto',
    this.deinterlacer = 'auto',
    this.toneMapping = 'auto',
    this.hdrComputePeak = 'auto',
    this.hdrPeakPercentile = 0,
    this.hdrContrastRecovery = -1,
    this.deband = false,
    this.rtxSuperResolution = false,
    this.rtxVideoHdr = false,
    this.videoOutput = 'gpu-next',
    this.detailedLog = true,
    this.scopeScreen = 0,
    this.autoCropMode = AutoCropMode.off,
    this.trickplayMode = TrickplayMode.single,
    this.trickplaySize = 17,
    this.trickplayDistance = 10,
    this.trickplayFollow = true,
    this.trickplayPause = false,
    this.defaultAspect = 'auto',
    this.anamorphic = 1.0,
    this.targetPrim = 'auto',
    this.targetTrc = 'auto',
    this.targetPeak = 0,
    this.webhookUrl = '',
    this.mpvConfOnly = false,
    this.useMpvConf = true,
  });

  final String preferredAudioLanguage;
  final String preferredSubtitleLanguage;
  final SubtitleMode subtitleMode;

  final int maxStreamingBitrate;
  final int transcodeBitrate;
  final Set<PassthroughCodec> passthrough;

  final bool audioExclusive;
  final String audioDevice;

  final bool stereoDownmix;

  final bool hdrPassthrough;

  final bool autoHdr;

  final bool matchRefreshRate;

  final bool smoothMotion;
  final String interpolationFilter;
  final double interpolationThreshold;

  final bool beamSimulator;
  final double beamGain;
  final bool beamReverse;
  final double subtitleScale;
  final int subtitleBottomMargin;

  final bool overrideAssStyles;

  final bool subtitleBackground;

  final double subtitleBackgroundOpacity;
  final int subtitleColor;
  final bool subtitleBold;
  final double volume;
  final SkipMode skipIntro;
  final SkipMode skipCredits;
  final bool autoPlayNextEpisode;
  final bool showTimeRemaining;
  final int seekForwardSeconds;
  final int seekBackSeconds;

  final bool keepRefreshRate;

  final bool keepHdr;

  final String hwdec;
  final String gpuAdapter;
  final VideoQuality videoQuality;

  final VideoScaler scaler;
  final bool antiRinging;

  final String chromaScaler;
  final String downscaler;
  final bool sigmoidUpscaling;

  final String deinterlace;

  final String deinterlacer;

  final String toneMapping;
  final String hdrComputePeak;
  final double hdrPeakPercentile;
  final double hdrContrastRecovery;
  final bool deband;
  final bool rtxSuperResolution;
  final bool rtxVideoHdr;

  final String videoOutput;

  final bool detailedLog;

  final double scopeScreen;

  final AutoCropMode autoCropMode;

  bool get autoCrop => autoCropMode != AutoCropMode.off;

  final TrickplayMode trickplayMode;

  final int trickplaySize;

  final int trickplayDistance;

  final bool trickplayFollow;

  final bool trickplayPause;

  final String defaultAspect;

  final double anamorphic;

  final String targetPrim;
  final String targetTrc;
  final int targetPeak;

  final String webhookUrl;

  final bool mpvConfOnly;

  final bool useMpvConf;

  bool get confOnly => useMpvConf && mpvConfOnly;

  String get mpvSpdif => [
        if (passthrough.contains(PassthroughCodec.ac3)) 'ac3',
        if (passthrough.contains(PassthroughCodec.eac3)) 'eac3',
        if (passthrough.contains(PassthroughCodec.dts)) 'dts',
        if (passthrough.contains(PassthroughCodec.dtshd)) 'dts-hd',
        if (passthrough.contains(PassthroughCodec.truehd)) 'truehd',
      ].join(',');

  PlayerSettings copyWith({
    String? preferredAudioLanguage,
    String? preferredSubtitleLanguage,
    SubtitleMode? subtitleMode,
    int? maxStreamingBitrate,
    int? transcodeBitrate,
    Set<PassthroughCodec>? passthrough,
    bool? audioExclusive,
    String? audioDevice,
    bool? stereoDownmix,
    bool? hdrPassthrough,
    bool? autoHdr,
    bool? matchRefreshRate,
    bool? smoothMotion,
    String? interpolationFilter,
    double? interpolationThreshold,
    bool? beamSimulator,
    double? beamGain,
    bool? beamReverse,
    double? subtitleScale,
    int? subtitleBottomMargin,
    bool? overrideAssStyles,
    bool? subtitleBackground,
    double? subtitleBackgroundOpacity,
    int? subtitleColor,
    bool? subtitleBold,
    double? volume,
    SkipMode? skipIntro,
    SkipMode? skipCredits,
    bool? autoPlayNextEpisode,
    bool? showTimeRemaining,
    int? seekForwardSeconds,
    int? seekBackSeconds,
    bool? keepRefreshRate,
    bool? keepHdr,
    String? hwdec,
    String? gpuAdapter,
    VideoQuality? videoQuality,
    VideoScaler? scaler,
    bool? antiRinging,
    String? chromaScaler,
    String? downscaler,
    bool? sigmoidUpscaling,
    String? deinterlace,
    String? deinterlacer,
    String? toneMapping,
    String? hdrComputePeak,
    double? hdrPeakPercentile,
    double? hdrContrastRecovery,
    bool? deband,
    bool? rtxSuperResolution,
    bool? rtxVideoHdr,
    String? videoOutput,
    bool? detailedLog,
    double? scopeScreen,
    AutoCropMode? autoCropMode,
    TrickplayMode? trickplayMode,
    int? trickplaySize,
    int? trickplayDistance,
    bool? trickplayFollow,
    bool? trickplayPause,
    String? defaultAspect,
    double? anamorphic,
    String? targetPrim,
    String? targetTrc,
    int? targetPeak,
    String? webhookUrl,
    bool? mpvConfOnly,
    bool? useMpvConf,
  }) {
    return PlayerSettings(
      preferredAudioLanguage: preferredAudioLanguage ?? this.preferredAudioLanguage,
      preferredSubtitleLanguage: preferredSubtitleLanguage ?? this.preferredSubtitleLanguage,
      subtitleMode: subtitleMode ?? this.subtitleMode,
      maxStreamingBitrate: maxStreamingBitrate ?? this.maxStreamingBitrate,
      transcodeBitrate: transcodeBitrate ?? this.transcodeBitrate,
      passthrough: passthrough ?? this.passthrough,
      audioExclusive: audioExclusive ?? this.audioExclusive,
      audioDevice: audioDevice ?? this.audioDevice,
      stereoDownmix: stereoDownmix ?? this.stereoDownmix,
      hdrPassthrough: hdrPassthrough ?? this.hdrPassthrough,
      autoHdr: autoHdr ?? this.autoHdr,
      matchRefreshRate: matchRefreshRate ?? this.matchRefreshRate,
      smoothMotion: smoothMotion ?? this.smoothMotion,
      interpolationFilter: interpolationFilter ?? this.interpolationFilter,
      interpolationThreshold: interpolationThreshold ?? this.interpolationThreshold,
      beamSimulator: beamSimulator ?? this.beamSimulator,
      beamGain: beamGain ?? this.beamGain,
      beamReverse: beamReverse ?? this.beamReverse,
      subtitleScale: subtitleScale ?? this.subtitleScale,
      subtitleBottomMargin: subtitleBottomMargin ?? this.subtitleBottomMargin,
      overrideAssStyles: overrideAssStyles ?? this.overrideAssStyles,
      subtitleBackground: subtitleBackground ?? this.subtitleBackground,
      subtitleBackgroundOpacity: subtitleBackgroundOpacity ?? this.subtitleBackgroundOpacity,
      subtitleColor: subtitleColor ?? this.subtitleColor,
      subtitleBold: subtitleBold ?? this.subtitleBold,
      volume: volume ?? this.volume,
      skipIntro: skipIntro ?? this.skipIntro,
      skipCredits: skipCredits ?? this.skipCredits,
      autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
      showTimeRemaining: showTimeRemaining ?? this.showTimeRemaining,
      seekForwardSeconds: seekForwardSeconds ?? this.seekForwardSeconds,
      seekBackSeconds: seekBackSeconds ?? this.seekBackSeconds,
      keepRefreshRate: keepRefreshRate ?? this.keepRefreshRate,
      keepHdr: keepHdr ?? this.keepHdr,
      hwdec: hwdec ?? this.hwdec,
      gpuAdapter: gpuAdapter ?? this.gpuAdapter,
      videoQuality: videoQuality ?? this.videoQuality,
      scaler: scaler ?? this.scaler,
      antiRinging: antiRinging ?? this.antiRinging,
      chromaScaler: chromaScaler ?? this.chromaScaler,
      downscaler: downscaler ?? this.downscaler,
      sigmoidUpscaling: sigmoidUpscaling ?? this.sigmoidUpscaling,
      deinterlace: deinterlace ?? this.deinterlace,
      deinterlacer: deinterlacer ?? this.deinterlacer,
      toneMapping: toneMapping ?? this.toneMapping,
      hdrComputePeak: hdrComputePeak ?? this.hdrComputePeak,
      hdrPeakPercentile: hdrPeakPercentile ?? this.hdrPeakPercentile,
      hdrContrastRecovery: hdrContrastRecovery ?? this.hdrContrastRecovery,
      deband: deband ?? this.deband,
      rtxSuperResolution: rtxSuperResolution ?? this.rtxSuperResolution,
      rtxVideoHdr: rtxVideoHdr ?? this.rtxVideoHdr,
      videoOutput: videoOutput ?? this.videoOutput,
      detailedLog: detailedLog ?? this.detailedLog,
      scopeScreen: scopeScreen ?? this.scopeScreen,
      autoCropMode: autoCropMode ?? this.autoCropMode,
      trickplayMode: trickplayMode ?? this.trickplayMode,
      trickplaySize: trickplaySize ?? this.trickplaySize,
      trickplayDistance: trickplayDistance ?? this.trickplayDistance,
      trickplayFollow: trickplayFollow ?? this.trickplayFollow,
      trickplayPause: trickplayPause ?? this.trickplayPause,
      defaultAspect: defaultAspect ?? this.defaultAspect,
      anamorphic: anamorphic ?? this.anamorphic,
      targetPrim: targetPrim ?? this.targetPrim,
      targetTrc: targetTrc ?? this.targetTrc,
      targetPeak: targetPeak ?? this.targetPeak,
      webhookUrl: webhookUrl ?? this.webhookUrl,
      mpvConfOnly: mpvConfOnly ?? this.mpvConfOnly,
      useMpvConf: useMpvConf ?? this.useMpvConf,
    );
  }

  Map<String, Object?> toJson() => {
        'audioLang': preferredAudioLanguage,
        'subLang': preferredSubtitleLanguage,
        'subMode': subtitleMode.name,
        'maxBitrate': maxStreamingBitrate,
        'transcodeBitrate': transcodeBitrate,
        'passthrough': passthrough.map((c) => c.name).toList(),
        'exclusive': audioExclusive,
        'audioDevice': audioDevice,
        'stereo': stereoDownmix,
        'hdr': hdrPassthrough,
        'autoHdr': autoHdr,
        'matchHz': matchRefreshRate,
        'smooth': smoothMotion,
        'tscale': interpolationFilter,
        'interpThreshold': interpolationThreshold,
        'beam': beamSimulator,
        'beamGain': beamGain,
        'beamReverse': beamReverse,
        'subScale': subtitleScale,
        'subMargin': subtitleBottomMargin,
        'assOverride': overrideAssStyles,
        'subBg': subtitleBackground,
        'subBgOpacity': subtitleBackgroundOpacity,
        'subColor': subtitleColor,
        'subBold': subtitleBold,
        'volume': volume,
        'skipIntro': skipIntro.name,
        'skipCredits': skipCredits.name,
        'autoNext': autoPlayNextEpisode,
        'timeLeft': showTimeRemaining,
        'seekForward': seekForwardSeconds,
        'seekBack': seekBackSeconds,
        'keepHz': keepRefreshRate,
        'keepHdr': keepHdr,
        'hwdec': hwdec,
        'gpuAdapter': gpuAdapter,
        'quality': videoQuality.name,
        'scaler': scaler.name,
        'antiRinging': antiRinging,
        'cscale': chromaScaler,
        'dscale': downscaler,
        'sigmoid': sigmoidUpscaling,
        'deinterlace': deinterlace,
        'deinterlacer': deinterlacer,
        'toneMapping': toneMapping,
        'hdrPeak': hdrComputePeak,
        'hdrPercentile': hdrPeakPercentile,
        'hdrContrast': hdrContrastRecovery,
        'deband': deband,
        'rtxVsr': rtxSuperResolution,
        'rtxHdr': rtxVideoHdr,
        'vo': videoOutput,
        'detailedLog': detailedLog,
        'scope': scopeScreen,
        'autoCropMode': autoCropMode.name,
        'tpMode': trickplayMode.name,
        'tpSize': trickplaySize,
        'tpDistance': trickplayDistance,
        'tpFollow': trickplayFollow,
        'tpPause': trickplayPause,
        'aspect': defaultAspect,
        'anamorphic': anamorphic,
        'targetPrim': targetPrim,
        'targetTrc': targetTrc,
        'targetPeak': targetPeak,
        'webhook': webhookUrl,
        'mpvConfOnly': mpvConfOnly,
        'useMpvConf': useMpvConf,
      };

  factory PlayerSettings.fromJson(Map<String, dynamic> j) {
    const d = PlayerSettings();
    T pick<T>(String key, T fallback) {
      final v = j[key];
      if (v is T) return v;
      if (T == double && v is num) return v.toDouble() as T;
      if (T == int && v is num) return v.toInt() as T;
      return fallback;
    }

    final rawPass = j['passthrough'];
    return PlayerSettings(
      preferredAudioLanguage: pick('audioLang', d.preferredAudioLanguage),
      preferredSubtitleLanguage: pick('subLang', d.preferredSubtitleLanguage),
      subtitleMode: SubtitleMode.values.asNameMap()[j['subMode']] ?? d.subtitleMode,
      maxStreamingBitrate: pick('maxBitrate', d.maxStreamingBitrate),
      transcodeBitrate: normalizeTranscodeBitrate(pick('transcodeBitrate', d.transcodeBitrate)),
      passthrough: rawPass is List
          ? {for (final n in rawPass) ?PassthroughCodec.values.asNameMap()[n]}
          : d.passthrough,
      audioExclusive: pick('exclusive', d.audioExclusive),
      audioDevice: pick('audioDevice', d.audioDevice),
      stereoDownmix: pick('stereo', d.stereoDownmix),
      hdrPassthrough: pick('hdr', d.hdrPassthrough),
      autoHdr: pick('autoHdr', d.autoHdr),
      matchRefreshRate: pick('matchHz', d.matchRefreshRate),
      smoothMotion: pick('smooth', d.smoothMotion),
      interpolationFilter: pick('tscale', d.interpolationFilter),
      interpolationThreshold: pick('interpThreshold', d.interpolationThreshold),
      beamSimulator: pick('beam', d.beamSimulator),
      beamGain: pick('beamGain', d.beamGain).clamp(0.1, 1.0),
      beamReverse: pick('beamReverse', d.beamReverse),
      subtitleScale: pick('subScale', d.subtitleScale).clamp(SubtitleStyle.minScale, SubtitleStyle.maxScale),
      subtitleBottomMargin: pick('subMargin', d.subtitleBottomMargin),
      overrideAssStyles: pick('assOverride', d.overrideAssStyles),
      subtitleBackground: pick('subBg', d.subtitleBackground),
      subtitleBackgroundOpacity: pick('subBgOpacity', d.subtitleBackgroundOpacity).clamp(0.0, 1.0),
      subtitleColor: pick('subColor', d.subtitleColor) | 0xFF000000,
      subtitleBold: pick('subBold', d.subtitleBold),
      volume: pick('volume', d.volume),
      skipIntro: SkipMode.values.asNameMap()[j['skipIntro']] ??
          (j['autoSkipIntro'] == true ? SkipMode.auto : d.skipIntro),
      skipCredits: SkipMode.values.asNameMap()[j['skipCredits']] ?? d.skipCredits,
      autoPlayNextEpisode: pick('autoNext', d.autoPlayNextEpisode),
      showTimeRemaining: pick('timeLeft', Host.isDesktop),
      seekForwardSeconds: pick('seekForward', pick('seekStep', d.seekForwardSeconds)),
      seekBackSeconds: pick('seekBack', pick('seekStep', d.seekBackSeconds)),
      keepRefreshRate: pick('keepHz', d.keepRefreshRate),
      keepHdr: pick('keepHdr', d.keepHdr),
      hwdec: pick('hwdec', d.hwdec),
      gpuAdapter: pick('gpuAdapter', d.gpuAdapter),
      videoQuality: VideoQuality.values.asNameMap()[j['quality']] ?? d.videoQuality,
      scaler: VideoScaler.values.asNameMap()[j['scaler']] ?? d.scaler,
      antiRinging: pick('antiRinging', d.antiRinging),
      chromaScaler: chromaScalers.contains(j['cscale'])
          ? j['cscale'] as String
          : (j['cscale'] is String && (j['cscale'] as String).startsWith('ewa_') ? 'ewa_lanczos' : d.chromaScaler),
      downscaler: pick('dscale', d.downscaler),
      sigmoidUpscaling: pick('sigmoid', d.sigmoidUpscaling),
      deinterlace: pick('deinterlace', d.deinterlace),
      deinterlacer: pick('deinterlacer', d.deinterlacer),
      toneMapping: pick('toneMapping', d.toneMapping),
      hdrComputePeak: pick('hdrPeak', d.hdrComputePeak),
      hdrPeakPercentile: pick('hdrPercentile', d.hdrPeakPercentile),
      hdrContrastRecovery: pick('hdrContrast', d.hdrContrastRecovery),
      deband: pick('deband', d.deband),
      rtxSuperResolution: pick('rtxVsr', d.rtxSuperResolution),
      rtxVideoHdr: pick('rtxHdr', d.rtxVideoHdr),
      videoOutput: pick('vo', d.videoOutput),
      detailedLog: pick('detailedLog', d.detailedLog),
      scopeScreen: pick('scope', d.scopeScreen),
      autoCropMode: AutoCropMode.values.asNameMap()[j['autoCropMode']] ??
          (j['autoCrop'] == true ? AutoCropMode.continuous : d.autoCropMode),
      trickplayMode: TrickplayMode.values.asNameMap()[j['tpMode']] ?? d.trickplayMode,
      trickplaySize: pick('tpSize', d.trickplaySize).clamp(10, 90),
      trickplayDistance: pick('tpDistance', d.trickplayDistance).clamp(10, 90),
      trickplayFollow: pick('tpFollow', d.trickplayFollow),
      trickplayPause: pick('tpPause', d.trickplayPause),
      defaultAspect: pick('aspect', d.defaultAspect),
      anamorphic: pick('anamorphic', d.anamorphic),
      targetPrim: pick('targetPrim', d.targetPrim),
      targetTrc: pick('targetTrc', d.targetTrc),
      targetPeak: pick('targetPeak', d.targetPeak),
      webhookUrl: pick('webhook', d.webhookUrl),
      mpvConfOnly: pick('mpvConfOnly', d.mpvConfOnly),
      useMpvConf: pick('useMpvConf', d.useMpvConf),
    );
  }

  static const chromaScalers = [
    'auto', 'bilinear', 'mitchell', 'catmull_rom', 'spline36', 'lanczos', 'ewa_lanczos', 'ewa_lanczossharp',
    'ewa_lanczos4sharpest',
  ];

  PlayerSettings withQuality(VideoQuality quality) => copyWith(
        videoQuality: quality,
        scaler: VideoScaler.auto,
        chromaScaler: 'auto',
        downscaler: 'auto',
        antiRinging: quality == VideoQuality.high,
        sigmoidUpscaling: quality != VideoQuality.fast,
      );

  static const _key = 'player.settings.v2';

  static final screen = ValueNotifier((scope: 0.0, anamorphic: 1.0));

  void _publishScreen() => screen.value = (scope: scopeScreen, anamorphic: anamorphic);

  static Map<String, Object?> serverDefaults = const {};

  static const _serverKeys = {
    'audioLanguage': 'audioLang',
    'subtitleLanguage': 'subLang',
    'subtitleMode': 'subMode',
    'maxBitrate': 'maxBitrate',
  };

  static const _appliedKey = 'player.serverDefaults';

  static Map<String, dynamic> withServerDefaults(
      Map<String, dynamic> stored, Map<String, Object?> wanted, Map<String, dynamic> applied) {
    final builtIn = const PlayerSettings().toJson();
    final out = {...stored};
    for (final MapEntry(key: hubKey, value: key) in _serverKeys.entries) {
      final want = wanted[hubKey];
      final usable = (want is String && want.isNotEmpty) || (want is num && want > 0);
      final current = stored[key] ?? builtIn[key];
      final following = current == (applied.containsKey(key) ? applied[key] : builtIn[key]);
      if (!following) {
        applied.remove(key);
        continue;
      }
      if (usable) {
        out[key] = want;
        applied[key] = want;
      } else if (applied.containsKey(key)) {
        out[key] = builtIn[key];
        applied.remove(key);
      }
    }
    return out;
  }

  static Future<PlayerSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    var settings = const PlayerSettings().copyWith(showTimeRemaining: Host.isDesktop);
    Map<String, dynamic>? stored;
    if (raw != null) {
      try {
        stored = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {}
    }
    final appliedRaw = prefs.getString(_appliedKey);
    if (serverDefaults.isNotEmpty || appliedRaw != null) {
      Map<String, dynamic> applied;
      try {
        applied = appliedRaw == null ? {} : Map<String, dynamic>.from(jsonDecode(appliedRaw) as Map);
      } catch (_) {
        applied = {};
      }
      stored = withServerDefaults(stored ?? {'timeLeft': Host.isDesktop}, serverDefaults, applied);
      if (applied.isEmpty) {
        await prefs.remove(_appliedKey);
      } else {
        await prefs.setString(_appliedKey, jsonEncode(applied));
      }
    }
    if (stored != null) {
      try {
        settings = PlayerSettings.fromJson(stored);
      } catch (_) {}
    }
    settings._publishScreen();
    return settings;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(toJson()));
    _publishScreen();
  }
}
