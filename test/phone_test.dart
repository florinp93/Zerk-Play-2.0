import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/ui/core/phone.dart';
import 'package:zerk_play/ui/core/tv_scale.dart';

void main() {
  tearDown(() {
    Phone.handheld = false;
    Phone.on = false;
    Phone.portrait = false;
  });

  Future<Size> layout(WidgetTester tester, Size size) async {
    late Size seen;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery.fromView(
        view: tester.view,
        child: TvScale(child: LayoutBuilder(builder: (context, box) {
          seen = box.biggest;
          return const SizedBox();
        })),
      ),
    ));
    await tester.pump();
    return seen;
  }

  testWidgets('a phone uses the phone layout in both directions at the same scale', (tester) async {
    Phone.handheld = true;
    final portrait = await layout(tester, const Size(412, 915));
    expect(Phone.on, isTrue);
    expect(Phone.portrait, isTrue);
    final landscape = await layout(tester, const Size(915, 412));
    expect(Phone.on, isTrue);
    expect(Phone.portrait, isFalse);
    expect(landscape.width, closeTo(portrait.height, 1));
  });

  testWidgets('playback keeps the full player layout', (tester) async {
    Phone.handheld = true;
    Phone.playback.value = true;
    addTearDown(() => Phone.playback.value = false);
    await layout(tester, const Size(915, 412));
    expect(Phone.on, isFalse);
  });

  testWidgets('a TV keeps its own layout', (tester) async {
    final size = await layout(tester, const Size(960, 540));
    expect(Phone.on, isFalse);
    expect(size.width, closeTo(1920, 1));
  });
}
