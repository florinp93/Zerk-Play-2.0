import 'package:web/web.dart' as web;

import '../../lib/ui/core/ui_sounds.dart';
import 'dom.dart';
import 'keys.dart';

enum Dir { up, down, left, right }

abstract class Zone {
  int index = 0;
  bool focused = false;
  bool visited = false;

  Zone? upZone, downZone, leftZone, rightZone;

  int get count;

  double centerX(int i);

  bool step(Dir d);

  void render();

  void activate() {}

  void onFocus() {}

  web.HTMLElement? get focusTarget => null;

  void enter({double? fromX}) {
    if (!visited && fromX != null && count > 0) {
      var best = 0;
      var bestGap = double.infinity;
      for (var i = 0; i < count; i++) {
        final gap = (centerX(i) - fromX).abs();
        if (gap < bestGap) {
          bestGap = gap;
          best = i;
        }
      }
      index = best;
    }
    index = index.clamp(0, count - 1);
    visited = true;
  }
}

class ElementsZone extends Zone {
  ElementsZone(this.elements, {this.vertical = false, this.onActivate, this.onMove});

  final List<web.HTMLElement> elements;
  final bool vertical;
  final void Function(int index)? onActivate;
  final void Function(int index)? onMove;

  @override
  void onFocus() => onMove?.call(index);

  @override
  int get count => elements.length;

  @override
  double centerX(int i) {
    final r = elements[i].getBoundingClientRect();
    return r.left + r.width / 2;
  }

  @override
  bool step(Dir d) {
    final delta = switch (d) {
      Dir.up when vertical => -1,
      Dir.down when vertical => 1,
      Dir.left when !vertical => -1,
      Dir.right when !vertical => 1,
      _ => 0,
    };
    final next = index + delta;
    if (delta == 0 || next < 0 || next >= count) return false;
    index = next;
    return true;
  }

  @override
  void render() {
    for (var i = 0; i < elements.length; i++) {
      elements[i].toggle('focused', focused && i == index);
    }
  }

  @override
  web.HTMLElement? get focusTarget => elements[index];

  @override
  void activate() => onActivate?.call(index);
}

class GridZone extends ElementsZone {
  GridZone(super.elements, {required this.columns, super.onActivate, super.onMove});

  final int columns;

  @override
  bool step(Dir d) {
    final next = switch (d) {
      Dir.left when index % columns > 0 => index - 1,
      Dir.right when index % columns < columns - 1 && index + 1 < count => index + 1,
      Dir.up when index - columns >= 0 => index - columns,
      Dir.down when index + columns < count => index + columns,
      Dir.down when index ~/ columns < (count - 1) ~/ columns => count - 1,
      _ => -1,
    };
    if (next < 0) return false;
    index = next;
    return true;
  }
}

abstract class Page {
  Page(this.root);

  final web.HTMLElement root;

  List<Zone> get zones;

  Zone? current;

  bool active = false;

  bool get hasRail => true;

  bool get overlay => false;

  void zoneFocused(Zone zone) {}

  bool back() => false;

  bool handleKey(Key key) => false;

  void shown() {}

  void resumed() {}

  void dispose() {}
}

void focusQuietly(web.HTMLElement? e) {
  if (e == null) return;
  final ancestors = <(web.HTMLElement, num, num)>[];
  for (var p = e.parentElement; p != null; p = p.parentElement) {
    ancestors.add((p as web.HTMLElement, p.scrollLeft, p.scrollTop));
  }
  e.focus(web.FocusOptions(preventScroll: true));
  for (final (p, left, top) in ancestors) {
    if (p.scrollLeft != left) p.scrollLeft = left;
    if (p.scrollTop != top) p.scrollTop = top;
  }
}

abstract final class Nav {
  static Zone? _focus(Page page, Zone? zone, {double? fromX}) {
    if (zone == null || zone.count == 0) return null;
    final old = page.current;
    if (old != null && old != zone) {
      old.focused = false;
      old.render();
    }
    zone.enter(fromX: fromX);
    zone.focused = true;
    page.current = zone;
    zone.render();
    focusQuietly(zone.focusTarget);
    page.zoneFocused(zone);
    zone.onFocus();
    return zone;
  }

  static bool focusFirst(Page page) {
    for (final z in page.zones) {
      if (_focus(page, z) != null) return true;
    }
    return false;
  }

  static void refocus(Page page) {
    final z = page.current;
    if (z == null || z.count == 0 || !page.zones.contains(z)) {
      focusFirst(page);
    } else {
      _focus(page, z);
    }
  }

  static bool focusZone(Page page, Zone zone) => _focus(page, zone) != null;

  static bool move(Page page, Dir d) {
    final zone = page.current;
    if (zone == null) return focusFirst(page);
    if (zone.step(d)) {
      zone.render();
      focusQuietly(zone.focusTarget);
      zone.onFocus();
      UiSounds.play(UiSound.move);
      return true;
    }
    final fromX = zone.count == 0 || d == Dir.left || d == Dir.right ? null : zone.centerX(zone.index);
    final explicit = switch (d) {
      Dir.up => zone.upZone,
      Dir.down => zone.downZone,
      Dir.left => zone.leftZone,
      Dir.right => zone.rightZone,
    };
    Zone? target = explicit != null && explicit.count > 0 ? explicit : null;
    if (target == null && (d == Dir.up || d == Dir.down) && explicit == null) {
      final zones = page.zones;
      var i = zones.indexOf(zone);
      final delta = d == Dir.up ? -1 : 1;
      for (i += delta; i >= 0 && i < zones.length; i += delta) {
        if (zones[i].count > 0) {
          target = zones[i];
          break;
        }
      }
    }
    if (target == null) return false;
    _focus(page, target, fromX: fromX);
    UiSounds.play(UiSound.move);
    return true;
  }
}
