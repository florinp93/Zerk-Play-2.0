import 'dart:async';

import 'package:flutter/widgets.dart' show Locale;
import 'package:intl/date_symbol_data_http_request.dart';

import 'package:web/web.dart' as web;

import '../../lib/app/app_services.dart';
import '../../lib/core/host.dart';
import '../../lib/l10n/app_localizations.dart';
import '../../lib/playback/emby_playback_api.dart';
import '../../lib/ui/core/ui_sounds.dart';
import '../src/assets.dart';
import '../src/player/avplay.dart';
import '../src/player/tizen_profile.dart';
import '../src/shell.dart';
import '../src/tizen.dart';
import '../src/tv_log.dart';

Future<void> main() => TvLog.capture(_main);

Future<void> _main() async {
  if (AvPlay.available) EmbyPlaybackApi.profileOverride = buildTizenDeviceProfile;
  final agent = web.window.navigator.userAgent.toLowerCase();
  Host.webDeviceName = isTizenApp
      ? 'Samsung TV'
      : agent.contains('vidaa') || agent.contains('hisense')
          ? 'Hisense TV'
          : 'TV';
  AppServices.onAccent = _applyAccent;
  AppServices.mediaBusy = () => web.document.querySelector('.page.player') != null;
  final services = await AppServices.create();
  await initializeDateFormatting(services.settings.resolvedUiLanguage, asset('intl/').toString());
  unawaited(UiSounds.load());
  Shell(services, lookupL10n(Locale(services.settings.resolvedUiLanguage))).start();
}

void _applyAccent(int? accent) {
  final root = web.document.documentElement as web.HTMLElement?;
  if (root == null) return;
  if (accent == null) {
    for (final name in ['--accent', '--accent-rgb', '--accent-soft', '--accent-label']) {
      root.style.removeProperty(name);
    }
    return;
  }
  String mix(double t) {
    int c(int shift) => (((accent >> shift) & 0xFF) + (255 - ((accent >> shift) & 0xFF)) * t).round();
    return 'rgb(${c(16)}, ${c(8)}, ${c(0)})';
  }

  root.style
    ..setProperty('--accent', mix(0))
    ..setProperty('--accent-rgb', '${(accent >> 16) & 0xFF}, ${(accent >> 8) & 0xFF}, ${accent & 0xFF}')
    ..setProperty('--accent-soft', mix(0.23))
    ..setProperty('--accent-label', mix(0.5));
}
