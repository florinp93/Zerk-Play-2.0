import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart' show MenuLayout;
import '../../data/seerr_api.dart';
import '../../data/library_model.dart' show LibraryKind;
import '../../l10n/l10n.dart';
import '../../playback/mpv/mpv_backend.dart';
import '../../playback/interface_refresh.dart';
import '../../playback/player_backend.dart';
import '../../playback/player_settings.dart';
import '../../ui/core/input_mode.dart';
import '../../ui/core/navigation.dart';
import '../../ui/focus/focus_zone.dart';
import '../../ui/pages/channel_page.dart';
import '../../ui/pages/folders_page.dart';
import '../../ui/pages/home_page.dart';
import '../../ui/pages/home_rows_page.dart';
import '../../ui/pages/library_page.dart';
import '../../ui/pages/routes.dart';
import '../../ui/widgets/exit_app.dart';
import '../../ui/widgets/phone_remote_panel.dart';
import '../../ui/widgets/screensaver.dart';
import '../../ui/shell/shell.dart';
import '../windows/native_window.dart';
import '../windows/steady_frames.dart';
import '../windows/vrr_preference.dart';

abstract final class DevScript {
  static final boundary = GlobalKey(debugLabel: 'dev-shot');
  static MpvBackend? _test;

  static Future<void> run(String scriptPath, NavigatorState? Function() navigator) async {
    final file = File(scriptPath);
    final outDir = file.parent.path;
    final lines = file.readAsLinesSync().map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('#'));
    debugPrint('[script] $scriptPath: waiting for Home');
    while (HomePage.firstLoad.value) {
      await _wait(200);
    }
    await _wait(1500);
    InputMode.useDpad();
    for (final line in lines) {
      final parts = line.split(RegExp(r'\s+'));
      final arg = parts.length > 1 ? parts[1] : '';
      debugPrint('[script] $line');
      switch (parts.first) {
        case 'wait':
          await _wait(int.tryParse(arg) ?? 1000);
        case 'awake':
          _awake();
          await _wait(300);
        case 'type':
          _awake();
          _type(line.substring(line.indexOf(' ') + 1));
          await _wait(600);
        case 'item' || 'person' || 'request' || 'channel' || 'library' || 'folders' || 'remote' || 'homerows' || 'anime':
          await _open(parts, navigator());
          await _wait(1500);
        case 'key':
          final times = parts.length > 2 ? int.tryParse(parts[2]) ?? 1 : 1;
          for (var i = 0; i < times; i++) {
            _awake();
            _key(arg, navigator);
            await _wait(250);
          }
        case 'tab':
          final tab = ShellTab.values.where((t) => t.name == arg).firstOrNull;
          if (tab != null) Shell.go(tab);
          await _wait(800);
        case 'screen':
          PlayerSettings.screen.value = (
            scope: double.tryParse(arg) ?? 0,
            anamorphic: parts.length > 2 ? double.tryParse(parts[2]) ?? 1 : 1,
          );
          await _wait(600);
        case 'playtest':
          final nav = navigator();
          if (nav == null) break;
          final shape = PlayerSettings.screen.value;
          final settings = PlayerSettings(
            scopeScreen: shape.scope,
            anamorphic: shape.anamorphic,
            deinterlacer: parts.length > 2 ? parts[2] : 'auto',
            rtxSuperResolution: parts.length > 3 && parts[3].contains('vsr'),
            rtxVideoHdr: parts.length > 3 && parts[3].contains('rtxhdr'),
          );
          final player = _test = MpvBackend(navigator: nav, settings: settings, l10n: lookupL10n(const Locale('en')));
          await player.open();
          player.events.listen((e) {
            if (e is PlayerOsdEvent && e.name == 'bars') debugPrint('[script] bars ${e.arg}');
          });
          player.osd('config', {'scope': shape.scope, 'anamorphic': shape.anamorphic, 'autoCrop': true});
          player.osd('state', {'phase': 'loading', 'title': 'Test clip', 'subtitle': ''});
          player.load(arg.isEmpty || arg == '-'
              ? Uri.parse('https://storage.googleapis.com/exoplayer-test-media-0/BigBuckBunny_320x180.mp4')
              : arg.startsWith('http') ? Uri.parse(arg) : Uri.file(arg));
          await _wait(2500);
          player.osd('state', {'phase': 'playing', 'title': 'Test clip', 'subtitle': ''});
          player.osd('crop', {'crop': 0, 'interval': 2});
        case 'stoptest':
          await _test?.close();
          _test = null;
        case 'pacing':
          SteadyFrames.setEnabled(arg == 'on');
          await _wait(800);
        case 'vrrpref':
          if (arg == 'on' || arg == 'off') VrrPreference.apply(arg == 'off');
          debugPrint('[vrr] preference now "${VrrPreference.read() ?? ''}"');
        case 'hz':
          InterfaceRefresh.setTarget(int.tryParse(arg) ?? 0);
          await _wait(800);
        case 'fullscreen':
          await NativeWindow.toggleFullScreen();
          await _wait(800);
        case 'screensaver':
          if (arg == 'off') {
            ScreensaverHost.debugHide();
          } else {
            ScreensaverHost.debugShow(promoPreview: arg == 'promo');
          }
          await _wait(1500);
        case 'pointer':
          InputMode.pointer.value = arg != 'off';
          await _wait(400);
        case 'menu':
          final nav = navigator();
          final layout = MenuLayout.values.asNameMap()[arg];
          if (nav != null && nav.mounted && layout != null) {
            final services = AppServicesScope.read(nav.context);
            services.updateSettings(services.settings.copyWith(menuLayout: layout));
          }
          await _wait(800);
        case 'focus':
          final focus = FocusManager.instance.primaryFocus;
          debugPrint('[script] focus: ${focus?.debugLabel ?? focus?.context?.widget.runtimeType ?? 'none'}');
        case 'events':
          final nav = navigator();
          if (nav != null && nav.mounted) {
            AppServicesScope.read(nav.context).showTestEvents(jsonDecode(File(arg).readAsStringSync()));
          }
          await _wait(1500);
        case 'shot':
          await _shot('$outDir${Platform.pathSeparator}$arg.png');
        case 'close':
          debugPrint('[script] close ${DateTime.now().millisecondsSinceEpoch}');
          await exitApp();
        case 'quit':
          exit(0);
      }
    }
  }

  static void _awake() {
    if (FocusManager.instance.primaryFocus is! FocusScopeNode) return;
    ui.channelBuffers.push(
        SystemChannels.lifecycle.name, const StringCodec().encodeMessage('AppLifecycleState.resumed'), (_) {});
  }

  static void _type(String text) {
    final field = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
    if (field == null) {
      debugPrint('[script] no text field focused');
      return;
    }
    field.userUpdateTextEditingValue(
        TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)), SelectionChangedCause.keyboard);
  }

  static Future<void> _open(List<String> parts, NavigatorState? nav) async {
    if (nav == null || !nav.mounted) return;
    final services = AppServicesScope.read(nav.context);
    final arg = parts.length > 1 ? parts[1] : '';
    try {
      switch (parts.first) {
        case 'item':
          final item = await services.catalog.item(arg);
          if (nav.mounted) openItem(nav.context, item);
        case 'person':
          final people = (await services.catalog.item(arg)).people;
          final index = parts.length > 2 ? int.parse(parts[2]) : 0;
          if (index < people.length && nav.mounted) openPerson(nav.context, people[index]);
        case 'request':
          final type = arg == 'tv' ? SeerrMediaType.tv : SeerrMediaType.movie;
          final media = await services.seerr?.details(int.parse(parts[2]), type);
          if (media != null && nav.mounted) openRequest(nav.context, media);
        case 'channel':
          final channel = await services.embyLiveTv.channel(arg);
          if (channel != null && nav.mounted) openChannel(nav.context, channel);
        case 'library':
          final library = (await services.libraries()).where((l) => l.id == arg).firstOrNull;
          if (library != null && nav.mounted) openLibrary(nav.context, library);
        case 'folders':
          final library = (await services.libraries()).where((l) => l.id == arg).firstOrNull;
          if (library != null && nav.mounted) openFolders(nav.context, library.id, library.name);
        case 'anime':
          final types = switch (arg) {
            'series' => const ['Series'],
            'films' => const ['Movie'],
            _ => null,
          };
          unawaited(nav.push(tvRoute<void>(LibraryPage(kind: LibraryKind.anime, types: types), name: 'anime:$arg')));
        case 'remote':
          unawaited(showPhoneRemoteDialog(nav.context));
        case 'homerows':
          unawaited(nav.push(tvRoute<void>(const HomeRowsPage(), name: 'settings/home-rows')));
      }
    } catch (e) {
      debugPrint('[script] ${parts.first} failed: $e');
    }
  }

  static void _key(String name, NavigatorState? Function() navigator) {
    switch (name) {
      case 'right':
        if (!_press(PhysicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowRight)) ZoneNavigator.move(TraversalDirection.right);
      case 'left':
        if (!_press(PhysicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowLeft)) ZoneNavigator.move(TraversalDirection.left);
      case 'up':
        if (!_press(PhysicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowUp)) ZoneNavigator.move(TraversalDirection.up);
      case 'down':
        if (!_press(PhysicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowDown)) ZoneNavigator.move(TraversalDirection.down);
      case 'ok':
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus == null) break;
        if (Actions.maybeFind<ActivateIntent>(focus) != null) {
          Actions.maybeInvoke(focus, const ActivateIntent());
          break;
        }
        _press(PhysicalKeyboardKey.select, LogicalKeyboardKey.select);
      case 'back':
        navigator()?.maybePop();
    }
  }

  static bool _press(PhysicalKeyboardKey physical, LogicalKeyboardKey logical) {
    final stamp = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);
    var handled = false;
    for (final event in [
      KeyDownEvent(physicalKey: physical, logicalKey: logical, timeStamp: stamp),
      KeyUpEvent(physicalKey: physical, logicalKey: logical, timeStamp: stamp),
    ]) {
      for (FocusNode? n = FocusManager.instance.primaryFocus; n != null; n = n.parent) {
        if ((n.onKeyEvent?.call(n, event) ?? KeyEventResult.ignored) != KeyEventResult.ignored) {
          if (event is KeyDownEvent) handled = true;
          break;
        }
      }
    }
    return handled;
  }

  static Future<void> _shot(String path) async {
    await WidgetsBinding.instance.endOfFrame;
    final render = boundary.currentContext?.findRenderObject();
    if (render is! RenderRepaintBoundary) {
      debugPrint('[script] no boundary to capture');
      return;
    }
    final image = await render.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return;
    File(path).writeAsBytesSync(bytes.buffer.asUint8List());
    debugPrint('[script] saved $path');
  }

  static Future<void> _wait(int ms) => Future.delayed(Duration(milliseconds: ms));
}
