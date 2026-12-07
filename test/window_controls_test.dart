import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/windows/native_window.dart';
import 'package:zerk_play/l10n/app_localizations.dart';
import 'package:zerk_play/ui/core/input_mode.dart';
import 'package:zerk_play/ui/widgets/window_controls.dart';

void main() {
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    InputMode.pointer.value = true;
    NativeWindow.fullScreen.value = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('zerk/window'), (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    InputMode.pointer.value = false;
    NativeWindow.fullScreen.value = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('zerk/window'), null);
  });

  testWidgets('a window offers Full screen in the top-right corner', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const WindowControls(child: SizedBox.expand()),
    ));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(800, 450));
    await mouse.moveTo(const Offset(1550, 50));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);

    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'setFullScreen');
    expect(calls.single.arguments, isTrue);
    expect(NativeWindow.fullScreen.value, isTrue);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    await tester.binding.setSurfaceSize(null);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
