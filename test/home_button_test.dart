import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/l10n/app_localizations.dart';
import 'package:zerk_play/ui/core/input_mode.dart';
import 'package:zerk_play/ui/core/navigation.dart';
import 'package:zerk_play/ui/core/ui_sounds.dart';
import 'package:zerk_play/ui/shell/shell.dart';

Widget _app(GlobalKey<NavigatorState> nav) => MaterialApp(
      navigatorKey: nav,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Text('shell'),
    );

void main() {
  setUp(() {
    UiSounds.enabled = false;
    InputMode.pointer.value = true;
  });

  tearDown(() {
    Shell.debugGo = null;
    InputMode.pointer.value = false;
  });

  testWidgets('Home closes every page and switches to the Home tab', (tester) async {
    final went = <ShellTab>[];
    Shell.debugGo = went.add;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(nav));
    nav.currentState!.push(tvRoute<void>(const Text('film')));
    await tester.pumpAndSettle();
    nav.currentState!.push(tvRoute<void>(const Text('collection')));
    await tester.pumpAndSettle();
    expect(find.text('collection'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.home_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('film'), findsNothing);
    expect(find.text('collection'), findsNothing);
    expect(find.text('shell'), findsOneWidget);
    expect(went, [ShellTab.home]);
  });

  testWidgets('pages shown before sign-in have no Home button', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(nav));
    nav.currentState!.push(tvRoute<void>(const Text('manual sign-in')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsNothing);
  });
}
