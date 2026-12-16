import 'package:flutter/foundation.dart';

import '../../app/app_settings.dart';
import '../../core/host.dart';
import 'device_memory.dart';
import 'image_cache_stub.dart' if (dart.library.ui) 'image_cache_flutter.dart';

abstract final class Effects {
  static bool reduced = false;

  static const _lowMemoryMb = 3000;
  static const _defaultCacheBytes = 100 << 20;
  static const _reducedCacheBytes = 40 << 20;

  static int? _ramMb;
  static bool _ramRead = false;

  static int? get ramMb {
    if (!_ramRead) {
      _ramRead = true;
      _ramMb = _readRam();
    }
    return _ramMb;
  }

  static bool get lowMemory {
    final ram = ramMb;
    return ram != null && ram < _lowMemoryMb;
  }

  static void apply(ReduceEffects mode) {
    final next = switch (mode) {
      ReduceEffects.on => true,
      ReduceEffects.off => false,
      ReduceEffects.auto => Host.isAndroid && lowMemory,
    };
    setImageCacheBytes(next ? _reducedCacheBytes : _defaultCacheBytes);
    if (next != reduced || !_logged) {
      _logged = true;
      debugPrint('[effects] ${next ? 'reduced' : 'full'} (${mode.name}, ram ${ramMb ?? '?'} MB)');
    }
    reduced = next;
  }

  static bool _logged = false;

  static int? _readRam() => Host.isAndroid || Host.isLinux ? deviceMemoryMb() : null;
}
