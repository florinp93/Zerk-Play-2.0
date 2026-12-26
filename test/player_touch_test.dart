import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/l10n/l10n.dart';
import 'package:zerk_play/playback/media3/osd_model.dart';
import 'package:zerk_play/playback/player_backend.dart';
import 'package:zerk_play/ui/core/input_mode.dart';
import 'package:zerk_play/ui/core/navigation.dart';
import 'package:zerk_play/ui/core/phone.dart';
import 'package:zerk_play/ui/core/tv_scale.dart';
import 'package:zerk_play/ui/focus/focus_zone.dart';
import 'package:zerk_play/ui/player/player_osd.dart';
import 'package:zerk_play/ui/widgets/common.dart';

void main() {
  final sent = <String>[];
  var installed = false;
  late ValueNotifier<PlayerState> state;
  late GlobalKey<NavigatorState> nav;
  late FocusNode under;

  Future<void> start(WidgetTester t) async {
    sent.clear();
    Phone.handheld = true;
    Phone.playback.value = true;
    InputMode.usePointer();
    state = ValueNotifier(const PlayerState(position: Duration(minutes: 5), duration: Duration(minutes: 50)));
    nav = GlobalKey<NavigatorState>();
    under = FocusNode();
    t.view.physicalSize = const Size(2400, 1080);
    t.view.devicePixelRatio = 2.625;
    addTearDown(() {
      t.view.reset();
      Phone.handheld = false;
      Phone.playback.value = false;
    });
    if (!installed) SystemBack.install();
    installed = true;
    await t.pumpWidget(MaterialApp(
      navigatorKey: nav,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      builder: (_, child) => InputModeDetector(
          child: TvScale(child: BackKeys(navigatorKey: nav, child: ZoneNavigation(child: child!)))),
      home: BackHandler(onBack: () => true, child: Focus(focusNode: under, child: const Scaffold())),
    ));
    final model = OsdModel(
      state: state,
      send: (name, [arg]) => sent.add(name),
      togglePause: () => state.value = PlayerState(
          position: state.value.position, duration: state.value.duration, paused: !state.value.paused),
      seekTo: (_) {},
      setAspect: (_) {},
      setSpeed: (_) {},
    )..phase = 'playing';
    nav.currentState!.push(PlayerOsdRoute(model: model));
    await t.pumpAndSettle();
  }

  Future<void> back(WidgetTester t) async {
    final data = const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute'));
    await t.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation', data, (_) {});
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('back ends playback with the controls hidden', (t) async {
    await start(t);
    await back(t);
    expect(sent, ['back']);
  });

  testWidgets('back ends playback with the controls showing', (t) async {
    await start(t);
    await t.tapAt(const Offset(450, 120));
    await t.pump(const Duration(milliseconds: 400));
    await back(t);
    expect(sent, ['back']);
  });

  testWidgets('back closes a panel first, then ends playback', (t) async {
    await start(t);
    await t.tapAt(const Offset(450, 120));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.widgetWithText(TvButton, 'Settings'));
    await t.pump(const Duration(milliseconds: 600));
    await back(t);
    expect(sent, isEmpty);
    await back(t);
    expect(sent, ['back']);
  });

  testWidgets('back ends playback when a page underneath took the focus', (t) async {
    await start(t);
    under.requestFocus();
    await t.pump();
    expect(under.hasPrimaryFocus, isTrue);
    await back(t);
    expect(sent, ['back']);
  });

  testWidgets('the first tap shows the controls, the second pauses', (t) async {
    await start(t);
    await t.tapAt(const Offset(450, 120));
    await t.pump(const Duration(milliseconds: 400));
    expect(state.value.paused, isFalse);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    await t.tapAt(const Offset(450, 120));
    await t.pump(const Duration(seconds: 8));
    expect(state.value.paused, isTrue);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first).opacity, 1);
    await t.tap(find.byIcon(Icons.play_arrow_rounded));
    await t.pump(const Duration(milliseconds: 400));
    expect(state.value.paused, isFalse);
  });
}
