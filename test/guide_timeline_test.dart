import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/ui/widgets/guide_timeline.dart';

void main() {
  test('the range cycles 2.5, 4 and 6 hours', () {
    expect([nextGuideWindow(150), nextGuideWindow(240), nextGuideWindow(360)], [240, 360, 150]);
  });

  test('panning stays inside the guide', () {
    final start = DateTime(2026, 1, 1, 12), end = DateTime(2026, 1, 2, 12);
    DateTime pan(DateTime from, int hours) =>
        panGuide(from, Duration(hours: hours), earliest: start, latest: end, window: const Duration(hours: 4));
    expect(pan(start, -1), start);
    expect(pan(start, 2), DateTime(2026, 1, 1, 14));
    expect(pan(start, 30), DateTime(2026, 1, 2, 8));
  });

  testWidgets('a sideways wheel pans and a normal wheel does not', (tester) async {
    var moved = 0;
    await tester.pumpWidget(GuidePan(onPan: (s) => moved += s, child: const ColoredBox(color: Colors.black, child: SizedBox.expand())));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(50, 50));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    expect(moved, 0);
    await tester.sendEventToBinding(mouse.scroll(const Offset(120, 0)));
    expect(moved, 2);
  });
}
