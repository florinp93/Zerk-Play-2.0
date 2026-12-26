import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_services.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/data/season_events.dart';
import 'package:zerk_play/l10n/l10n.dart';
import 'package:zerk_play/ui/core/tv_scale.dart';
import 'package:zerk_play/ui/focus/focus_zone.dart';
import 'package:zerk_play/ui/theme/tokens.dart';
import 'package:zerk_play/ui/widgets/common.dart';
import 'package:zerk_play/ui/widgets/event_panel.dart';

void main() {
  tearDown(() {
    Phone.handheld = false;
    Phone.on = false;
    Phone.portrait = false;
  });

  Future<void> show(WidgetTester t, Size size, {String language = 'en'}) async {
    Phone.handheld = true;
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final services = (await t.runAsync(AppServices.create))!;
    final films = [
      for (var i = 0; i < 6; i++) EmbyItem.fromJson({'Id': 'f$i', 'Name': 'Film $i', 'Type': 'Movie', 'ProductionYear': 2000 + i}),
    ];
    final content = EventContent(
      event: SeasonEvent(id: 'e', name: 'Winter', start: DateTime(2026, 12), end: DateTime(2027)),
      backdrop: null,
      target: null,
      rows: [(const EventRow(title: 'Films', source: 'titles'), films)],
    );
    await t.pumpWidget(AppServicesScope(
      services: services,
      child: MaterialApp(
        theme: buildTheme(),
        locale: Locale(language),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        builder: (_, child) => TvScale(child: ZoneNavigation(child: child!)),
        home: Material(
          child: SingleChildScrollView(child: EventPanel(content: content, onOpen: () {}, onOpenItem: (_) {})),
        ),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
    addTearDown(services.dispose);
  }

  Finder card(int i) => find.byWidgetPredicate((w) => w is Text && w.data == 'Film $i');

  testWidgets('portrait puts the cards under the buttons, inside the screen', (t) async {
    await show(t, const Size(412, 915));
    final buttons = [for (final e in find.byType(TvButton).evaluate()) t.getRect(find.byWidget(e.widget))];
    expect(buttons, hasLength(2));
    expect(buttons.every((b) => b.left >= 0 && b.right <= 412), isTrue);
    expect(t.getTopLeft(card(0).first).dy, greaterThan(buttons.last.bottom));
    expect(t.getRect(card(1).first).right, lessThan(412));
    expect(t.takeException(), isNull);
  });

  testWidgets('landscape keeps the cards beside the buttons', (t) async {
    await show(t, const Size(915, 412));
    final open = t.getRect(find.byType(TvButton).first);
    expect(t.getTopLeft(card(0).first).dx, greaterThan(open.right));
    expect(t.takeException(), isNull);
  });

  for (final language in ['en', 'de', 'es', 'fr', 'pl', 'ro', 'zh']) {
    testWidgets('portrait button labels are not cut off in $language', (t) async {
      await show(t, const Size(412, 915), language: language);
      for (final e in find.descendant(of: find.byType(TvButton), matching: find.byType(RichText)).evaluate()) {
        final text = e.renderObject;
        expect((text as dynamic).didExceedMaxLines, isFalse);
      }
      expect(t.takeException(), isNull);
    });
  }
}
