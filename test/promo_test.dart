import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/promo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  group('promo config', () {
    test('parses the hub answer', () {
      final c = PromoConfig.fromJson({
        'enabled': true,
        'surfaces': {'locked': true, 'settings': false, 'home': true, 'moments': false, 'viewer': true},
        'trialDays': 14,
        'offer': {'percent': 40, 'plan': 'yearly', 'until': '2026-12-31', 'code': 'BETA40'},
      });
      expect(c.enabled, isTrue);
      expect(c.surfaces.settings, isFalse);
      expect(c.surfaces.moments, isFalse);
      expect(c.trialDays, 14);
      expect(c.offer!.percent, 40);
      expect(c.offer!.code, 'BETA40');
      expect(c.allows(PromoSrc.settingsCard, PromoRole.owner), isFalse);
      expect(c.allows(PromoSrc.momentSeerr, PromoRole.owner), isFalse);
      expect(c.allows(PromoSrc.lockedMyList, PromoRole.owner), isTrue);
    });

    test('missing or broken fields fall back to the defaults', () {
      for (final raw in [null, 'nope', 3, <String, Object?>{}]) {
        final c = PromoConfig.fromJson(raw);
        expect(c.enabled, isTrue);
        expect(c.trialDays, 7);
        expect(c.offer, isNull);
        expect(c.surfaces.locked && c.surfaces.settings && c.surfaces.home && c.surfaces.moments && c.surfaces.viewer, isTrue);
      }
      final c = PromoConfig.fromJson({'trialDays': 'x', 'surfaces': {'home': 'no'}, 'offer': {'percent': 10}});
      expect(c.trialDays, 7);
      expect(c.surfaces.home, isTrue);
      expect(c.offer, isNull);
    });

    test('disabled config allows nothing', () {
      final c = PromoConfig.fromJson({'enabled': false});
      for (final src in PromoSrc.values) {
        expect(c.allows(src, PromoRole.owner), isFalse);
        expect(c.allows(src, PromoRole.viewer), isFalse);
      }
    });

    test('viewers only see the locked features', () {
      const c = PromoConfig.defaults;
      expect(c.allows(PromoSrc.lockedTogether, PromoRole.viewer), isTrue);
      expect(c.allows(PromoSrc.settingsCard, PromoRole.viewer), isFalse);
      expect(c.allows(PromoSrc.homeCard, PromoRole.viewer), isFalse);
      expect(c.allows(PromoSrc.momentSecondDevice, PromoRole.viewer), isFalse);
      expect(PromoConfig.fromJson({'surfaces': {'viewer': false}}).allows(PromoSrc.lockedTogether, PromoRole.viewer), isFalse);
    });

    test('the offer ends after its last day', () {
      final c = PromoConfig.fromJson({'offer': {'percent': 40, 'plan': 'yearly', 'until': '2026-12-31'}});
      expect(c.offerOn(DateTime(2026, 12, 31, 23, 59)), isNotNull);
      expect(c.offerOn(DateTime(2027, 1, 1)), isNull);
    });

    test('the cache keeps an answer for 24 hours', () {
      final at = DateTime(2026, 12, 4, 10);
      final cache = PromoCache.fromJson(PromoCache(PromoConfig.fromJson({'trialDays': 3}), at).toJson())!;
      expect(cache.config.trialDays, 3);
      expect(cache.freshAt(at.add(const Duration(hours: 23))), isTrue);
      expect(cache.freshAt(at.add(const Duration(hours: 24))), isFalse);
    });

    test('pair status answers', () {
      expect(PairStatus.parse(200, {'status': 'pending'}), isA<PairPending>());
      expect((PairStatus.parse(200, {'status': 'linked', 'code': 'ABCD-1234'}) as PairLinked).code, 'ABCD-1234');
      expect(PairStatus.parse(404, {'code': 'expired'}), isA<PairExpired>());
      expect(PairStatus.parse(200, {'status': 'linked'}), isA<PairFailed>());
      expect(PairStatus.parse(429, null), isA<PairFailed>());
      final session = PairSession.fromJson(
          {'pair': 'K7Q2MX', 'url': 'https://zerk.digital/pair/K7Q2MX', 'expires': '2026-12-04T10:30:00Z'}, PromoSrc.homeCard)!;
      expect(session.usableAt(DateTime.utc(2026, 12, 4, 10, 20)), isTrue);
      expect(session.usableAt(DateTime.utc(2026, 12, 4, 10, 29)), isFalse);
    });
  });

  group('prompt budget', () {
    late DateTime now;
    late PromoBudget budget;
    setUp(() {
      now = DateTime(2026, 12, 1, 12);
      budget = PromoBudget(clock: () => now);
    });

    test('the Home card shows on the first launch, then waits like everything else', () {
      expect(budget.canInterrupt(PromoSrc.homeCard), isTrue);
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isFalse);
      budget.markShown(PromoSrc.homeCard);
      expect(budget.canInterrupt(PromoSrc.homeCard), isFalse);
    });

    test('other prompts wait for the first 3 days', () {
      budget.markShown(PromoSrc.homeCard);
      budget.lastPrompt = null;
      now = now.add(const Duration(days: 2, hours: 23));
      expect(budget.canInterrupt(PromoSrc.homeCard), isFalse);
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isFalse);
      now = now.add(const Duration(hours: 1));
      expect(budget.canInterrupt(PromoSrc.homeCard), isTrue);
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isTrue);
    });

    test('at most one interruptive prompt per 14 days, shared between surfaces', () {
      now = now.add(const Duration(days: 4));
      budget.markShown(PromoSrc.homeCard);
      expect(budget.canInterrupt(PromoSrc.homeCard), isFalse);
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isFalse);
      now = now.add(const Duration(days: 13));
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isFalse);
      now = now.add(const Duration(days: 1));
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isTrue);
      expect(budget.canInterrupt(PromoSrc.homeCard), isTrue);
    });

    test('never while busy, and the always-available surfaces never use the budget', () {
      now = now.add(const Duration(days: 4));
      expect(budget.canInterrupt(PromoSrc.homeCard, busy: true), isFalse);
      expect(budget.canInterrupt(PromoSrc.settingsCard), isFalse);
      expect(budget.canInterrupt(PromoSrc.lockedTogether), isFalse);
    });

    test('moments show once', () {
      now = now.add(const Duration(days: 4));
      budget.queue(PromoSrc.momentSeerr);
      expect(budget.queued, [PromoSrc.momentSeerr]);
      budget.markShown(PromoSrc.momentSeerr);
      expect(budget.queued, isEmpty);
      now = now.add(const Duration(days: 60));
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isFalse);
      budget.queue(PromoSrc.momentSeerr);
      expect(budget.queued, isEmpty);
    });

    test('not now snoozes the surface for 30 days', () {
      now = now.add(const Duration(days: 4));
      budget.markShown(PromoSrc.homeCard);
      budget.notNow(PromoSrc.homeCard);
      now = now.add(const Duration(days: 20));
      expect(budget.canInterrupt(PromoSrc.homeCard), isFalse);
      expect(budget.canInterrupt(PromoSrc.momentSeerr), isTrue);
      now = now.add(const Duration(days: 10));
      expect(budget.canInterrupt(PromoSrc.homeCard), isTrue);
    });

    test("don't show again is per surface", () {
      now = now.add(const Duration(days: 4));
      budget.neverAgain(PromoSrc.homeCard);
      now = now.add(const Duration(days: 400));
      expect(budget.canInterrupt(PromoSrc.homeCard), isFalse);
      expect(budget.canInterrupt(PromoSrc.momentSecondDevice), isTrue);
    });

    test('everything interruptive stops after 3 dismissals', () {
      now = now.add(const Duration(days: 4));
      budget.dismiss(PromoSrc.momentSeerr);
      budget.notNow(PromoSrc.homeCard);
      expect(budget.canInterrupt(PromoSrc.momentSecondDevice), isTrue);
      budget.dismiss(PromoSrc.momentSecondDevice);
      now = now.add(const Duration(days: 400));
      for (final src in PromoSrc.values) {
        expect(budget.canInterrupt(src), isFalse);
      }
    });

    test('survives a save and load', () {
      now = now.add(const Duration(days: 5));
      budget
        ..markShown(PromoSrc.momentSeerr)
        ..notNow(PromoSrc.homeCard)
        ..neverAgain(PromoSrc.momentSecondDevice)
        ..queue(PromoSrc.momentSecondDevice);
      final copy = PromoBudget.fromJson(jsonDecode(jsonEncode(budget.toJson())), () => now);
      expect(copy.firstUse, budget.firstUse);
      expect(copy.lastPrompt, budget.lastPrompt);
      expect(copy.dismissals, 2);
      expect(copy.never, {'moment-second-device'});
      expect(copy.shown, {'moment-seerr'});
      expect(copy.snoozed['home-card'], budget.snoozed['home-card']);
      expect(copy.queued, isEmpty);
    });
  });

  group('promo service', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('fetches the config, caches it for a day, and falls back to defaults when the hub is down', () async {
      var hits = 0;
      var up = true;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        hits++;
        r.response.statusCode = up ? 200 : 500;
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode({'enabled': true, 'trialDays': 10, 'surfaces': {'home': false}}));
        await r.response.close();
      });
      var now = DateTime(2026, 12, 4, 9);
      final hub = 'http://127.0.0.1:${server.port}';
      final promo = Promo(hub: hub, clock: () => now);
      await promo.ensureFresh();
      expect(hits, 1);
      expect(promo.config.trialDays, 10);
      expect(promo.config.surfaces.home, isFalse);

      now = now.add(const Duration(hours: 5));
      final again = Promo(hub: hub, clock: () => now);
      await again.ensureFresh();
      expect(hits, 1);
      expect(again.config.trialDays, 10);

      up = false;
      now = now.add(const Duration(hours: 20));
      final stale = Promo(hub: hub, clock: () => now);
      await stale.ensureFresh();
      expect(hits, 2);
      expect(stale.config.trialDays, 7);
      expect(stale.config.surfaces.home, isTrue);
      await server.close(force: true);
    });

    test('queued moments wait for the budget and then show once', () async {
      var now = DateTime(2026, 12, 1);
      final promo = Promo(hub: 'http://127.0.0.1:9', clock: () => now);
      await promo.load();
      await promo.queue(PromoSrc.momentSeerr);
      expect(promo.offerMoment(), isFalse);
      now = now.add(const Duration(days: 3));
      expect(promo.offerMoment(busy: true), isFalse);
      expect(promo.offerMoment(), isTrue);
      expect(promo.moment.value, PromoSrc.momentSeerr);
      promo.moment.value = null;
      now = now.add(const Duration(days: 30));
      expect(promo.offerMoment(), isFalse);
    });
  });
}
