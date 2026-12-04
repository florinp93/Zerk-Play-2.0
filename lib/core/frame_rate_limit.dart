import 'package:flutter/widgets.dart';

class ZerkBinding extends WidgetsFlutterBinding {
  static int maxFps = 0;

  static bool _created = false;

  static void ensureInitialized() {
    if (_created) return;
    _created = true;
    ZerkBinding();
  }

  Duration? _lastShown;
  bool _skipping = false;

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    final fps = maxFps, now = rawTimeStamp, last = _lastShown;
    if (fps > 0 && now != null && last != null && now >= last && now - last < Duration(microseconds: 1000000 ~/ fps - 1000)) {
      _skipping = true;
      platformDispatcher.scheduleFrame();
      return;
    }
    _skipping = false;
    _lastShown = now;
    super.handleBeginFrame(rawTimeStamp);
  }

  @override
  void handleDrawFrame() {
    if (_skipping) {
      _skipping = false;
      return;
    }
    super.handleDrawFrame();
  }
}
