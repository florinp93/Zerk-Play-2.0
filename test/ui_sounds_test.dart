import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/ui/core/ui_sounds.dart';
import 'package:zerk_play/ui/core/ui_sounds_android.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('android effects follow the D-pad direction', () {
    expect(androidEffect(UiSound.move, TraversalDirection.up), 'up');
    expect(androidEffect(UiSound.move, TraversalDirection.left), 'left');
    expect(androidEffect(UiSound.move, null), 'down');
    expect(androidEffect(UiSound.select, null), 'click');
    expect(androidEffect(UiSound.back, null), 'click');
    expect(androidEffect(UiSound.error, null), 'invalid');
    expect(androidEffect(UiSound.bump, TraversalDirection.right), isNull);
  });

  test('android plays system sounds through the channel unless disabled', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('zerk/sounds'), (call) async {
      calls.add(call);
      return null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      UiSounds.enabled = true;
      UiSounds.play(UiSound.move, direction: TraversalDirection.right);
      UiSounds.play(UiSound.select);
      UiSounds.enabled = false;
      UiSounds.play(UiSound.error);
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((c) => '${c.method}:${c.arguments}'), ['play:right', 'play:click']);
    } finally {
      UiSounds.enabled = true;
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
