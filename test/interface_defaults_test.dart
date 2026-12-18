import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_settings.dart';
import 'package:zerk_play/app/hub_link.dart';
import 'package:zerk_play/app/interface_defaults.dart';

void main() {
  test('owner values apply to untouched options and follow later owner changes', () {
    var s = InterfaceDefaults.apply(const AppSettings(), {
      'posterSize': 'large',
      'roundCast': false,
      'seasonPosters': true,
      'spotlightSeconds': 12,
      'menuLayout': 'top',
    });
    expect(s.posterSize, PosterSize.large);
    expect(s.roundCast, false);
    expect(s.seasonPosters, true);
    expect(s.spotlightSeconds, 12);
    expect(s.menuLayout, MenuLayout.top);
    expect(s.hubInterface,
        {'posterSize': 'large', 'roundCast': false, 'seasonPosters': true, 'spotlightSeconds': 12, 'menuLayout': 'top'});

    s = InterfaceDefaults.apply(s, {'posterSize': 'small', 'roundCast': false, 'seasonPosters': true, 'spotlightSeconds': 12});
    expect(s.posterSize, PosterSize.small);
    expect(s.menuLayout, MenuLayout.side);
    expect(s.hubInterface.containsKey('menuLayout'), false);
  });

  test('a choice the user made in the app is never overridden', () {
    var s = InterfaceDefaults.apply(const AppSettings(), {'roundCast': false, 'heroSize': 'half'});
    s = s.copyWith(roundCast: true, heroSize: HeroSize.quarter);
    s = InterfaceDefaults.apply(s, {'roundCast': false, 'heroSize': 'off'});
    expect(s.roundCast, true);
    expect(s.heroSize, HeroSize.quarter);
    expect(s.hubInterface, isEmpty);

    final own = const AppSettings().copyWith(textSize: TextSize.large);
    expect(InterfaceDefaults.apply(own, {'textSize': 'small'}).textSize, TextSize.large);
  });

  test('values the app does not know are ignored', () {
    final s = InterfaceDefaults.apply(const AppSettings(), {
      'posterSize': 'enormous',
      'roundCast': 'no',
      'spotlightSeconds': 7,
      'screensaverMinutes': 5.0,
      'acceptInvalidCertificates': true,
    });
    expect(s.posterSize, PosterSize.medium);
    expect(s.roundCast, true);
    expect(s.spotlightSeconds, defaultSpotlightSeconds);
    expect(s.screensaverMinutes, 5);
    expect(s.acceptInvalidCertificates, false);
    expect(s.hubInterface, {'screensaverMinutes': 5});
  });

  test('unlinking or clearing returns followed options to the app defaults', () {
    var s = InterfaceDefaults.apply(const AppSettings(), {'collectionFrame': false, 'homeClock': true});
    s = s.copyWith(homeClock: false);
    s = InterfaceDefaults.apply(s, const {});
    expect(s.collectionFrame, true);
    expect(s.homeClock, false);
    expect(s.hubInterface, isEmpty);
  });

  test('the hub config carries interface defaults into applyTo', () {
    final config = HubConfig({
      'server': {'name': 'Zed', 'url': 'https://emby.example', 'kind': 'emby'},
      'hub': 'https://zerk.digital/s/abc/',
      'interface': {'seasonPosters': true, 'clockStyle': 'h24'},
    });
    final s = config.applyTo(const AppSettings());
    expect(s.seasonPosters, true);
    expect(s.clockStyle, ClockStyle.h24);
    expect(s.onboarded, true);
  });

  test('what the owner applied survives a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final s = InterfaceDefaults.apply(const AppSettings(), {'rowScrolling': 'edges', 'favoriteBadge': false});
    await s.save();
    final loaded = await AppSettings.load();
    expect(loaded.rowScrolling, RowScrolling.edges);
    expect(loaded.hubInterface, {'rowScrolling': 'edges', 'favoriteBadge': false});
    final later = InterfaceDefaults.apply(loaded, const {'rowScrolling': 'edges'});
    expect(later.favoriteBadge, true);
    expect(later.rowScrolling, RowScrolling.edges);
  });
}
