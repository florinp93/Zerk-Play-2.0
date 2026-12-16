import 'dart:math' as math;
import 'dart:typed_data';

export 'trickplay_stub.dart' if (dart.library.ui) 'trickplay_flutter.dart';

final class TrickplayGrid {
  const TrickplayGrid({
    required this.width,
    required this.height,
    required this.tileWidth,
    required this.tileHeight,
    required this.count,
    required this.interval,
  });

  final int width;
  final int height;
  final int tileWidth;
  final int tileHeight;
  final int count;
  final Duration interval;

  int get perSheet => tileWidth * tileHeight;

  int get sheets => (count + perSheet - 1) ~/ perSheet;

  int get sheetBytes => width * tileWidth * height * tileHeight * 4;

  static const maxSheetBytes = 64 << 20;

  List<int> sheetOrder(Duration position) {
    final near = indexAt(position) ~/ perSheet;
    return [for (var i = 0; i < sheets; i++) i]..sort((a, b) {
        final byDistance = (a - near).abs().compareTo((b - near).abs());
        return byDistance != 0 ? byDistance : b.compareTo(a);
      });
  }

  int indexAt(Duration t) {
    final ms = interval.inMilliseconds;
    if (ms <= 0 || t.inMilliseconds <= 0) return 0;
    return math.min(t.inMilliseconds ~/ ms, count - 1);
  }

  ({int sheet, int left, int top}) tileOf(int index) {
    final local = index % perSheet;
    return (sheet: index ~/ perSheet, left: local % tileWidth * width, top: local ~/ tileWidth * height);
  }

  static String _plainId(String id) => id.replaceAll('-', '').toLowerCase();

  static TrickplayGrid? fromJellyfin(Object? trickplay, String mediaSourceId, {int preferredWidth = 320}) {
    if (trickplay is! Map) return null;
    final wanted = _plainId(mediaSourceId);
    final widths = trickplay.entries.where((e) => _plainId('${e.key}') == wanted).firstOrNull?.value;
    if (widths is! Map) return null;
    final grids = widths.values.map(_parse).nonNulls.toList();
    final light = grids.where((g) => g.sheetBytes <= maxSheetBytes).toList();
    bool better(TrickplayGrid a, TrickplayGrid b) {
      final sharp = a.width >= preferredWidth;
      if (sharp != b.width >= preferredWidth) return sharp;
      return sharp ? a.width < b.width : a.width > b.width;
    }

    TrickplayGrid? best;
    for (final grid in light.isEmpty ? grids : light) {
      if (best == null || better(grid, best)) best = grid;
    }
    return best;
  }

  static TrickplayGrid? _parse(Object? raw) {
    if (raw is! Map) return null;
    int v(String key) => (raw[key] as num?)?.toInt() ?? 0;
    final grid = TrickplayGrid(
      width: v('Width'),
      height: v('Height'),
      tileWidth: v('TileWidth'),
      tileHeight: v('TileHeight'),
      count: v('ThumbnailCount'),
      interval: Duration(milliseconds: v('Interval')),
    );
    final ok = grid.width > 0 && grid.height > 0 && grid.tileWidth > 0 && grid.tileHeight > 0 && grid.count > 0 &&
        grid.interval > Duration.zero;
    return ok ? grid : null;
  }
}

final class BifIndex {
  BifIndex._(this._data, this._times, this._offsets);

  static const magic = [0x89, 0x42, 0x49, 0x46, 0x0d, 0x0a, 0x1a, 0x0a];
  static const _headerSize = 64;

  final Uint8List _data;
  final List<int> _times;
  final List<int> _offsets;

  int get count => _times.length;

  Duration get interval => count > 1
      ? Duration(milliseconds: (_times.last - _times.first) ~/ (count - 1))
      : const Duration(seconds: 10);

  static BifIndex? parse(Uint8List data) {
    if (data.length < _headerSize) return null;
    for (var i = 0; i < magic.length; i++) {
      if (data[i] != magic[i]) return null;
    }
    final bd = ByteData.sublistView(data);
    final n = bd.getUint32(12, Endian.little);
    var multiplier = bd.getUint32(16, Endian.little);
    if (multiplier == 0) multiplier = 1000;
    if (n == 0 || _headerSize + (n + 1) * 8 > data.length) return null;
    final times = <int>[], offsets = <int>[];
    for (var i = 0; i <= n; i++) {
      final at = _headerSize + i * 8;
      final offset = bd.getUint32(at + 4, Endian.little);
      if (offset > data.length || offsets.isNotEmpty && offset < offsets.last) return null;
      if (i < n) times.add(bd.getUint32(at, Endian.little) * multiplier);
      offsets.add(offset);
    }
    return BifIndex._(data, times, offsets);
  }

  int indexAt(Duration t) {
    final ms = t.inMilliseconds;
    var lo = 0, hi = _times.length - 1, found = 0;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_times[mid] <= ms) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }

  Uint8List frame(int index) => Uint8List.sublistView(_data, _offsets[index], _offsets[index + 1]);
}
