import 'dart:typed_data';

import 'trickplay.dart';

final class TrickplayFrame {
  TrickplayFrame(this.index);

  final int index;

  final source = (width: 160.0, height: 90.0);

  void paint(Object canvas, Object target) {}

  void dispose() {}
}

abstract base class Trickplay {
  Duration get interval;

  int get count;

  int indexAt(Duration t);

  Future<TrickplayFrame?> frame(int index) async => null;

  Future<void> preload(Duration position) async {}

  void stopPreload() {}

  void dispose() {}

  static List<int?> window(int center, int reach, int count) =>
      [for (var i = center - reach; i <= center + reach; i++) i >= 0 && i < count ? i : null];

  static int reach(double available, double width, {double gap = 6, int most = 2}) {
    for (var r = most; r > 0; r--) {
      if ((2 * r + 1) * width + 2 * r * gap <= available) return r;
    }
    return 0;
  }
}

final class SheetTrickplay extends Trickplay {
  SheetTrickplay(this.grid, Future<Uint8List?> Function(int sheet) fetch);

  final TrickplayGrid grid;

  @override
  Duration get interval => grid.interval;

  @override
  int get count => grid.count;

  @override
  int indexAt(Duration t) => grid.indexAt(t);
}

final class BifTrickplay extends Trickplay {
  BifTrickplay(this.bif);

  final BifIndex bif;

  @override
  Duration get interval => bif.interval;

  @override
  int get count => bif.count;

  @override
  int indexAt(Duration t) => bif.indexAt(t);
}
