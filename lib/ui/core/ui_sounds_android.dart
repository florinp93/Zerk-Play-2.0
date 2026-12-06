import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'ui_sounds.dart';

const _channel = MethodChannel('zerk/sounds');

String? androidEffect(UiSound sound, TraversalDirection? direction) => switch (sound) {
      UiSound.move => direction?.name ?? TraversalDirection.down.name,
      UiSound.select || UiSound.back => 'click',
      UiSound.error => 'invalid',
      UiSound.bump => null,
    };

void playAndroid(UiSound sound, TraversalDirection? direction) {
  final effect = androidEffect(sound, direction);
  if (effect == null) return;
  unawaited(_channel.invokeMethod<void>('play', effect).catchError((Object _) {}));
}
