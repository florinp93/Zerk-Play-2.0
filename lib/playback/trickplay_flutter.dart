import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'trickplay.dart';

final class TrickplayFrame {
  TrickplayFrame(this.index, this.image, this.source);

  final int index;
  final ui.Image image;
  final ui.Rect source;

  void paint(ui.Canvas canvas, ui.Rect target) =>
      canvas.drawImageRect(image, source, target, ui.Paint()..filterQuality = ui.FilterQuality.medium);

  void dispose() => image.dispose();
}

abstract base class Trickplay {
  Duration get interval;

  int get count;

  int indexAt(Duration t);

  Future<TrickplayFrame?> frame(int index);

  Future<void> preload(Duration position) async {}

  void stopPreload() {}

  void dispose();

  static List<int?> window(int center, int reach, int count) =>
      [for (var i = center - reach; i <= center + reach; i++) i >= 0 && i < count ? i : null];

  static int reach(double available, double width, {double gap = 6, int most = 2}) {
    for (var r = most; r > 0; r--) {
      if ((2 * r + 1) * width + 2 * r * gap <= available) return r;
    }
    return 0;
  }

  static Future<ui.Image?> decode(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }
}

final class _ImageCache {
  _ImageCache(this.capacity);

  final int capacity;
  final _entries = <int, Future<ui.Image?>>{};
  bool disposed = false;

  Future<ui.Image?> get(int key, Future<ui.Image?> Function() load) {
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    final loading = load();
    _entries[key] = loading;
    while (_entries.length > capacity) {
      _release(_entries.remove(_entries.keys.first)!);
    }
    return loading;
  }

  static void _release(Future<ui.Image?> f) => f.then((image) => image?.dispose(), onError: (Object _) {});

  void dispose() {
    disposed = true;
    _entries.values.forEach(_release);
    _entries.clear();
  }
}

final class SheetTrickplay extends Trickplay {
  SheetTrickplay(this.grid, this._fetch);

  final TrickplayGrid grid;
  final Future<Uint8List?> Function(int sheet) _fetch;
  late final _sheets = _ImageCache((TrickplayGrid.maxSheetBytes ~/ grid.sheetBytes).clamp(1, 3));
  final _raw = <int, Uint8List>{};
  final _pending = <int, Future<Uint8List?>>{};
  bool _stopped = false;

  @override
  Duration get interval => grid.interval;

  @override
  int get count => grid.count;

  @override
  int indexAt(Duration t) => grid.indexAt(t);

  @override
  Future<TrickplayFrame?> frame(int index) async {
    if (index < 0 || index >= grid.count || _sheets.disposed) return null;
    final tile = grid.tileOf(index);
    final sheet = await _sheets.get(tile.sheet, () async => Trickplay.decode(await _bytes(tile.sheet)));
    if (sheet == null || _sheets.disposed) return null;
    final w = math.min(grid.width, sheet.width - tile.left), h = math.min(grid.height, sheet.height - tile.top);
    if (w <= 0 || h <= 0) return null;
    return TrickplayFrame(index, sheet.clone(),
        ui.Rect.fromLTWH(tile.left.toDouble(), tile.top.toDouble(), w.toDouble(), h.toDouble()));
  }

  int get _rawSize => _raw.values.fold(0, (n, b) => n + b.length);

  Future<Uint8List?> _bytes(int sheet) {
    final have = _raw[sheet];
    return have != null ? Future.value(have) : _pending[sheet] ??= _download(sheet);
  }

  Future<Uint8List?> _download(int sheet) async {
    try {
      final bytes = await _fetch(sheet);
      if (bytes != null && !_sheets.disposed) {
        _raw[sheet] = bytes;
        _trim(sheet);
      }
      return bytes;
    } catch (_) {
      return null;
    } finally {
      _pending.remove(sheet);
    }
  }

  void _trim(int around) {
    var total = _rawSize;
    final far = _raw.keys.toList()..sort((a, b) => (b - around).abs().compareTo((a - around).abs()));
    for (final sheet in far) {
      if (total <= TrickplayGrid.maxSheetBytes || sheet == around) break;
      total -= _raw.remove(sheet)!.length;
    }
  }

  @override
  Future<void> preload(Duration position) async {
    _stopped = false;
    final queue = grid.sheetOrder(position).where((s) => !_raw.containsKey(s)).toList();
    Future<void> worker() async {
      while (queue.isNotEmpty && !_stopped && !_sheets.disposed && _rawSize < TrickplayGrid.maxSheetBytes) {
        await _bytes(queue.removeAt(0));
      }
    }

    await Future.wait([worker(), worker()]);
  }

  @override
  void stopPreload() => _stopped = true;

  @override
  void dispose() {
    _stopped = true;
    _sheets.dispose();
    _raw.clear();
  }
}

final class BifTrickplay extends Trickplay {
  BifTrickplay(this.bif);

  final BifIndex bif;
  final _frames = _ImageCache(40);

  @override
  Duration get interval => bif.interval;

  @override
  int get count => bif.count;

  @override
  int indexAt(Duration t) => bif.indexAt(t);

  @override
  Future<TrickplayFrame?> frame(int index) async {
    if (index < 0 || index >= bif.count || _frames.disposed) return null;
    final image = await _frames.get(index, () => Trickplay.decode(bif.frame(index)));
    if (image == null || _frames.disposed) return null;
    return TrickplayFrame(index, image.clone(), ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()));
  }

  @override
  void dispose() => _frames.dispose();
}
