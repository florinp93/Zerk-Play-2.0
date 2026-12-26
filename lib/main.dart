import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app_services.dart';
import 'core/frame_rate_limit.dart';
import 'core/host.dart';
import 'core/log/app_log.dart';
import 'core/log/dev_script.dart';
import 'core/log/perf_bench.dart';
import 'playback/interface_refresh.dart';
import 'playback/kept_display.dart';
import 'playback/media3/media3_smoke.dart';
import 'playback/mpv/mpv_backend.dart';
import 'playback/player_settings.dart';
import 'playback/player_smoke.dart';
import 'playback/trailer/trailer_player.dart';
import 'core/windows/native_window.dart';
import 'core/windows/window_placement.dart';
import 'l10n/l10n.dart';
import 'ui/core/gamepad.dart';
import 'ui/core/input_mode.dart';
import 'ui/core/navigation.dart';
import 'ui/core/playback_launcher.dart';
import 'ui/core/pointer_scrollbars.dart';
import 'ui/core/screen_shape.dart';
import 'ui/core/system_keyboard.dart';
import 'ui/core/phone_orientation.dart';
import 'ui/core/tv_scale.dart';
import 'ui/core/ui_sounds.dart';
import 'ui/focus/focus_zone.dart';
import 'ui/pages/onboarding_page.dart';
import 'ui/pages/sign_in_page.dart';
import 'ui/shell/shell.dart';
import 'ui/widgets/screensaver.dart';
import 'ui/widgets/window_controls.dart';
import 'ui/theme/tokens.dart';

Future<void> main(List<String> args) async {
  ZerkBinding.ensureInitialized();
  await AppLog.init();
  AppLog.watchFrames();
  WidgetsBinding.instance.addPostFrameCallback((_) => AppLog.mark('first frame'));
  if (Host.isWindows) await _initWindow();
  AppServices.mediaBusy = () => playbackActive || TrailerPlayer.playing;
  AppServices.onAccent = (accent) => Zc.applyAccent(accent == null ? null : Color(accent));
  final services = await AppServices.create();
  await PlayerSettings.load();
  if (Host.isWindows) await WindowPlacement.restore(services.settings.monitor);
  if (Host.isWindows) await NativeWindow.fitToWorkArea();
  if (Host.isDesktop && services.settings.startFullScreen) {
    debugPrint('[app] starting in full screen');
    await NativeWindow.setFullScreen(true);
  }
  unawaited(UiSounds.load());
  Gamepad.start();
  SystemBack.install();
  SystemKeyboard.install();
  final tabArg = args.where((a) => a.startsWith('--tab=')).map((a) => a.substring(6)).firstOrNull;
  final initialTab = ShellTab.values.where((t) => t.name == tabArg).firstOrNull ?? ShellTab.home;
  AppLog.mark('services ready');
  await PhoneOrientation.install();
  runApp(AppServicesScope(
    services: services,
    child: ZerkApp(
      initialTab: initialTab,
      bench: args.contains('--bench'),
      script: args.where((a) => a.startsWith('--script=')).map((a) => a.substring(9)).firstOrNull,
      playerSmoke: args.contains('--player-smoke'),
      trailerSmoke: args.contains('--trailer-smoke'),
    ),
  ));
}

Future<void> _initWindow() async {
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      title: 'Zerk Play',
      size: Size(1600, 900),
      minimumSize: Size(640, 360),
      center: true,
      backgroundColor: Zc.background,
    ),
    () async {
      await NativeWindow.fitToWorkArea();
      await windowManager.show();
      await windowManager.focus();
    },
  );
}

class ZerkApp extends StatefulWidget {
  const ZerkApp({
    super.key,
    this.initialTab = ShellTab.home,
    this.bench = false,
    this.script,
    this.playerSmoke = false,
    this.trailerSmoke = false,
  });

  final ShellTab initialTab;

  final bool bench;
  final String? script;

  final bool playerSmoke;

  final bool trailerSmoke;

  @override
  State<ZerkApp> createState() => _ZerkAppState();
}

class _ZerkAppState extends State<ZerkApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    Zc.accentChanged.addListener(_accentChanged);
    DoubleBack.navigator = _navigator;
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) => debugPrint('[app] lifecycle ${s.name}'),
      onResume: () {
        if (mounted) AppServicesScope.read(context).checkHub();
      },
      onExitRequested: () async {
        debugPrint('[app] exit requested');
        InterfaceRefresh.release();
        await WindowPlacement.remember();
        await KeptDisplay.restore();
        await AppLog.flush();
        return AppExitResponse.exit;
      },
    );
    final route = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
    if (Host.isAndroid && route.startsWith('/dev-player')) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => runMedia3Smoke(_navigator.currentState!, subtitleBackground: route == '/dev-player-box'),
      );
    }
    if (Host.isDesktop && widget.playerSmoke) {
      WidgetsBinding.instance.addPostFrameCallback((_) => runPlayerSmoke(MpvBackend(
            navigator: _navigator.currentState!,
            settings: const PlayerSettings(),
            l10n: lookupL10n(const Locale('en')),
          )));
    }
    if (widget.trailerSmoke) {
      WidgetsBinding.instance.addPostFrameCallback((_) => runTrailerSmoke(_navigator.currentState!));
    }
    if (widget.bench || route == '/dev-bench') {
      unawaited(PerfBench.run(() => _navigator.currentState, startup: true, janus: AppServicesScope.read(context).janus));
    }
    if (widget.script != null) unawaited(DevScript.run(widget.script!, () => _navigator.currentState));
  }

  void _accentChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void mark(Element e) {
        e.markNeedsBuild();
        e.visitChildren(mark);
      }
      setState(() {});
      (context as Element).visitChildren(mark);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void dispose() {
    Zc.accentChanged.removeListener(_accentChanged);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppServicesScope.of(context);
    final signedIn = services.isSignedIn;
    return MaterialApp(
      title: 'Zerk Play',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      scrollBehavior: const PointerScrollBehavior(),
      locale: Locale(services.settings.resolvedUiLanguage),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      navigatorKey: _navigator,
      navigatorObservers: [LogNavigatorObserver()],
      builder: (context, child) => InputModeDetector(
        child: ScreenShape(
          child: TvScale(
            textScale: services.settings.textSize.scale,
            interfaceScale: services.settings.interfaceScale,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.f11): () => unawaited(NativeWindow.toggleFullScreen()),
              },
              child: BackKeys(
                navigatorKey: _navigator,
                child: WindowControls(
                  child: RepaintBoundary(
                    key: DevScript.boundary,
                    child: ScreensaverHost(child: ZoneNavigation(child: child!)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      home: !signedIn
          ? const SignInPage()
          : !services.settings.onboarded
              ? const OnboardingPage(key: ValueKey('onboarding'))
              : Shell(key: ValueKey('shell-${services.serverEra}'), initialTab: widget.initialTab),
    );
  }
}
