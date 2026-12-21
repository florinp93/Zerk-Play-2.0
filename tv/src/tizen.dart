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
  for (final key in const ['MediaPlayPause', 'MediaPlay', 'MediaPause', 'MediaStop', 'MediaFastForward', 'MediaRewind', 'ChannelUp', 'ChannelDown', 'Exit']) {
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

bool? _screenSaverOn;

void allowSystemScreenSaver(bool on) {
  if (_screenSaverOn == on) return;
  final apis = globalContext['webapis'];
  if (apis == null || apis.isUndefinedOrNull) return;
  try {
    final common = (apis as JSObject)['appcommon'] as JSObject;
    final states = common['AppCommonScreenSaverState'];
    final JSAny? value = states == null || states.isUndefinedOrNull
        ? (on ? 1 : 0).toJS
        : (states as JSObject)[on ? 'SCREEN_SAVER_ON' : 'SCREEN_SAVER_OFF'];
    common.callMethod('setScreenSaver'.toJS, value);
    _screenSaverOn = on;
  } catch (_) {}
}
