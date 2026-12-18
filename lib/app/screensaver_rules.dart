import 'dart:async';

import 'package:flutter/foundation.dart';

bool screensaverAllowed({
  required bool overPlayer,
  required bool playerOpen,
  required bool audio,
  required bool paused,
  required bool trailer,
}) {
  if (trailer) return false;
  if (!playerOpen) return true;
  if (!overPlayer) return false;
  return audio || paused;
}

Duration? screensaverDelay(int minutes) => minutes <= 0 ? null : Duration(minutes: minutes);

final class IdleWatch extends ChangeNotifier {
  IdleWatch({
    required this.allowed,
    this.recheck = const Duration(seconds: 15),
    this.watch = const Duration(seconds: 3),
    this.handBack = const Duration(hours: 1),
  });

  final bool Function() allowed;

  final Duration recheck;

  final Duration watch;

  final Duration handBack;

  Duration? _delay;
  Timer? _idle;
  Timer? _guard;
  Timer? _release;
  bool _active = false;
  bool _blocked = false;
  bool _handedBack = false;
  bool _disposed = false;

  Duration? get delay => _delay;

  bool get active => _active;

  bool get holdAwake => _delay != null && !_handedBack;

  set delay(Duration? value) {
    if (value == _delay) return;
    _delay = value;
    if (value == null) {
      _stop();
      _idle?.cancel();
      _idle = null;
      notifyListeners();
      return;
    }
    if (!_active) _arm(value);
    notifyListeners();
  }

  void input() {
    final wasActive = _active, wasHandedBack = _handedBack;
    _stop();
    _blocked = false;
    final d = _delay;
    if (d != null) _arm(d);
    if (wasActive || wasHandedBack) notifyListeners();
  }

  void show() {
    if (_active) return;
    _idle?.cancel();
    _idle = null;
    _active = true;
    _guard = Timer.periodic(watch, (_) {
      if (!allowed()) input();
    });
    _release = Timer(handBack, () {
      _handedBack = true;
      notifyListeners();
    });
    notifyListeners();
  }

  void _arm(Duration after) {
    _idle?.cancel();
    _idle = Timer(after, _fire);
  }

  void _fire() {
    _idle = null;
    if (_delay == null || _active) return;
    if (!allowed()) {
      _blocked = true;
      _arm(recheck);
      return;
    }
    if (_blocked) {
      _blocked = false;
      _arm(_delay!);
      return;
    }
    show();
  }

  void _stop() {
    _active = false;
    _handedBack = false;
    _guard?.cancel();
    _guard = null;
    _release?.cancel();
    _release = null;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    _idle?.cancel();
    super.dispose();
  }
}
