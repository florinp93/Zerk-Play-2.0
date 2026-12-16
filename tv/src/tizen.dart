import 'dart:js_interop';
import 'dart:js_interop_unsafe';

JSObject? get _tizen {
  final tizen = globalContext['tizen'];
  if (tizen == null || tizen.isUndefinedOrNull) return null;
  return tizen as JSObject;
}

bool get isTizenApp => _tizen != null;

void registerTizenKeys() {
  final input = _tizen?['tvinputdevice'];
  if (input == null || input.isUndefinedOrNull) return;
  for (final key in const ['MediaPlayPause', 'MediaPlay', 'MediaPause', 'MediaStop', 'MediaFastForward', 'MediaRewind']) {
    try {
      (input as JSObject).callMethod('registerKey'.toJS, key.toJS);
    } catch (_) {}
  }
}

void exitTizenApp() {
  final application = _tizen?['application'];
  if (application == null || application.isUndefinedOrNull) return;
  try {
    ((application as JSObject).callMethod('getCurrentApplication'.toJS) as JSObject).callMethod('exit'.toJS);
  } catch (_) {}
}
