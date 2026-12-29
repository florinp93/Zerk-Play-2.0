import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/ui/core/ui_sounds.dart';
import 'package:zerk_play/ui/widgets/common.dart';

void main() {
  setUp(() => UiSounds.enabled = false);

  for (final width in [760.0, 900.0, 1000.0, 1100.0, 1250.0, 1400.0]) {
    testWidgets('buttons stay on their line whichever one has focus, at $width wide', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final nodes = [for (var i = 0; i < 8; i++) FocusNode()];
      TvButton button(int i, String label, {bool collapsed = false, bool primary = false}) => TvButton(
          key: ValueKey(i), focusNode: nodes[i], label: label, icon: Icons.star, collapsed: collapsed, primary: primary, onSelect: () {});
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: TitleActions(spacing: 14, runSpacing: 18, children: [
                button(0, 'Play', primary: true),
                button(1, 'From the beginning', collapsed: true),
                button(2, '2160p Dolby Vision Remux Atmos'),
                const SizedBox.shrink(),
                button(3, 'Watch together with friends', collapsed: true),
                button(4, 'Trailer', collapsed: true),
                button(5, 'Mark watched'),
                button(6, 'Favorite', collapsed: true),
                button(7, 'Report a problem', collapsed: true),
              ]),
            ),
          ),
        ),
      ));
      List<double> lines() => [for (var i = 0; i < 8; i++) tester.getCenter(find.byKey(ValueKey(i))).dy];
      final start = lines();
      for (var i = 0; i < 8; i++) {
        nodes[i].requestFocus();
        for (var step = 0; step < 6; step++) {
          await tester.pump(const Duration(milliseconds: 60));
          expect(lines(), start);
        }
        await tester.pumpAndSettle();
        expect(lines(), start);
        for (var b = 0; b < 8; b++) {
          expect(tester.getTopRight(find.byKey(ValueKey(b))).dx, lessThanOrEqualTo(width + 0.5));
        }
      }
      for (final n in nodes) {
        n.dispose();
      }
    });
  }
}
