import 'package:flutter/foundation.dart';

import '../core/emby/models/emby_item.dart';

final class ScreensaverFeed {
  ScreensaverFeed(this._fetch, {required this.usable, this.batch = 24, this.lowWater = 3});

  final Future<List<EmbyItem>> Function(int limit) _fetch;

  final bool Function(EmbyItem item) usable;

  final int batch;

  final int lowWater;

  final _items = <EmbyItem>[];
  final _seen = <String>{};
  int _index = -1;
  bool _exhausted = false;
  Future<void>? _loading;

  int get length => _items.length;

  bool get exhausted => _exhausted;

  EmbyItem? get current => _index < 0 || _items.isEmpty ? null : _items[_index];

  EmbyItem? get upcoming => _items.isEmpty ? null : _items[(_index + 1) % _items.length];

  Future<EmbyItem?> next() async {
    if (!_exhausted && _items.length - (_index + 1) <= lowWater) await more();
    if (_items.isEmpty) return null;
    _index = (_index + 1) % _items.length;
    return _items[_index];
  }

  Future<void> more() => _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    try {
      final fresh = [
        for (final item in await _fetch(batch))
          if (usable(item) && _seen.add(item.id)) item,
      ];
      if (fresh.isEmpty) _exhausted = true;
      _items.addAll(fresh);
    } catch (e) {
      debugPrint('[screensaver] items: $e');
      if (_items.isNotEmpty) _exhausted = true;
    }
  }
}
