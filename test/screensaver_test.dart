import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_settings.dart';
import 'package:zerk_play/app/promo_rules.dart';
import 'package:zerk_play/app/screensaver_rules.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/data/screensaver_feed.dart';

EmbyItem _item(String id, {bool backdrop = true}) => EmbyItem.fromJson({
      'Id': id,
      'Name': 'Title $id',
      'Type': 'Movie',
      'BackdropImageTags': backdrop ? ['tag$id'] : <String>[],
    });

void main() {
  group('screensaverAllowed', () {
    bool allowed({
      bool overPlayer = true,
      bool playerOpen = false,
      bool audio = false,
      bool paused = false,
      bool trailer = false,
    }) =>
        screensaverAllowed(overPlayer: overPlayer, playerOpen: playerOpen, audio: audio, paused: paused, trailer: trailer);

    test('runs when nothing plays', () => expect(allowed(), isTrue));
    test('never during video playback', () => expect(allowed(playerOpen: true), isFalse));
    test('over a paused video', () => expect(allowed(playerOpen: true, paused: true), isTrue));
    test('while music plays', () => expect(allowed(playerOpen: true, audio: true), isTrue));
    test('not while a trailer plays', () => expect(allowed(trailer: true), isFalse));
    test('never over the desktop player window', () {
      expect(allowed(overPlayer: false, playerOpen: true, paused: true), isFalse);
      expect(allowed(overPlayer: false, playerOpen: true, audio: true), isFalse);
      expect(allowed(overPlayer: false), isTrue);
    });
  });

  test('delay from minutes', () {
    expect(screensaverDelay(0), isNull);
    expect(screensaverDelay(5), const Duration(minutes: 5));
  });

  group('IdleWatch', () {
    testWidgets('starts after the delay and input resets the timer', (tester) async {
      final watch = IdleWatch(allowed: () => true)..delay = const Duration(minutes: 2);
      await tester.pump(const Duration(seconds: 90));
      watch.input();
      await tester.pump(const Duration(seconds: 90));
      expect(watch.active, isFalse);
      await tester.pump(const Duration(seconds: 31));
      expect(watch.active, isTrue);
      watch.input();
      expect(watch.active, isFalse);
      await tester.pump(const Duration(minutes: 2));
      expect(watch.active, isTrue);
      watch.delay = null;
      expect(watch.active, isFalse);
      watch.dispose();
    });

    testWidgets('counts from the end of playback and closes when playback resumes', (tester) async {
      var ok = false;
      final watch = IdleWatch(allowed: () => ok, recheck: const Duration(seconds: 15))
        ..delay = const Duration(minutes: 1);
      await tester.pump(const Duration(minutes: 3));
      expect(watch.active, isFalse);
      ok = true;
      await tester.pump(const Duration(seconds: 15));
      expect(watch.active, isFalse);
      await tester.pump(const Duration(seconds: 59));
      expect(watch.active, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(watch.active, isTrue);
      ok = false;
      await tester.pump(const Duration(seconds: 3));
      expect(watch.active, isFalse);
      watch.dispose();
    });

    testWidgets('off never starts', (tester) async {
      final watch = IdleWatch(allowed: () => true);
      await tester.pump(const Duration(hours: 2));
      expect(watch.active, isFalse);
      expect(watch.holdAwake, isFalse);
      watch.dispose();
    });

    testWidgets('hands the screen back to the system after a while', (tester) async {
      final watch = IdleWatch(allowed: () => true, handBack: const Duration(minutes: 30))
        ..delay = const Duration(minutes: 1);
      expect(watch.holdAwake, isTrue);
      await tester.pump(const Duration(minutes: 1));
      expect(watch.active, isTrue);
      await tester.pump(const Duration(minutes: 30));
      expect(watch.active, isTrue);
      expect(watch.holdAwake, isFalse);
      watch.input();
      expect(watch.holdAwake, isTrue);
      watch.dispose();
    });
  });

  group('ScreensaverFeed', () {
    test('skips items without backdrops and pages in more', () async {
      var calls = 0;
      final feed = ScreensaverFeed(
        (limit) async {
          calls++;
          return [for (var i = 0; i < limit; i++) _item('${calls * 10 + i}', backdrop: i != 1)];
        },
        usable: (i) => i.backdropImageTags.isNotEmpty,
        batch: 4,
        lowWater: 1,
      );
      final first = await feed.next();
      expect(first?.id, '10');
      expect(feed.length, 3);
      await feed.next();
      expect(calls, 1);
      await feed.next();
      expect(calls, 2);
      expect(feed.length, 6);
      expect({for (var i = 0; i < 5; i++) (await feed.next())!.id}.contains('11'), isFalse);
    });

    test('loops once the library has nothing new', () async {
      final feed = ScreensaverFeed((limit) async => [_item('a'), _item('b')], usable: (_) => true, lowWater: 0);
      final ids = [for (var i = 0; i < 5; i++) (await feed.next())!.id];
      expect(ids, ['a', 'b', 'a', 'b', 'a']);
      expect(feed.exhausted, isTrue);
    });

    test('empty library gives nothing', () async {
      final feed = ScreensaverFeed((limit) async => const [], usable: (_) => true);
      expect(await feed.next(), isNull);
    });
  });

  group('settings', () {
    test('default, round trip and bad values', () async {
      SharedPreferences.setMockInitialValues({});
      await const AppSettings(screensaverMinutes: 15).save();
      expect((await AppSettings.load()).screensaverMinutes, 15);
      SharedPreferences.setMockInitialValues({'app.settings.v2': jsonEncode({'screensaverMinutes': 7})});
      expect((await AppSettings.load()).screensaverMinutes, defaultScreensaverMinutes);
      SharedPreferences.setMockInitialValues({'app.settings.v2': jsonEncode({'screensaverMinutes': 0})});
      expect((await AppSettings.load()).screensaverMinutes, 0);
      expect(screensaverChoices, contains(defaultScreensaverMinutes));
    });
  });

  group('promo banner', () {
    test('owner only, follows the Home surface', () {
      const config = PromoConfig();
      expect(config.allows(PromoSrc.screensaver, PromoRole.owner), isTrue);
      expect(config.allows(PromoSrc.screensaver, PromoRole.viewer), isFalse);
      expect(const PromoConfig(surfaces: PromoSurfaces(home: false)).allows(PromoSrc.screensaver, PromoRole.owner),
          isFalse);
      expect(const PromoConfig(enabled: false).allows(PromoSrc.screensaver, PromoRole.owner), isFalse);
      expect(PromoSrc.screensaver.interrupts, isFalse);
    });

    test('hidden after the owner turned the Home card off', () {
      final now = DateTime(2026, 12, 6);
      final budget = PromoBudget(clock: () => now);
      expect(budget.showsQuietly(PromoSrc.screensaver), isTrue);
      budget.neverAgain(PromoSrc.homeCard);
      expect(budget.showsQuietly(PromoSrc.screensaver), isFalse);
      final tired = PromoBudget(clock: () => now, dismissals: PromoBudget.maxDismissals);
      expect(tired.showsQuietly(PromoSrc.screensaver), isFalse);
    });
  });
}
