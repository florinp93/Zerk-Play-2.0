import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/phone_bleed.dart';
import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../app/hub_link.dart';
import '../../app/promo.dart';
import '../../app/release.dart';
import '../../app/server_profiles.dart';
import '../../core/host.dart';
import '../../core/log/app_log.dart';
import '../../core/log/log_upload.dart';
import '../../core/log/perf_bench.dart';
import '../../core/windows/native_window.dart';
import '../../data/catalog_api.dart' show CollectionsSource;
import '../../data/xtream/live_catalog.dart';
import '../../data/xtream/xtream.dart';
import '../../data/metadata_localizer.dart';
import '../../l10n/l10n.dart';
import '../../playback/language.dart';
import '../../playback/mpv/mpv_options.dart';
import '../../playback/mpv_conf.dart';
import '../../playback/player_settings.dart';
import '../../playback/subtitle_style.dart';
import '../../playback/trailer/trailer_player.dart';
import '../../playback/transcode_quality.dart';
import '../../services/updater/updater.dart';
import '../core/navigation.dart';
import 'menu_items_page.dart';
import '../core/tv_home.dart';
import '../core/ui_sounds.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../shell/shell.dart';
import '../theme/tokens.dart';
import '../widgets/audio_device_row.dart';
import '../widgets/common.dart';
import '../widgets/display_setting_rows.dart';
import '../widgets/exit_app.dart';
import '../widgets/guide_timeline.dart';
import '../widgets/media_row.dart';
import '../widgets/phone_remote_panel.dart';
import '../widgets/remote_setup_panel.dart';
import '../widgets/setting_rows.dart';
import '../widgets/side_panel.dart';
import '../widgets/subtitle_preview.dart';
import '../widgets/update_dialog.dart';
import '../widgets/value_slider.dart';
import 'home_collections_page.dart';
import 'home_rows_page.dart';
import 'libraries_page.dart';
import 'promo_page.dart';

enum _Section {
  playback(Icons.play_circle_outline_rounded),
  picture(Icons.hd_outlined),
  audio(Icons.graphic_eq_rounded),
  subtitles(Icons.subtitles_outlined),
  languages(Icons.translate_rounded),
  interface(Icons.tune_rounded),
  content(Icons.movie_filter_outlined),
  services(Icons.hub_outlined),
  liveTv(Icons.sports_soccer_rounded),
  account(Icons.person_outline_rounded),
  diagnostics(Icons.bug_report_outlined);

  const _Section(this.icon);

  final IconData icon;

  bool get shown => true;

  String label(L10n l10n) => switch (this) {
        playback => l10n.sectionPlayback,
        picture => l10n.settingsGroupPicture,
        audio => l10n.audio,
        subtitles => l10n.subtitles,
        languages => l10n.sectionLanguagesOnly,
        interface => l10n.sectionInterface,
        content => l10n.sectionContent,
        services => l10n.sectionServices,
        liveTv => l10n.sectionLiveTv,
        account => l10n.sectionAccount,
        diagnostics => l10n.sectionDiagnostics,
      };
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  _Section _section = _Section.playback;
  PlayerSettings? _player;
  DisplayHdrStatus? _display;
  List<String> _gpus = const [];

  @override
  void initState() {
    super.initState();
    PlayerSettings.load().then((p) => mounted ? setState(() => _player = p) : null);
    if (Host.isWindows) {
      NativeWindow.hdrStatus().then((d) => mounted ? setState(() => _display = d) : null);
      NativeWindow.gpus().then((g) => mounted ? setState(() => _gpus = g) : null);
    }
  }

  Future<void> _savePlayer(PlayerSettings next) async {
    setState(() => _player = next);
    await next.save();
  }

  Future<void> _pickCustomColor(PlayerSettings p) async {
    final l10n = context.l10n;
    final input = await showTextInputDialog(
      context,
      title: l10n.colorCustom,
      initial: SubtitleStyle.formatHex(p.subtitleColor),
      hint: l10n.colorCustomHint,
      validate: (v) => SubtitleStyle.parseHex(v) == null ? l10n.colorCustomInvalid : null,
    );
    final color = input == null ? null : SubtitleStyle.parseHex(input);
    if (color != null) await _savePlayer(p.copyWith(subtitleColor: color));
  }

  bool _sendingLogs = false;

  Future<void> _runPerfTest(BuildContext context) async {
    if (PerfBench.running) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final janus = AppServicesScope.read(context).janus;
    final l10n = context.l10n;
    showToast(context, l10n.perfTestStarting, duration: const Duration(seconds: 4));
    await Future<void>.delayed(const Duration(seconds: 4));
    Shell.goHome();
    await PerfBench.run(() => navigator.mounted ? navigator : null, settleMs: 3000, janus: janus);
    final overlay = navigator.overlay?.context;
    if (overlay != null && overlay.mounted) {
      UiSounds.play(UiSound.select);
      showToast(overlay, l10n.perfTestDone, duration: const Duration(seconds: 6));
    }
  }

  Future<void> _sendLogs(BuildContext context) async {
    if (_sendingLogs) return;
    _sendingLogs = true;
    final l10n = context.l10n;
    showToast(context, l10n.sendLogsSending);
    try {
      final id = await LogUpload.send();
      if (!context.mounted) return;
      UiSounds.play(UiSound.select);
      await showAppDialog<void>(context: context, builder: (_) => _LogsSentDialog(id: id));
    } catch (e) {
      UiSounds.play(UiSound.error);
      if (context.mounted) showToast(context, l10n.sendLogsFailed('$e'), duration: const Duration(seconds: 5));
    } finally {
      _sendingLogs = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (Phone.on) return _phone(context);
    return Padding(
      padding: EdgeInsets.only(left: contentLeft, top: Phone.top(90), right: Phone.right()),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 420,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.l10n.settings, style: Zt.headline),
            const SizedBox(height: 30),
            Expanded(
              child: FocusZone(
                debugLabel: 'settings-sections',
                child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
                  for (final s in _Section.values.where((s) => s.shown))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: TvFocusable(
                        selectSound: null,
                        onFocusChange: (f) => f ? setState(() => _section = s) : null,
                        onSelect: () => ZoneNavigator.move(TraversalDirection.right),
                        builder: (context, focused) => AnimatedContainer(
                          duration: Zm.fast,
                          height: 62,
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          decoration: BoxDecoration(
                            color: focused ? Colors.white : (s == _section ? Colors.white.withValues(alpha: 0.10) : Colors.transparent),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(children: [
                            Icon(s.icon, color: focused ? Zc.background : Zc.textMuted, size: 28),
                            const SizedBox(width: 18),
                            Flexible(
                              child: Text(s.label(context.l10n),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Zt.label.copyWith(fontSize: 22, color: focused ? Zc.background : Zc.text)),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 70),
        Expanded(child: _pane()),
      ]),
    );
  }

  Widget _pane() => AnimatedSwitcher(
        duration: Zm.normal,
        transitionBuilder: (child, animation) => ExcludeFocus(
          excluding: child.key != ValueKey(_section),
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: KeyedSubtree(
          key: ValueKey(_section),
          child: FocusZone(
            debugLabel: 'settings-${_section.name}',
            child: ListView(
              padding: EdgeInsets.only(top: Phone.on ? 8 : 100, bottom: Phone.on ? 48 : 120),
              children: _player == null ? const [] : _items(_section, _player!),
            ),
          ),
        ),
      );

  Widget _phone(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.only(left: contentLeft, top: Zs.pageTop, bottom: 20),
          child: Text(context.l10n.settings, style: Zt.headline),
        ),
        SizedBox(
          height: 60,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: contentLeft),
            children: [
              for (final s in _Section.values.where((s) => s.shown))
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: TvFocusable(
                    onSelect: () => setState(() => _section = s),
                    builder: (context, focused) {
                      final lit = focused || s == _section;
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        decoration: BoxDecoration(
                          color: lit ? Colors.white : Zc.surfaceHigh,
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: Row(children: [
                          Icon(s.icon, color: lit ? Zc.background : Zc.textMuted, size: 26),
                          const SizedBox(width: 10),
                          Text(s.label(context.l10n), style: Zt.label.copyWith(color: lit ? Zc.background : Zc.text)),
                        ]),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: contentLeft),
            child: _pane(),
          ),
        ),
      ]);

  Widget _intro(String text) => Padding(padding: const EdgeInsets.only(bottom: 20), child: Text(text, style: Zt.body));

  List<Widget> _items(_Section section, PlayerSettings p) {
    final services = AppServicesScope.of(context);
    final app = services.settings;
    final l10n = context.l10n;
    final languages = {'': l10n.languageFromFile, ...languageNames};
    switch (section) {
      case _Section.playback:
        return [
          SettingChoiceRow<int>(
            title: l10n.streamingQuality,
            subtitle: l10n.streamingQualityHint,
            value: p.maxStreamingBitrate,
            options: {0: l10n.qualityOriginal, 120000000: '120 Mbps', 60000000: '60 Mbps (4K)', 20000000: '20 Mbps (1080p)', 8000000: '8 Mbps (720p)', 3000000: '3 Mbps'},
            onChanged: (v) => _savePlayer(p.copyWith(maxStreamingBitrate: v)),
          ),
          SettingChoiceRow<int>(
            title: l10n.transcodeByDefault,
            subtitle: l10n.transcodeByDefaultHint,
            value: p.transcodeBitrate,
            options: {0: l10n.qualityDirect, for (final bitrate in transcodeBitrates) bitrate: mbpsLabel(bitrate)},
            onChanged: (v) => _savePlayer(p.copyWith(transcodeBitrate: v)),
          ),
          SettingToggleRow(title: l10n.autoPlayNext, value: p.autoPlayNextEpisode,
              onChanged: (v) => _savePlayer(p.copyWith(autoPlayNextEpisode: v))),
          SettingToggleRow(
            title: l10n.showTimeRemaining,
            subtitle: l10n.showTimeRemainingHint,
            value: p.showTimeRemaining,
            onChanged: (v) => _savePlayer(p.copyWith(showTimeRemaining: v)),
          ),
          SettingChoiceRow<SkipMode>(
            title: l10n.skipIntroSetting,
            value: p.skipIntro,
            options: {SkipMode.off: l10n.skipModeOff, SkipMode.button: l10n.skipModeButton, SkipMode.auto: l10n.skipModeAuto},
            onChanged: (v) => _savePlayer(p.copyWith(skipIntro: v)),
          ),
          SettingChoiceRow<SkipMode>(
            title: l10n.skipCreditsSetting,
            subtitle: l10n.skipCreditsHint,
            value: p.skipCredits,
            options: {SkipMode.off: l10n.skipModeOff, SkipMode.button: l10n.skipModeButton, SkipMode.auto: l10n.skipModeAuto},
            onChanged: (v) => _savePlayer(p.copyWith(skipCredits: v)),
          ),
          SettingHeader(l10n.settingsGroupSeeking),
          SettingChoiceRow<int>(
            title: l10n.seekForwardStep,
            value: p.seekForwardSeconds,
            options: {for (final s in const [5, 10, 15, 20, 30, 45, 60, 90, 120]) s: l10n.secondsCount(s)},
            onChanged: (v) => _savePlayer(p.copyWith(seekForwardSeconds: v)),
          ),
          SettingChoiceRow<int>(
            title: l10n.seekBackStep,
            value: p.seekBackSeconds,
            options: {for (final s in const [5, 10, 15, 20, 30, 45, 60, 90, 120]) s: l10n.secondsCount(s)},
            onChanged: (v) => _savePlayer(p.copyWith(seekBackSeconds: v)),
          ),
          SettingHeader(l10n.settingsGroupTrickplay),
          SettingChoiceRow<TrickplayMode>(
            title: l10n.trickplayMode,
            subtitle: l10n.trickplayModeHint,
            value: p.trickplayMode,
            options: {
              TrickplayMode.off: l10n.skipModeOff,
              TrickplayMode.single: l10n.trickplaySingle,
              TrickplayMode.filmstrip: l10n.trickplayFilmstrip,
            },
            onChanged: (v) => _savePlayer(p.copyWith(trickplayMode: v)),
          ),
          if (p.trickplayMode != TrickplayMode.off) ...[
            SettingChoiceRow<int>(
              title: l10n.trickplaySize,
              subtitle: l10n.trickplaySizeHint,
              value: p.trickplaySize,
              options: {for (final v in const [10, 15, 17, 20, 25, 30, 40, 50, 60, 70, 80, 90]) v: '$v%'},
              onChanged: (v) => _savePlayer(p.copyWith(trickplaySize: v)),
            ),
            SettingChoiceRow<int>(
              title: l10n.trickplayDistance,
              subtitle: l10n.trickplayDistanceHint,
              value: p.trickplayDistance,
              options: {for (var v = 10; v <= 90; v += 10) v: '$v%'},
              onChanged: (v) => _savePlayer(p.copyWith(trickplayDistance: v)),
            ),
            SettingToggleRow(
              title: l10n.trickplayFollow,
              subtitle: l10n.trickplayFollowHint,
              value: p.trickplayFollow,
              onChanged: (v) => _savePlayer(p.copyWith(trickplayFollow: v)),
            ),
          ],
          SettingToggleRow(
            title: l10n.trickplayPause,
            subtitle: l10n.trickplayPauseHint,
            value: p.trickplayPause,
            onChanged: (v) => _savePlayer(p.copyWith(trickplayPause: v)),
          ),
        ];
      case _Section.picture:
        return [
          _intro(l10n.videoIntro),
          SettingHeader(l10n.settingsGroupDisplay, first: true),
          if (Host.isWindows) ...[
            SettingToggleRow(title: l10n.hdrPassthrough, subtitle: l10n.hdrPassthroughHint,
                value: p.hdrPassthrough, onChanged: (v) => _savePlayer(p.copyWith(hdrPassthrough: v))),
            SettingToggleRow(
              title: l10n.autoHdr,
              subtitle: switch (_display) {
                null => l10n.autoHdrChecking,
                DisplayHdrStatus(supported: false) => l10n.autoHdrUnsupported,
                DisplayHdrStatus(enabled: true) => l10n.autoHdrAlreadyOn,
                _ => l10n.autoHdrSupported,
              },
              value: p.autoHdr && (_display?.supported ?? false),
              enabled: (_display?.supported ?? false) && p.hdrPassthrough,
              onChanged: (v) => _savePlayer(p.copyWith(autoHdr: v)),
            ),
            SettingToggleRow(
              title: l10n.keepHdr,
              subtitle: l10n.keepHdrHint,
              value: p.keepHdr,
              enabled: p.autoHdr && (_display?.supported ?? false),
              onChanged: (v) => _savePlayer(p.copyWith(keepHdr: v)),
            ),
          ],
          SettingToggleRow(title: l10n.matchRefreshRate, subtitle: l10n.matchRefreshRateHint,
              value: p.matchRefreshRate, onChanged: (v) => _savePlayer(p.copyWith(matchRefreshRate: v))),
          SettingToggleRow(
            title: l10n.keepRefreshRate,
            subtitle: l10n.keepRefreshRateHint,
            value: p.keepRefreshRate,
            enabled: p.matchRefreshRate,
            onChanged: (v) => _savePlayer(p.copyWith(keepRefreshRate: v)),
          ),
          SettingHeader(l10n.settingsGroupScreen),
          SettingChoiceRow<String>(
            title: l10n.defaultAspect,
            subtitle: l10n.defaultAspectHint,
            value: p.defaultAspect,
            options: {'auto': l10n.aspectOriginal, 'zoom': l10n.aspectZoom, 'stretch': l10n.aspectStretch},
            onChanged: (v) => _savePlayer(p.copyWith(defaultAspect: v)),
          ),
          if (!Host.isAndroid)
            SettingChoiceRow<AutoCropMode>(
              title: l10n.autoCrop,
              subtitle: l10n.autoCropHint,
              value: p.autoCropMode,
              options: {
                AutoCropMode.off: l10n.skipModeOff,
                AutoCropMode.start: l10n.autoCropStart,
                AutoCropMode.continuous: l10n.autoCropContinuous,
              },
              onChanged: (v) => _savePlayer(p.copyWith(autoCropMode: v)),
            ),
          SettingChoiceRow<double>(
            title: l10n.screenShape,
            subtitle: l10n.screenShapeHint,
            value: p.scopeScreen,
            options: {0.0: l10n.screenShapeNormal, 2.35: l10n.screenShapeScope('2.35:1'), 2.37: l10n.screenShapeScope('2.37:1'), 2.40: l10n.screenShapeScope('2.40:1')},
            onChanged: (v) => _savePlayer(p.copyWith(scopeScreen: v)),
          ),
          SettingChoiceRow<double>(
            title: l10n.anamorphicLens,
            subtitle: l10n.anamorphicLensHint,
            value: p.anamorphic,
            options: {1.0: l10n.anamorphicNone, 1.25: '1.25×', 1.33: '1.33×', 1.5: '1.5×'},
            onChanged: (v) => _savePlayer(p.copyWith(anamorphic: v)),
          ),
          if (Host.isDesktop) ...[
            SettingHeader(l10n.settingsGroupDecoding),
            SettingChoiceRow<VideoQuality>(
              title: l10n.videoQuality,
              subtitle: l10n.videoQualityHint,
              value: p.videoQuality, enabled: !p.confOnly,
              options: {
                VideoQuality.fast: l10n.videoQualityFast,
                VideoQuality.balanced: l10n.videoQualityBalanced,
                VideoQuality.high: l10n.videoQualityHigh,
              },
              onChanged: (v) => _savePlayer(p.withQuality(v)),
            ),
            SettingChoiceRow<VideoScaler>(
              title: l10n.videoScaler,
              subtitle: l10n.videoScalerHint,
              value: p.scaler, enabled: !p.confOnly,
              options: {
                VideoScaler.auto: l10n.videoScalerAuto,
                VideoScaler.lanczos: 'Lanczos',
                VideoScaler.ewaLanczos: 'EWA Lanczos',
                VideoScaler.ewaLanczosSharp: 'EWA Lanczos Sharp',
                VideoScaler.ewaLanczos4Sharpest: 'EWA Lanczos 4 Sharpest',
              },
              onChanged: (v) => _savePlayer(p.copyWith(scaler: v)),
            ),
            SettingChoiceRow<String>(
              title: l10n.chromaScaler,
              subtitle: l10n.chromaScalerHint,
              value: p.chromaScaler, enabled: !p.confOnly,
              options: {
                'auto': l10n.videoScalerAuto,
                'bilinear': 'Bilinear',
                'mitchell': 'Mitchell',
                'catmull_rom': 'Catmull-Rom',
                'spline36': 'Spline36',
                'lanczos': 'Lanczos',
                'ewa_lanczos': 'EWA Lanczos',
                'ewa_lanczossharp': 'EWA Lanczos Sharp (${l10n.scalerHeavy})',
                'ewa_lanczos4sharpest': 'EWA Lanczos 4 Sharpest (${l10n.scalerHeavy})',
              },
              onChanged: (v) => _savePlayer(p.copyWith(chromaScaler: v)),
            ),
            SettingChoiceRow<String>(
              title: l10n.downscaler,
              subtitle: l10n.downscalerHint,
              value: p.downscaler, enabled: !p.confOnly,
              options: {
                'auto': l10n.videoScalerAuto,
                'bilinear': 'Bilinear',
                'hermite': 'Hermite',
                'mitchell': 'Mitchell',
                'catmull_rom': 'Catmull-Rom',
                'lanczos': 'Lanczos',
                'ewa_lanczos': 'EWA Lanczos',
              },
              onChanged: (v) => _savePlayer(p.copyWith(downscaler: v)),
            ),
            SettingToggleRow(title: l10n.antiRinging, subtitle: l10n.antiRingingHint,
                value: p.antiRinging, enabled: !p.confOnly, onChanged: (v) => _savePlayer(p.copyWith(antiRinging: v))),
            SettingToggleRow(title: l10n.sigmoidUpscaling, subtitle: l10n.sigmoidUpscalingHint,
                value: p.sigmoidUpscaling, enabled: !p.confOnly, onChanged: (v) => _savePlayer(p.copyWith(sigmoidUpscaling: v))),
            SettingChoiceRow<String>(
              title: l10n.deinterlace,
              subtitle: l10n.deinterlaceHint,
              value: p.deinterlace, enabled: !p.confOnly,
              options: {'auto': l10n.videoScalerAuto, 'yes': l10n.toggleOn, 'no': l10n.skipModeOff},
              onChanged: (v) => _savePlayer(p.copyWith(deinterlace: v)),
            ),
            if (p.deinterlace != 'no')
              SettingChoiceRow<String>(
                title: l10n.deinterlacer,
                subtitle: l10n.deinterlacerHint,
                value: p.deinterlacer, enabled: !p.confOnly,
                options: {'auto': l10n.videoScalerAuto, 'bwdif': 'BWDIF', 'yadif': 'YADIF', if (Host.isWindows) 'd3d11vpp': 'D3D11 (GPU)'},
                onChanged: (v) => _savePlayer(p.copyWith(deinterlacer: v)),
              ),
            SettingChoiceRow<String>(
              title: l10n.hardwareDecoding,
              subtitle: l10n.hardwareDecodingHint,
              value: p.hwdec, enabled: !p.confOnly,
              options: {
                'auto-safe': l10n.hwdecAuto,
                if (Host.isWindows) 'd3d11va': l10n.hwdecD3d11,
                if (Host.isLinux) 'vaapi': 'VA-API',
                'nvdec': Host.isWindows ? l10n.hwdecNvdecCopy : l10n.hwdecNvdec,
                if (Host.isWindows) 'd3d11va-copy': l10n.hwdecCopy,
                'no': l10n.hwdecOff,
              },
              onChanged: (v) => _savePlayer(p.copyWith(hwdec: v)),
            ),
            if (_gpus.length > 1 || (p.gpuAdapter.isNotEmpty && !_gpus.contains(p.gpuAdapter)))
              SettingChoiceRow<String>(
                title: l10n.gpuAdapter,
                subtitle: l10n.gpuAdapterHint,
                value: p.gpuAdapter, enabled: !p.confOnly,
                options: {'': l10n.gpuAdapterDefault, for (final g in {..._gpus, if (p.gpuAdapter.isNotEmpty) p.gpuAdapter}) g: g},
                onChanged: (v) => _savePlayer(p.copyWith(gpuAdapter: v)),
              ),
            if (Host.isWindows && _gpus.any((g) => g.toUpperCase().contains('NVIDIA'))) ...[
              SettingToggleRow(
                title: l10n.rtxSuperResolution,
                subtitle: l10n.rtxSuperResolutionHint,
                value: p.rtxSuperResolution, enabled: !p.confOnly,
                onChanged: (v) => _savePlayer(p.copyWith(rtxSuperResolution: v)),
              ),
              SettingToggleRow(
                title: l10n.rtxVideoHdr,
                subtitle: l10n.rtxVideoHdrHint,
                value: p.rtxVideoHdr, enabled: !p.confOnly && p.hdrPassthrough,
                onChanged: (v) => _savePlayer(p.copyWith(rtxVideoHdr: v)),
              ),
            ],
            const SizedBox(height: 16),
            SettingActionRow(
              title: l10n.advancedVideo,
              subtitle: l10n.advancedVideoHint,
              icon: Icons.chevron_right_rounded,
              onSelect: () async {
                await Navigator.of(context).push(tvRoute<void>(_AdvancedVideoPage(initial: p), name: 'settings/advanced-video'));
                final fresh = await PlayerSettings.load();
                if (mounted) setState(() => _player = fresh);
              },
            ),
          ],
        ];
      case _Section.audio:
        return [
          _intro(Host.isAndroid ? l10n.audioOutputIntroAndroid : l10n.audioPassthroughIntro),
          for (final c in PassthroughCodec.values)
            SettingToggleRow(
              title: switch (c) {
                PassthroughCodec.ac3 => 'Dolby Digital (AC-3)',
                PassthroughCodec.eac3 => 'Dolby Digital Plus (E-AC-3, Atmos)',
                PassthroughCodec.dts => 'DTS',
                PassthroughCodec.dtshd => 'DTS-HD MA / DTS:X',
                PassthroughCodec.truehd => 'Dolby TrueHD (Atmos)',
              },
              value: p.passthrough.contains(c), enabled: !p.confOnly,
              onChanged: (v) => _savePlayer(p.copyWith(passthrough: v ? {...p.passthrough, c} : ({...p.passthrough}..remove(c)))),
            ),
          SettingToggleRow(title: l10n.stereoDownmix, subtitle: l10n.stereoDownmixHint,
              value: p.stereoDownmix, enabled: !p.confOnly, onChanged: (v) => _savePlayer(p.copyWith(stereoDownmix: v))),
          if (Host.isDesktop)
            AudioDeviceRow(
              value: p.audioDevice,
              enabled: !p.confOnly,
              onChanged: (v) => _savePlayer(p.copyWith(audioDevice: v)),
            ),
          if (Host.isWindows)
            SettingToggleRow(title: l10n.exclusiveAudio, subtitle: l10n.exclusiveAudioHint,
                value: p.audioExclusive, enabled: !p.confOnly, onChanged: (v) => _savePlayer(p.copyWith(audioExclusive: v))),
        ];
      case _Section.subtitles:
        return [
          SettingChoiceRow<SubtitleMode>(
            title: l10n.subtitles,
            subtitle: l10n.subtitleModeHint,
            value: p.subtitleMode,
            options: {SubtitleMode.smart: l10n.subtitleSmart, SubtitleMode.forced: l10n.subtitleForcedOnly, SubtitleMode.always: l10n.subtitleAlways, SubtitleMode.off: l10n.subtitleOff},
            onChanged: (v) => _savePlayer(p.copyWith(subtitleMode: v)),
          ),
          SettingHeader(l10n.settingsGroupSubtitleLook),
          SettingSliderRow(
            title: l10n.subtitleSize,
            subtitle: l10n.subtitleSizeHint,
            value: p.subtitleScale,
            min: SubtitleStyle.minScale,
            max: SubtitleStyle.maxScale,
            step: SubtitleStyle.scaleStep,
            marks: SubtitleStyle.marks,
            format: SubtitleStyle.percent,
            onChanged: (v) => _savePlayer(p.copyWith(subtitleScale: v)),
          ),
          SubtitlePreview(settings: p),
          SettingChoiceRow<int>(
            title: l10n.subtitleColor,
            value: p.subtitleColor,
            options: {
              SubtitleStyle.white: l10n.colorWhite,
              SubtitleStyle.yellow: l10n.colorYellow,
              SubtitleStyle.lightGrey: l10n.colorLightGrey,
              SubtitleStyle.cyan: l10n.colorCyan,
              SubtitleStyle.green: l10n.colorGreen,
              if (!SubtitleStyle.colors.contains(p.subtitleColor)) p.subtitleColor: SubtitleStyle.formatHex(p.subtitleColor),
              SubtitleStyle.custom: l10n.colorCustom,
            },
            onChanged: (v) => v == SubtitleStyle.custom ? _pickCustomColor(p) : _savePlayer(p.copyWith(subtitleColor: v)),
          ),
          SettingToggleRow(
            title: l10n.subtitleBold,
            value: p.subtitleBold,
            onChanged: (v) => _savePlayer(p.copyWith(subtitleBold: v)),
          ),
          SettingChoiceRow<int>(
            title: l10n.subtitlePosition,
            subtitle: l10n.subtitlePositionHint,
            value: p.subtitleBottomMargin,
            options: {60: l10n.subtitlePositionHigher, 40: l10n.subtitlePositionNormal, 20: l10n.subtitlePositionLow, 4: l10n.subtitlePositionBottom},
            onChanged: (v) => _savePlayer(p.copyWith(subtitleBottomMargin: v)),
          ),
          SettingToggleRow(
            title: l10n.subtitleBackground,
            subtitle: l10n.subtitleBackgroundHint,
            value: p.subtitleBackground,
            onChanged: (v) => _savePlayer(p.copyWith(subtitleBackground: v)),
          ),
          SettingChoiceRow<double>(
            title: l10n.backgroundOpacity,
            subtitle: p.subtitleBackground ? null : l10n.backgroundOpacityHint,
            value: p.subtitleBackgroundOpacity,
            options: {0.25: l10n.opacityLight(25), 0.4: '40%', 0.6: l10n.opacityMedium(60), 0.75: '75%', 0.9: l10n.opacityDark(90), 1.0: l10n.opacitySolid},
            onChanged: (v) => _savePlayer(p.copyWith(subtitleBackgroundOpacity: v)),
          ),
          SettingToggleRow(title: l10n.restyleAss, subtitle: l10n.restyleAssHint,
              value: p.overrideAssStyles, onChanged: (v) => _savePlayer(p.copyWith(overrideAssStyles: v))),
        ];
      case _Section.languages:
        return [
          SettingChoiceRow<String>(
            title: l10n.appLanguage,
            value: app.uiLanguage,
            options: {'': l10n.systemLanguage, ...uiLanguages},
            onChanged: (v) => services.updateSettings(app.copyWith(uiLanguage: v)),
          ),
          SettingHeader(l10n.settingsGroupPlaybackLanguages),
          SettingChoiceRow<String>(
            title: l10n.preferredAudioLanguage,
            value: p.preferredAudioLanguage,
            options: languages,
            onChanged: (v) => _savePlayer(p.copyWith(preferredAudioLanguage: v)),
          ),
          SettingChoiceRow<String>(
            title: l10n.preferredSubtitleLanguage,
            value: p.preferredSubtitleLanguage,
            options: languages,
            onChanged: (v) => _savePlayer(p.copyWith(preferredSubtitleLanguage: v)),
          ),
          SettingHeader(l10n.settingsGroupContentLanguages),
          SettingChoiceRow<String>(
            title: l10n.metadataLanguage,
            subtitle: services.tmdb == null && app.metadataLanguage.isNotEmpty
                ? l10n.metadataLanguageNeedsKey
                : l10n.metadataLanguageHint,
            value: app.metadataLanguage,
            options: {...metadataLanguages, '': l10n.metadataFromServer},
            onChanged: (v) => services.updateSettings(app.copyWith(metadataLanguage: v)),
          ),
        ];
      case _Section.interface:
        return [
          if (Host.isDesktop)
            SettingToggleRow(
              title: l10n.startFullScreen,
              value: app.startFullScreen,
              onChanged: (v) => services.updateSettings(app.copyWith(startFullScreen: v)),
            ),
          if (Host.isWindows) const MonitorSettingRow(),
          if (Host.isDesktop)
            SettingChoiceRow<int>(
              title: l10n.frameRateLimit,
              subtitle: l10n.frameRateLimitHint,
              value: app.frameRateLimit,
              options: {0: l10n.skipModeOff, 60: '60 fps', 120: '120 fps'},
              onChanged: (v) => services.updateSettings(app.copyWith(frameRateLimit: v)),
            ),
          if (Host.isWindows) const InterfaceRefreshSettingRow(),
          if (Host.isWindows)
            SettingToggleRow(
              title: l10n.steadyFrames,
              subtitle: l10n.steadyFramesHint,
              value: app.steadyFrames,
              onChanged: (v) => services.updateSettings(app.copyWith(steadyFrames: v)),
            ),
          if (Host.isWindows && !Updater.msStore)
            SettingToggleRow(
              title: l10n.vrrOff,
              subtitle: l10n.vrrOffHint,
              value: app.vrrOff,
              onChanged: (v) => services.updateSettings(app.copyWith(vrrOff: v)),
            ),
          SettingToggleRow(title: l10n.navigationSounds, value: app.sounds, onChanged: (v) => services.updateSettings(app.copyWith(sounds: v))),
          SettingChoiceRow<ReduceEffects>(
            title: l10n.reduceEffects,
            subtitle: l10n.reduceEffectsHint,
            value: app.reduceEffects,
            options: {
              ReduceEffects.auto: l10n.reduceEffectsAuto,
              ReduceEffects.on: l10n.reduceEffectsOn,
              ReduceEffects.off: l10n.reduceEffectsOff,
            },
            onChanged: (v) => services.updateSettings(app.copyWith(reduceEffects: v)),
          ),
          SettingChoiceRow<int>(
            title: l10n.screensaver,
            subtitle: l10n.screensaverHint,
            value: app.screensaverMinutes,
            options: {for (final m in screensaverChoices) m: m == 0 ? l10n.skipModeOff : l10n.screensaverMinutes(m)},
            onChanged: (v) => services.updateSettings(app.copyWith(screensaverMinutes: v)),
          ),
          SettingHeader(l10n.settingsGroupLayout),
          SettingChoiceRow<double>(
            title: l10n.interfaceSize,
            subtitle: l10n.interfaceSizeHint,
            value: app.interfaceScale,
            options: {1.0: '100%', 0.9: '90%', 0.8: '80%', 0.7: '70%'},
            onChanged: (v) => services.updateSettings(app.copyWith(interfaceScale: v)),
          ),
          SettingChoiceRow<TextSize>(
            title: l10n.textSize,
            subtitle: l10n.textSizeHint,
            value: app.textSize,
            options: {TextSize.small: l10n.sizeSmall, TextSize.medium: l10n.sizeMedium, TextSize.large: l10n.sizeLarge},
            onChanged: (v) => services.updateSettings(app.copyWith(textSize: v)),
          ),
          SettingChoiceRow<MenuLayout>(
            title: l10n.menuLayout,
            subtitle: l10n.menuLayoutHint,
            value: app.menuLayout,
            options: {MenuLayout.side: l10n.menuSide, MenuLayout.pinned: l10n.menuPinned, MenuLayout.top: l10n.menuTop},
            onChanged: (v) => services.updateSettings(app.copyWith(menuLayout: v)),
          ),
          SettingActionRow(
            title: l10n.sideMenuItems,
            subtitle: l10n.sideMenuItemsHint,
            icon: Icons.chevron_right_rounded,
            onSelect: () => Navigator.of(context).push(tvRoute<void>(const SideMenuItemsPage(), name: 'settings/menu-items')),
          ),
          SettingChoiceRow<LibraryView>(
            title: l10n.libraryViewSetting,
            value: app.libraryView,
            options: {LibraryView.posters: l10n.viewPosters, LibraryView.cards: l10n.viewCards, LibraryView.list: l10n.viewList},
            onChanged: (v) => services.updateSettings(app.copyWith(libraryView: v)),
          ),
          SettingToggleRow(
            title: l10n.foldersView,
            subtitle: l10n.foldersViewHint,
            value: app.foldersView,
            onChanged: (v) => services.updateSettings(app.copyWith(foldersView: v)),
          ),
          SettingChoiceRow<PosterSize>(
            title: l10n.posterSize,
            subtitle: l10n.posterSizeHint,
            value: app.posterSize,
            options: {
              PosterSize.tiny: l10n.sizeTiny,
              PosterSize.small: l10n.sizeSmall,
              PosterSize.medium: l10n.sizeNormal,
              PosterSize.large: l10n.sizeLarge,
            },
            onChanged: (v) => services.updateSettings(app.copyWith(posterSize: v)),
          ),
          SettingToggleRow(
            title: l10n.coverTitles,
            subtitle: l10n.coverTitlesHint,
            value: app.coverTitles,
            onChanged: (v) => services.updateSettings(app.copyWith(coverTitles: v)),
          ),
          SettingToggleRow(
            title: l10n.favoriteBadge,
            subtitle: l10n.favoriteBadgeHint,
            value: app.favoriteBadge,
            onChanged: (v) => services.updateSettings(app.copyWith(favoriteBadge: v)),
          ),
          SettingToggleRow(
            title: l10n.coverYears,
            subtitle: l10n.coverYearsHint,
            value: app.coverYears,
            onChanged: (v) => services.updateSettings(app.copyWith(coverYears: v)),
          ),
          SettingChoiceRow<HeroSize>(
            title: l10n.heroSize,
            subtitle: l10n.heroSizeHint,
            value: app.heroSize,
            options: {
              HeroSize.full: l10n.heroSizeFull,
              HeroSize.half: l10n.heroSizeHalf,
              HeroSize.quarter: l10n.heroSizeQuarter,
              HeroSize.off: l10n.heroSizeOff,
            },
            onChanged: (v) => services.updateSettings(app.copyWith(heroSize: v)),
          ),
          SettingToggleRow(
            title: l10n.rotateBackdrops,
            subtitle: l10n.rotateBackdropsHint,
            value: app.rotateBackdrops,
            onChanged: (v) => services.updateSettings(app.copyWith(rotateBackdrops: v)),
          ),
          SettingChoiceRow<int>(
            title: l10n.spotlightInterval,
            subtitle: l10n.spotlightIntervalHint,
            value: app.spotlightSeconds,
            options: {for (final n in spotlightChoices) n: n == 0 ? l10n.spotlightStill : l10n.spotlightSeconds(n)},
            onChanged: (v) => services.updateSettings(app.copyWith(spotlightSeconds: v)),
          ),
          SettingChoiceRow<RowScrolling>(
            title: l10n.rowScrolling,
            subtitle: l10n.rowScrollingHint,
            value: app.rowScrolling,
            options: {RowScrolling.anchored: l10n.rowScrollingAnchored, RowScrolling.edges: l10n.rowScrollingEdges},
            onChanged: (v) => services.updateSettings(app.copyWith(rowScrolling: v)),
          ),
          SettingChoiceRow<CollectionsSource>(
            title: l10n.collectionsSource,
            subtitle: l10n.collectionsSourceHint,
            value: app.collectionsSource,
            options: {
              CollectionsSource.both: l10n.collectionsSourceBoth,
              CollectionsSource.tmdb: l10n.collectionsSourceTmdb,
              CollectionsSource.server: l10n.collectionsSourceServer,
            },
            onChanged: (v) => services.updateSettings(app.copyWith(collectionsSource: v)),
          ),
          SettingChoiceRow<CollectionsView>(
            title: l10n.collectionsViewSetting,
            value: app.collectionsView,
            options: {
              CollectionsView.cinematic: l10n.viewCinematic,
              CollectionsView.covers: l10n.viewCovers,
              CollectionsView.wide: l10n.viewWide,
            },
            onChanged: (v) => services.updateSettings(app.copyWith(collectionsView: v)),
          ),
          SettingChoiceRow<CollectionsOrder>(
            title: l10n.collectionsOrder,
            subtitle: l10n.collectionsOrderHint,
            value: app.collectionsOrder,
            options: {
              CollectionsOrder.recent: l10n.sortRecentlyAdded,
              CollectionsOrder.alphabetical: l10n.sortAToZ,
              CollectionsOrder.random: l10n.sortRandom,
            },
            onChanged: (v) => services.updateSettings(app.copyWith(collectionsOrder: v)),
          ),
          SettingToggleRow(
            title: l10n.collectionFrame,
            subtitle: l10n.collectionFrameHint,
            value: app.collectionFrame,
            onChanged: (v) => services.updateSettings(app.copyWith(collectionFrame: v)),
          ),
          SettingToggleRow(
            title: l10n.roundedCorners,
            subtitle: l10n.roundedCornersHint,
            value: app.roundedCorners,
            onChanged: (v) => services.updateSettings(app.copyWith(roundedCorners: v)),
          ),
          SettingToggleRow(
            title: l10n.roundCast,
            subtitle: l10n.roundCastHint,
            value: app.roundCast,
            onChanged: (v) => services.updateSettings(app.copyWith(roundCast: v)),
          ),
          SettingToggleRow(
            title: l10n.seasonPosters,
            subtitle: l10n.seasonPostersHint,
            value: app.seasonPosters,
            onChanged: (v) => services.updateSettings(app.copyWith(seasonPosters: v)),
          ),
          SettingToggleRow(
            title: l10n.groupCollections,
            subtitle: l10n.groupCollectionsHint,
            value: app.groupCollections,
            onChanged: (v) => services.updateSettings(app.copyWith(groupCollections: v)),
          ),
        ];
      case _Section.content:
        return [
          ValueListenableBuilder<bool>(
            valueListenable: MetadataLocalizer.keyRejected,
            builder: (context, rejected, _) => !rejected
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Row(children: [
                      const Icon(Icons.error_outline_rounded, color: Zc.danger, size: 28),
                      const SizedBox(width: 12),
                      Expanded(child: Text(l10n.tmdbKeyRejected, style: Zt.body.copyWith(color: Zc.danger))),
                    ]),
                  ),
          ),
          SettingHeader(l10n.sectionHome, first: true),
          if (services.isSignedIn)
            SettingActionRow(
              title: l10n.homeRows,
              subtitle: () {
                final defaults = homeRowDefaults(services);
                final layout = homeRowLayout(services);
                return l10n.homeRowsShownCount(defaults.where(layout.enabled).length, defaults.length);
              }(),
              icon: Icons.chevron_right_rounded,
              onSelect: () => Navigator.of(context).push(tvRoute<void>(const HomeRowsPage(), name: 'settings/home-rows')),
            ),
          if (services.isSignedIn)
            SettingChoiceRow<ContinueWatchingAction>(
              title: l10n.continueWatchingAction,
              value: app.continueWatchingAction,
              options: {
                ContinueWatchingAction.details: l10n.continueWatchingOpenDetails,
                ContinueWatchingAction.play: l10n.continueWatchingPlay,
              },
              onChanged: (v) => services.updateSettings(app.copyWith(continueWatchingAction: v)),
            ),
          if (services.isSignedIn)
            SettingActionRow(
              title: l10n.homeCollections,
              subtitle: l10n.homeCollectionsCount(app.homeCollectionsOf(services.janus.session.userId).length),
              icon: Icons.chevron_right_rounded,
              onSelect: () => Navigator.of(context).push(tvRoute<void>(const HomeCollectionsPage(), name: 'settings/home-collections')),
            ),
          SettingToggleRow(
            title: l10n.hideAnimation,
            subtitle: l10n.hideAnimationHint,
            value: app.hideAnimation,
            onChanged: (v) => services.updateSettings(app.copyWith(hideAnimation: v)),
          ),
          SettingToggleRow(
            title: l10n.homeClock,
            subtitle: l10n.homeClockHint,
            value: app.homeClock,
            onChanged: (v) => services.updateSettings(app.copyWith(homeClock: v)),
          ),
          SettingChoiceRow<ClockStyle>(
            title: l10n.clockFormat,
            subtitle: l10n.clockFormatHint,
            value: app.clockStyle,
            options: {ClockStyle.auto: l10n.clockAuto, ClockStyle.h12: l10n.clock12h, ClockStyle.h24: l10n.clock24h},
            onChanged: (v) => services.updateSettings(app.copyWith(clockStyle: v)),
          ),
          if (TvHome.supported)
            SettingChoiceRow<LauncherEpisodeArt>(
              title: l10n.launcherEpisodeArt,
              subtitle: l10n.launcherEpisodeArtHint,
              value: app.launcherEpisodeArt,
              options: {LauncherEpisodeArt.series: l10n.launcherArtSeries, LauncherEpisodeArt.episode: l10n.launcherArtEpisode},
              onChanged: (v) => services.updateSettings(app.copyWith(launcherEpisodeArt: v)),
            ),
          SettingHeader(l10n.sectionDetailsPage),
          SettingChoiceRow<TechInfoPlacement>(
            title: l10n.techInfoPlacement,
            subtitle: l10n.techInfoPlacementHint,
            value: app.techInfoPlacement,
            options: {TechInfoPlacement.bottom: l10n.techInfoBottom, TechInfoPlacement.underButtons: l10n.techInfoUnderButtons},
            onChanged: (v) => services.updateSettings(app.copyWith(techInfoPlacement: v)),
          ),
          if (services.isSignedIn) ...[
            SettingHeader(l10n.libraries),
            SettingActionRow(
              title: l10n.librariesSetting,
              subtitle: '${l10n.librariesSettingHint} · ${l10n.librariesHiddenCount(services.hiddenLibraries.length)}',
              icon: Icons.chevron_right_rounded,
              onSelect: () => Navigator.of(context).push(tvRoute<void>(const LibrariesSettingsPage(), name: 'settings/libraries')),
            ),
          ],
          if (TrailerPlayer.supported) ...[
            SettingHeader(l10n.trailers),
            SettingChoiceRow<TrailerMode>(
              title: l10n.trailers,
              subtitle: l10n.trailersHint,
              value: app.trailers,
              options: {
                TrailerMode.autoplay: l10n.trailersAutoplay,
                TrailerMode.onRequest: l10n.trailersOnRequest,
                TrailerMode.off: l10n.trailersOff,
              },
              onChanged: (v) => services.updateSettings(app.copyWith(trailers: v)),
            ),
            SettingToggleRow(
              title: l10n.trailerSound,
              subtitle: l10n.trailerSoundHint,
              value: app.trailerSound,
              onChanged: (v) => services.updateSettings(app.copyWith(trailerSound: v)),
            ),
            SettingToggleRow(
              title: l10n.cardTrailers,
              subtitle: l10n.cardTrailersHint,
              value: app.cardTrailers,
              onChanged: (v) => services.updateSettings(app.copyWith(cardTrailers: v)),
            ),
          ],
          SettingHeader(l10n.sectionMetadata),
          SettingActionRow(
            title: l10n.refreshMetadata,
            icon: Icons.refresh_rounded,
            onSelect: () async {
              await MetadataLocalizer.clearCache();
              services.markLibraryChanged();
              if (mounted) _toast(l10n.metadataCleared);
            },
          ),
        ];
      case _Section.services:
        return [
          _intro(l10n.servicesIntro),
          SettingActionRow(
            title: l10n.phoneSetupTitle,
            icon: Icons.qr_code_2_rounded,
            onSelect: () => showRemoteSetupDialog(context),
          ),
          SettingActionRow(
            title: l10n.phoneRemoteTitle,
            icon: Icons.settings_remote_rounded,
            onSelect: () => showPhoneRemoteDialog(context),
          ),
          const SettingHeader('TMDB'),
          _intro(l10n.metadataIntro),
          SettingTextRow(
            title: l10n.tmdbApiKey,
            value: app.tmdbApiKey,
            obscure: true,
            hint: l10n.tmdbApiKeyHint,
            onChanged: (v) => services.updateSettings(app.copyWith(tmdbApiKey: v)),
          ),
          SettingActionRow(
            title: l10n.testTmdbKey,
            icon: Icons.wifi_tethering_rounded,
            onSelect: () async {
              final tmdb = services.tmdb;
              final problem = tmdb == null ? l10n.tmdbKeyFirst : await tmdb.check().then((p) => p == null ? null : l10n.tmdbProblem(p));
              if (!mounted) return;
              UiSounds.play(problem == null ? UiSound.select : UiSound.error);
              _toast(problem ?? l10n.tmdbKeyWorks);
            },
          ),
          SettingHeader(l10n.ratingsHeader),
          _intro(l10n.ratingsIntro),
          for (final (source, title, hint) in [
            (RatingSource.community, l10n.ratingCommunity, l10n.ratingCommunityHint),
            (RatingSource.tmdb, 'TMDB', l10n.ratingNeedsMdblist),
            (RatingSource.imdb, 'IMDb', l10n.ratingNeedsMdblist),
            (RatingSource.tomatoes, l10n.ratingTomatoes, l10n.ratingNeedsMdblist),
            (RatingSource.popcorn, l10n.ratingPopcorn, l10n.ratingNeedsMdblist),
            (RatingSource.metacritic, 'Metacritic', l10n.ratingNeedsMdblist),
          ])
            SettingToggleRow(
              title: title,
              subtitle: hint,
              value: app.showsRating(source),
              onChanged: (v) => services.updateSettings(app.withRating(source, v)),
            ),
          SettingTextRow(
            title: l10n.mdblistApiKey,
            value: app.mdblistApiKey,
            obscure: true,
            hint: l10n.mdblistApiKeyHint,
            onChanged: (v) => services.updateSettings(app.copyWith(mdblistApiKey: v)),
          ),
          SettingActionRow(
            title: l10n.testMdblistKey,
            icon: Icons.wifi_tethering_rounded,
            onSelect: () async {
              final mdblist = services.mdblist;
              final problem = mdblist == null ? l10n.mdblistKeyFirst : await mdblist.check();
              if (!mounted) return;
              UiSounds.play(problem == null ? UiSound.select : UiSound.error);
              _toast(problem ?? l10n.mdblistKeyWorks);
            },
          ),
          SettingHeader(l10n.sectionRequests),
          _intro(l10n.requestsIntro),
          SettingTextRow(
            title: l10n.seerrAddress,
            value: app.seerrUrl,
            hint: l10n.seerrAddressHint,
            onChanged: (v) => _saveSeerr(services, app.copyWith(seerrUrl: v)),
          ),
          SettingTextRow(
            title: l10n.seerrApiKey,
            value: app.seerrApiKey,
            obscure: true,
            hint: l10n.seerrApiKeyHint,
            onChanged: (v) => _saveSeerr(services, app.copyWith(seerrApiKey: v)),
          ),
          SettingActionRow(
            title: l10n.testConnection,
            icon: Icons.wifi_tethering_rounded,
            onSelect: () async {
              final problem = await services.checkSeerr();
              if (!mounted) return;
              UiSounds.play(problem == null ? UiSound.select : UiSound.error);
              _toast(problem == null ? l10n.connected : l10n.seerrProblem(problem));
            },
          ),
          SettingHeader(l10n.automationHeader),
          _intro(l10n.webhookIntro),
          SettingTextRow(
            title: l10n.webhookUrl,
            value: p.webhookUrl,
            hint: 'http://homeassistant.local:8123/api/webhook/zerk_play',
            onChanged: (v) => _savePlayer(p.copyWith(webhookUrl: v.trim())),
          ),
        ];
      case _Section.liveTv:
        return [
          SettingToggleRow(
            title: l10n.liveTvGuideFirst,
            subtitle: l10n.liveTvGuideFirstHint,
            value: app.guideFirst,
            onChanged: (v) => services.updateSettings(app.copyWith(guideFirst: v)),
          ),
          SettingChoiceRow<int>(
            title: l10n.guideRange,
            subtitle: l10n.guideRangeHint,
            value: app.guideWindow,
            options: {for (final m in guideWindowChoices) m: guideWindowLabel(l10n, m)},
            onChanged: (v) => services.updateSettings(app.copyWith(guideWindow: v)),
          ),
          _intro(l10n.liveTvIntro),
          SettingTextRow(
            title: l10n.xtreamServer,
            value: app.xtreamUrl,
            hint: 'http://provider.example:8080',
            onChanged: (v) => services.updateSettings(app.copyWith(xtreamUrl: v)),
          ),
          for (var i = 0; i <= app.xtreamAccounts.length; i++) ...[
            SettingTextRow(
              title: l10n.xtreamAccountUser(i + 1),
              value: i < app.xtreamAccounts.length ? app.xtreamAccounts[i].$1 : '',
              onChanged: (v) => _setXtreamAccount(services, i, user: v),
            ),
            if (i < app.xtreamAccounts.length)
              SettingTextRow(
                title: l10n.xtreamAccountPassword(i + 1),
                value: app.xtreamAccounts[i].$2,
                obscure: true,
                onChanged: (v) => _setXtreamAccount(services, i, password: v),
              ),
          ],
          SettingActionRow(
            title: l10n.testConnection,
            icon: Icons.wifi_tethering_rounded,
            onSelect: () async {
              final server = XtreamServer(app.xtreamUrl, [for (final (u, p) in app.xtreamAccounts) XtreamAccount(u, p)]);
              final statuses = await server.statuses();
              if (!mounted) return;
              UiSounds.play(statuses.isNotEmpty && statuses.every((s) => s.usable) ? UiSound.select : UiSound.error);
              showToast(
                context,
                [
                  for (final s in statuses)
                    s.problem != null
                        ? l10n.xtreamAccountProblem(s.number, s.problem!)
                        : s.free
                            ? l10n.xtreamAccountFree(s.number, s.active, s.max)
                            : l10n.xtreamAccountBusy(s.number, s.active, s.max),
                ].join('\n'),
                duration: const Duration(seconds: 6),
              );
            },
          ),
          SettingHeader(l10n.livePlaylist),
          _intro(l10n.livePlaylistIntro),
          SettingTextRow(
            title: l10n.livePlaylistUrl,
            value: app.playlistUrl,
            hint: 'http://192.168.1.10:8000/api/channels.m3u',
            onChanged: (v) => services.updateSettings(app.copyWith(playlistUrl: v)),
          ),
          SettingTextRow(
            title: l10n.livePlaylistGuide,
            value: app.playlistGuideUrl,
            hint: 'http://192.168.1.10:8000/api/xmltv.xml',
            onChanged: (v) => services.updateSettings(app.copyWith(playlistGuideUrl: v)),
          ),
          SettingActionRow(
            title: l10n.testConnection,
            icon: Icons.wifi_tethering_rounded,
            onSelect: () async {
              String message;
              try {
                final res = await http.get(Uri.parse(app.playlistUrl.trim())).timeout(const Duration(seconds: 12));
                if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
                final found = parseM3u(utf8.decode(res.bodyBytes, allowMalformed: true), res.request!.url);
                message = l10n.livePlaylistFound(found.channels.length);
              } catch (e) {
                message = l10n.livePlaylistProblem('$e');
              }
              if (!mounted) return;
              UiSounds.play(UiSound.select);
              _toast(message);
            },
          ),
        ];
      case _Section.diagnostics:
        return [
          _intro(l10n.logsIntro),
          if (Host.isDesktop)
            SettingToggleRow(
              title: l10n.detailedLog,
              subtitle: l10n.detailedLogHint,
              value: p.detailedLog,
              onChanged: (v) => _savePlayer(p.copyWith(detailedLog: v)),
            ),
          SettingActionRow(title: l10n.openLogsFolder, icon: Icons.folder_open_rounded, onSelect: AppLog.openFolder),
          if (LogUpload.available)
            SettingActionRow(
              title: l10n.sendLogs,
              subtitle: l10n.sendLogsHint,
              icon: Icons.outbox_rounded,
              onSelect: () => _sendLogs(context),
            ),
          SettingActionRow(
            title: l10n.perfTest,
            subtitle: l10n.perfTestHint,
            icon: Icons.speed_rounded,
            onSelect: () => _runPerfTest(context),
          ),
          if (!Updater.store)
            SettingActionRow(
              title: l10n.checkForUpdates,
              icon: Icons.system_update_rounded,
              onSelect: () => checkForUpdate(context, quiet: false),
            ),
          const SizedBox(height: 20),
          Text(l10n.appVersionLabel(Release.name), style: Zt.title),
          const SizedBox(height: 8),
          Text(AppLog.appVersion, style: Zt.caption),
          if (AppLog.file != null) ...[
            const SizedBox(height: 8),
            Text(AppLog.file!, style: Zt.caption),
          ],
        ];
      case _Section.account:
        final session = services.janus.session;
        return [
          Text(session.serverUrl.toString(), style: Zt.title),
          const SizedBox(height: 8),
          Text(l10n.signedInOnDevice, style: Zt.body),
          const SizedBox(height: 30),
          if (services.promoRole == PromoRole.owner && services.promoAllows(PromoSrc.settingsCard))
            const PromoSettingsCard(),
          if (HubLink.linked)
            SettingActionRow(
              title: l10n.hubLinkedSetting,
              subtitle: l10n.hubLinkedSettingValue(HubLink.code ?? '', HubLink.config!.serverName),
              icon: Icons.sync_rounded,
              onSelect: () => services.refreshHub(),
            ),
          SettingToggleRow(
            title: l10n.allowSelfSigned,
            subtitle: l10n.allowSelfSignedHint,
            value: app.acceptInvalidCertificates,
            onChanged: (v) => services.updateSettings(app.copyWith(acceptInvalidCertificates: v)),
          ),
          SettingHeader(l10n.savedServers),
          for (final p in services.otherServers)
            SettingActionRow(
              title: p.label,
              subtitle: p.detail,
              icon: Icons.swap_horiz_rounded,
              onSelect: () => services.switchServer(p),
            ),
          SettingActionRow(
            title: l10n.addServer,
            subtitle: l10n.addServerHint,
            icon: Icons.add_rounded,
            onSelect: () => services.addServer(),
          ),
          if (services.otherServers.isNotEmpty)
            SettingActionRow(
              title: l10n.removeServer,
              subtitle: l10n.removeServerHint,
              icon: Icons.delete_outline_rounded,
              onSelect: () => _removeServer(services),
            ),
          const SizedBox(height: 26),
          SettingActionRow(title: l10n.signOut, icon: Icons.logout_rounded, onSelect: () => services.signOut()),
          SettingActionRow(title: l10n.exitApp, icon: Icons.power_settings_new_rounded, onSelect: () => confirmExit(context)),
        ];
    }
  }

  Future<void> _removeServer(AppServices services) async {
    final chosen = await showSidePanel<ServerProfile>(context, title: context.l10n.removeServer, options: [
      for (final p in services.otherServers)
        PanelOption(value: p, title: p.label, subtitle: p.detail, icon: Icons.delete_outline_rounded),
    ]);
    if (chosen != null) await services.removeServer(chosen);
  }

  void _toast(String text) => showToast(context, text);

  Future<void> _saveSeerr(AppServices services, AppSettings next) async {
    await services.updateSettings(next);
    if (next.seerrConfigured && !HubLink.linked) await services.promoMoment(PromoSrc.momentSeerr);
  }

  void _setXtreamAccount(AppServices services, int i, {String? user, String? password}) {
    final list = [...services.settings.xtreamAccounts];
    final current = i < list.length ? list[i] : ('', '');
    final next = (user ?? current.$1, password ?? current.$2);
    if (i < list.length) {
      list[i] = next;
    } else {
      list.add(next);
    }
    list.removeWhere((a) => a.$1.trim().isEmpty && a.$2.isEmpty);
    services.updateSettings(services.settings.copyWith(xtreamAccounts: list));
  }
}

class _AdvancedIntro extends StatelessWidget {
  const _AdvancedIntro(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 20), child: Text(text, style: Zt.body));
}

class _AdvancedVideoPage extends StatefulWidget {
  const _AdvancedVideoPage({required this.initial});

  final PlayerSettings initial;

  @override
  State<_AdvancedVideoPage> createState() => _AdvancedVideoPageState();
}

class _AdvancedVideoPageState extends State<_AdvancedVideoPage> {
  late PlayerSettings _p = widget.initial;

  Future<void> _save(PlayerSettings next) async {
    setState(() => _p = next);
    await next.save();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = _p;
    return Padding(
      padding: EdgeInsets.only(left: contentLeft, top: Phone.top(90), right: Phone.right()),
      child: SizedBox(
        width: 1100,
        child: FocusZone(
          debugLabel: 'settings-advanced-video',
          autofocus: true,
          child: ListView(padding: const EdgeInsets.only(bottom: 120), children: [
            Text(l10n.advancedVideo, style: Zt.headline),
            const SizedBox(height: 12),
            Text(l10n.videoIntro, style: Zt.body),
            const SizedBox(height: 30),
            SettingChoiceRow<String>(
              title: l10n.toneMapping,
              subtitle: l10n.toneMappingHint,
              value: p.toneMapping, enabled: !p.confOnly,
              options: {
                'auto': l10n.toneMappingAuto,
                'bt.2390': 'BT.2390',
                'spline': 'Spline',
                'st2094-40': 'ST 2094-40',
                'hable': 'Hable',
                'mobius': 'Mobius',
                'reinhard': 'Reinhard',
                'clip': 'Clip',
              },
              onChanged: (v) => _save(p.copyWith(toneMapping: v)),
            ),
            SettingChoiceRow<String>(
              title: l10n.hdrPeakDetection,
              subtitle: l10n.hdrPeakDetectionHint,
              value: p.hdrComputePeak, enabled: !p.confOnly,
              options: {'auto': l10n.toneMappingAuto, 'yes': l10n.toggleOn, 'no': l10n.skipModeOff},
              onChanged: (v) => _save(p.copyWith(hdrComputePeak: v)),
            ),
            if (hdrPeakDetection(p))
              SettingChoiceRow<double>(
                title: l10n.hdrPeakPercentile,
                subtitle: l10n.hdrPeakPercentileHint,
                value: p.hdrPeakPercentile, enabled: !p.confOnly,
                options: {
                  0.0: l10n.toneMappingAuto,
                  for (final v in const [99.0, 99.5, 99.9, 99.99, 99.995, 100.0]) v: '${v == v.roundToDouble() ? v.round() : v}%',
                },
                onChanged: (v) => _save(p.copyWith(hdrPeakPercentile: v)),
              ),
            SettingChoiceRow<double>(
              title: l10n.hdrContrastRecovery,
              subtitle: l10n.hdrContrastRecoveryHint,
              value: p.hdrContrastRecovery, enabled: !p.confOnly,
              options: {
                -1.0: l10n.toneMappingAuto,
                for (final v in const [0.0, 0.1, 0.2, 0.3, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) v: '$v',
              },
              onChanged: (v) => _save(p.copyWith(hdrContrastRecovery: v)),
            ),
            SettingToggleRow(title: l10n.deband, subtitle: l10n.debandHint,
                value: p.deband, enabled: !p.confOnly, onChanged: (v) => _save(p.copyWith(deband: v))),
            SettingToggleRow(title: l10n.smoothMotion, subtitle: l10n.smoothMotionHint,
                value: p.smoothMotion, enabled: !p.confOnly, onChanged: (v) => _save(p.copyWith(smoothMotion: v))),
            if (p.smoothMotion) ...[
              SettingChoiceRow<String>(
                title: l10n.interpolationFilter,
                subtitle: l10n.interpolationFilterHint,
                value: p.interpolationFilter, enabled: !p.confOnly,
                options: const {
                  'oversample': 'Oversample',
                  'linear': 'Linear',
                  'catmull_rom': 'Catmull-Rom',
                  'mitchell': 'Mitchell',
                  'gaussian': 'Gaussian',
                  'bicubic': 'Bicubic',
                },
                onChanged: (v) => _save(p.copyWith(interpolationFilter: v)),
              ),
              SettingChoiceRow<double>(
                title: l10n.interpolationThreshold,
                subtitle: l10n.interpolationThresholdHint,
                value: p.interpolationThreshold, enabled: !p.confOnly,
                options: {0.01: l10n.interpolationMismatch, -1.0: l10n.interpolationAlways},
                onChanged: (v) => _save(p.copyWith(interpolationThreshold: v)),
              ),
            ],
            if (Host.isWindows) ...[
              SettingToggleRow(title: l10n.beamSimulator, subtitle: l10n.beamSimulatorHint,
                  value: p.beamSimulator, onChanged: (v) => _save(p.copyWith(beamSimulator: v))),
              if (p.beamSimulator) ...[
                SettingChoiceRow<double>(
                  title: l10n.beamGain,
                  subtitle: l10n.beamGainHint,
                  value: p.beamGain,
                  options: {for (final v in const [0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0]) v: '${(v * 100).round()}%'},
                  onChanged: (v) => _save(p.copyWith(beamGain: v)),
                ),
                SettingChoiceRow<bool>(
                  title: l10n.beamDirection,
                  value: p.beamReverse,
                  options: {false: l10n.beamTopDown, true: l10n.beamBottomUp},
                  onChanged: (v) => _save(p.copyWith(beamReverse: v)),
                ),
              ],
            ],
            if (Host.isWindows)
              SettingChoiceRow<String>(
                title: l10n.videoRenderer,
                value: p.videoOutput, enabled: !p.confOnly,
                options: {'gpu-next': l10n.videoRendererNext, 'gpu': l10n.videoRendererOld},
                onChanged: (v) => _save(p.copyWith(videoOutput: v)),
              ),
            if (Host.isDesktop) ...[
              SettingHeader(l10n.displayTarget),
              _AdvancedIntro(l10n.displayTargetHint),
              SettingChoiceRow<String>(
                title: l10n.targetPrimaries,
                value: p.targetPrim, enabled: !p.confOnly,
                options: {
                  'auto': l10n.targetAuto,
                  'bt.709': 'BT.709 / sRGB',
                  'dci-p3': 'DCI-P3',
                  'display-p3': 'Display P3',
                  'bt.2020': 'BT.2020',
                  'adobe': 'Adobe RGB',
                },
                onChanged: (v) => _save(p.copyWith(targetPrim: v)),
              ),
              SettingChoiceRow<String>(
                title: l10n.targetTransfer,
                value: p.targetTrc, enabled: !p.confOnly,
                options: {
                  'auto': l10n.targetAuto,
                  'bt.1886': 'BT.1886',
                  'srgb': 'sRGB',
                  'gamma2.2': 'Gamma 2.2',
                  'gamma2.4': 'Gamma 2.4',
                  'pq': 'PQ (HDR10)',
                  'hlg': 'HLG',
                },
                onChanged: (v) => _save(p.copyWith(targetTrc: v)),
              ),
              SettingChoiceRow<int>(
                title: l10n.targetPeak,
                subtitle: l10n.targetPeakHint,
                value: p.targetPeak, enabled: !p.confOnly,
                options: {0: l10n.targetAuto, for (final n in const [48, 100, 120, 150, 200, 300, 400, 600, 800, 1000, 1500, 2000, 4000]) n: '$n nits'},
                onChanged: (v) => _save(p.copyWith(targetPeak: v)),
              ),
            ],
            if (MpvConf.supported) ...[
              const SettingHeader('mpv.conf'),
              SettingActionRow(
                title: l10n.editMpvConf,
                icon: Icons.edit_note_rounded,
                onSelect: () async {
                  await MpvConf.edit();
                  if (context.mounted) showToast(context, l10n.mpvConfOpened);
                },
              ),
              SettingActionRow(title: l10n.openSettingsFolder, icon: Icons.folder_open_rounded, onSelect: MpvConf.openFolder),
              SettingToggleRow(title: l10n.useMpvConf, subtitle: l10n.useMpvConfHint,
                  value: p.useMpvConf, onChanged: (v) => _save(p.copyWith(useMpvConf: v))),
              SettingToggleRow(title: l10n.mpvConfOnly, subtitle: l10n.mpvConfOnlyHint,
                  value: p.mpvConfOnly, enabled: p.useMpvConf, onChanged: (v) async {
                    if (v) await MpvConf.seed({...pictureOptions(p, linux: Host.isLinux), ...audioOptions(p, linux: Host.isLinux)});
                    await _save(p.copyWith(mpvConfOnly: v));
                  }),
            ],
          ]),
        ),
      ),
    );
  }
}

class _LogsSentDialog extends StatelessWidget {
  const _LogsSentDialog({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Dialog(
      backgroundColor: Zc.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Zs.radiusLarge)),
      child: SizedBox(
        width: 760,
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: FocusZone(
            debugLabel: 'logs-sent',
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.check_circle_rounded, size: 48, color: Zc.success),
                const SizedBox(width: 24),
                Expanded(child: Text(l10n.sendLogsDoneTitle, style: Zt.headline.copyWith(fontSize: 40))),
              ]),
              const SizedBox(height: 20),
              Text(l10n.sendLogsDoneBody, style: Zt.body),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                decoration: BoxDecoration(color: Zc.surfaceTop, borderRadius: BorderRadius.circular(16)),
                child: Text(id, style: Zt.display.copyWith(fontSize: 52, letterSpacing: 8)),
              ),
              const SizedBox(height: 36),
              TvButton(
                label: l10n.close,
                icon: Icons.check_rounded,
                primary: true,
                autofocus: true,
                onSelect: () => Navigator.of(context).pop(),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
