import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'ui_sounds.dart';

web.AudioContext? _context;
final _buffers = <UiSound, web.AudioBuffer>{};

Future<void> load() async {
  try {
    final context = _context ??= web.AudioContext();
    for (final s in UiSound.values) {
      try {
        final response = await web.window.fetch('assets/assets/sounds/${s.name}.wav'.toJS).toDart;
        if (!response.ok) continue;
        final data = await response.arrayBuffer().toDart;
        _buffers[s] = await context.decodeAudioData(data).toDart;
      } catch (e) {
        debugPrint('[sounds] ${s.name}: $e');
      }
    }
  } catch (e) {
    debugPrint('[sounds] $e');
  }
}

void play(UiSound sound, TraversalDirection? direction) {
  final context = _context, buffer = _buffers[sound];
  if (context == null || buffer == null) return;
  try {
    if (context.state == 'suspended') unawaited(context.resume().toDart);
    context.createBufferSource()
      ..buffer = buffer
      ..connect(context.destination)
      ..start();
  } catch (_) {}
}
