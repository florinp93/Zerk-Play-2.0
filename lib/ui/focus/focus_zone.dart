import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/effects.dart';
import '../core/system_keyboard.dart';
import '../core/text_focus.dart';
import '../core/ui_sounds.dart';

class FocusZone extends StatefulWidget {
  const FocusZone({
    super.key,
    required this.child,
    this.debugLabel,
    this.autofocus = false,
    this.onEnter,
    this.preferredEntry,
    this.revealsTop = false,
  });

  final Widget child;
  final String? debugLabel;
  final bool autofocus;

  final FocusNode? Function()? preferredEntry;

  final VoidCallback? onEnter;

  final bool revealsTop;

  @override
  State<FocusZone> createState() => _FocusZoneState();

  static ZoneScopeNode? nodeOf(GlobalKey key) {
    final state = key.currentState;
    return state is _FocusZoneState ? state._node : null;
  }
}

class _FocusZoneState extends State<FocusZone> {
  late final ZoneScopeNode _node = ZoneScopeNode(debugLabel: widget.debugLabel ?? 'zone');

  @override
  void initState() {
    super.initState();
    _node.onEnter = widget.onEnter;
    _node.preferredEntry = widget.preferredEntry;
    _node.revealsTop = widget.revealsTop;
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _node.focusedChild == null && _node.items.isNotEmpty) ZoneNavigator.enter(_node);
      });
    }
  }

  @override
  void didUpdateWidget(FocusZone oldWidget) {
    super.didUpdateWidget(oldWidget);
    _node.onEnter = widget.onEnter;
    _node.preferredEntry = widget.preferredEntry;
    _node.revealsTop = widget.revealsTop;
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FocusScope(node: _node, autofocus: widget.autofocus, child: widget.child);
}

class ZoneScopeNode extends FocusScopeNode {
  ZoneScopeNode({super.debugLabel});

  VoidCallback? onEnter;
  FocusNode? Function()? preferredEntry;
  bool revealsTop = false;

  Iterable<FocusNode> get items => traversalDescendants.where(
        (n) => n is! FocusScopeNode && n.canRequestFocus && _zoneOf(n) == this && n.context != null,
      );

  FocusNode? get remembered {
    final f = focusedChild;
    if (f == null || f is FocusScopeNode || !f.canRequestFocus || f.context == null) return null;
    return f;
  }
}

ZoneScopeNode? _zoneOf(FocusNode node) {
  for (FocusNode? n = node.parent; n != null; n = n.parent) {
    if (n is ZoneScopeNode) return n;
  }
  return null;
}

abstract final class ZoneNavigator {
  static bool move(TraversalDirection dir) {
    final current = FocusManager.instance.primaryFocus;
    if (current == null || current.context == null) return false;
    final zone = current is ZoneScopeNode ? current : _zoneOf(current);
    if (zone == null) return current.focusInDirection(dir);

    if (current is ZoneScopeNode && current.items.isNotEmpty) {
      enter(current);
      UiSounds.play(UiSound.move, direction: dir);
      return true;
    }

    final from = current.rect;

    if (current is! ZoneScopeNode) {
      final next = _best(from, zone.items.where((n) => n != current), dir, (n) => n.rect);
      if (next != null) {
        next.requestFocus();
        UiSounds.play(UiSound.move, direction: dir);
        return true;
      }
    }

    final root = _routeScope(zone);
    final zones = <ZoneScopeNode>[
      for (final n in root.descendants)
        if (n is ZoneScopeNode && n != zone && !_isAncestor(n, zone) && !_isAncestor(zone, n) && n.items.isNotEmpty) n,
    ];
    final target = _best(zone.rect, zones, dir, (z) => z.rect, perpendicularFrom: from);
    if (target == null) {
      UiSounds.play(UiSound.bump);
      return false;
    }
    final vertical = dir == TraversalDirection.up || dir == TraversalDirection.down;
    final ahead = _rowScroll(target);
    final instant = ahead == null || ahead.pixels <= ahead.minScrollExtent + 0.5;
    enter(target, from: from, dir: dir);
    if (vertical && instant) _rewind(zone);
    UiSounds.play(UiSound.move, direction: dir);
    return true;
  }

  static const _rewindDuration = Duration(milliseconds: 420);

  static ScrollPosition? _rowScroll(ZoneScopeNode zone) {
    final first = zone.items.firstOrNull?.context;
    final zoneContext = zone.context;
    if (first == null || zoneContext == null) return null;
    final scrollable = Scrollable.maybeOf(first);
    if (scrollable == null || axisDirectionToAxis(scrollable.axisDirection) != Axis.horizontal) return null;
    var inside = false;
    scrollable.context.visitAncestorElements((e) {
      inside = e == zoneContext;
      return !inside;
    });
    return inside && scrollable.position.hasContentDimensions ? scrollable.position : null;
  }

  static bool _isRow(ZoneScopeNode zone, List<FocusNode> items) {
    if (_rowScroll(zone) != null) return true;
    if (items.length < 2) return items.isNotEmpty;
    final y = items.first.rect.center.dy;
    return items.every((n) => (n.rect.center.dy - y).abs() < 8);
  }

  static FocusNode? _firstOf(List<FocusNode> items) => items.isEmpty
      ? null
      : items.reduce((a, b) => b.rect.left < a.rect.left - 1 || (b.rect.left - a.rect.left).abs() <= 1 && b.rect.top < a.rect.top ? b : a);

  static void _rewind(ZoneScopeNode zone) {
    final position = _rowScroll(zone);
    if (position == null || position.pixels <= position.minScrollExtent + 0.5) return;
    if (Effects.reduced) {
      position.jumpTo(position.minScrollExtent);
    } else {
      position.animateTo(position.minScrollExtent, duration: _rewindDuration, curve: Curves.easeOutCubic);
    }
  }

  static void _enterRowStart(ZoneScopeNode zone) {
    final position = _rowScroll(zone);
    if (position == null || position.pixels <= position.minScrollExtent + 0.5) {
      _firstOf(zone.items.toList())?.requestFocus();
      zone.onEnter?.call();
      return;
    }
    final before = FocusManager.instance.primaryFocus;
    final done = Effects.reduced
        ? Future<void>.sync(() => position.jumpTo(position.minScrollExtent))
        : position.animateTo(position.minScrollExtent, duration: _rewindDuration, curve: Curves.easeOutCubic);
    done.whenComplete(() {
      if (FocusManager.instance.primaryFocus != before || zone.context == null) return;
      _firstOf(zone.items.toList())?.requestFocus();
      zone.onEnter?.call();
    });
  }

  static void enter(ZoneScopeNode zone, {Rect? from, TraversalDirection? dir}) {
    final preferred = zone.preferredEntry?.call();
    final hasPreferred = preferred != null && preferred.canRequestFocus;
    if (!hasPreferred) {
      final all = zone.items.toList();
      if (_isRow(zone, all)) {
        if (dir == TraversalDirection.up || dir == TraversalDirection.down) {
          _enterRowStart(zone);
          return;
        }
        if (_rowScroll(zone) != null && from != null) {
          all.sort((a, b) => (a.rect.center - from.center).distance.compareTo((b.rect.center - from.center).distance));
          all.first.requestFocus();
          zone.onEnter?.call();
          return;
        }
      }
    }
    final remembered = hasPreferred ? preferred : zone.remembered;
    if (remembered != null) {
      remembered.requestFocus();
    } else {
      final items = zone.items.toList();
      if (items.isEmpty) return;
      final anchor = from?.center ?? items.first.rect.center;
      final vertical = from != null && (dir == TraversalDirection.up || dir == TraversalDirection.down);
      double score(FocusNode n) {
        final r = n.rect;
        if (!vertical) return (r.center - anchor).distance;
        final overlap = math.min(r.right, from.right) - math.max(r.left, from.left);
        final edge = (r.left - from.left).abs();
        return overlap > 0 ? -overlap * 4 + edge : (r.center.dx - anchor.dx).abs() * 4 + edge;
      }
      items.sort((a, b) => score(a).compareTo(score(b)));
      items.first.requestFocus();
    }
    zone.onEnter?.call();
  }

  static FocusScopeNode _routeScope(FocusNode node) {
    final context = node.context;
    final subtree = context == null ? null : ModalRoute.of(context)?.subtreeContext;
    return subtree == null ? FocusManager.instance.rootScope : FocusScope.of(subtree);
  }

  static bool _isAncestor(FocusNode a, FocusNode b) {
    for (FocusNode? n = b.parent; n != null; n = n.parent) {
      if (n == a) return true;
    }
    return false;
  }

  static T? _best<T>(Rect from, Iterable<T> candidates, TraversalDirection dir, Rect Function(T) rectOf,
      {Rect? perpendicularFrom}) {
    final across = perpendicularFrom ?? from;
    T? best;
    var bestScore = double.infinity;
    for (final c in candidates) {
      final r = rectOf(c);
      if (r.isEmpty) continue;
      final double gap;
      final double cross;
      final bool overlap;
      switch (dir) {
        case TraversalDirection.left:
          if (r.center.dx >= from.center.dx - 1 || r.right > from.right) continue;
          gap = math.max(0, from.left - r.right);
          cross = (r.center.dy - across.center.dy).abs();
          overlap = r.top < across.bottom && r.bottom > across.top;
        case TraversalDirection.right:
          if (r.center.dx <= from.center.dx + 1 || r.left < from.left) continue;
          gap = math.max(0, r.left - from.right);
          cross = (r.center.dy - across.center.dy).abs();
          overlap = r.top < across.bottom && r.bottom > across.top;
        case TraversalDirection.up:
          if (r.center.dy >= from.center.dy - 1 || r.bottom > from.bottom) continue;
          gap = math.max(0, from.top - r.bottom);
          cross = _horizontalDistance(r, across);
          overlap = r.left < across.right && r.right > across.left;
        case TraversalDirection.down:
          if (r.center.dy <= from.center.dy + 1 || r.top < from.top) continue;
          gap = math.max(0, r.top - from.bottom);
          cross = _horizontalDistance(r, across);
          overlap = r.left < across.right && r.right > across.left;
      }
      final score = gap + cross * (overlap ? 0.1 : 2.5);
      if (score < bestScore) {
        bestScore = score;
        best = c;
      }
    }
    return best;
  }

  static double _horizontalDistance(Rect r, Rect from) {
    if (r.left <= from.center.dx && r.right >= from.center.dx) return 0;
    return math.min((r.left - from.center.dx).abs(), (r.right - from.center.dx).abs());
  }
}

class _ZoneMoveIntent extends Intent {
  const _ZoneMoveIntent(this.direction);

  final TraversalDirection direction;
}

class _ZoneMoveAction extends ContextAction<_ZoneMoveIntent> {
  @override
  bool isEnabled(_ZoneMoveIntent intent, [BuildContext? context]) {
    final field = focusedTextField();
    if (field == null) return true;
    final value = field.textEditingValue;
    final sel = value.selection;
    if (!sel.isValid) return true;
    return switch (intent.direction) {
      TraversalDirection.left => sel.isCollapsed && sel.baseOffset <= 0,
      TraversalDirection.right => sel.isCollapsed && sel.baseOffset >= value.text.length,
      _ => true,
    };
  }

  @override
  Object? invoke(_ZoneMoveIntent intent, [BuildContext? context]) {
    ZoneNavigator.move(intent.direction);
    return null;
  }
}

class ZoneNavigation extends StatelessWidget {
  const ZoneNavigation({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowUp): _ZoneMoveIntent(TraversalDirection.up),
        SingleActivator(LogicalKeyboardKey.arrowDown): _ZoneMoveIntent(TraversalDirection.down),
        SingleActivator(LogicalKeyboardKey.arrowLeft): _ZoneMoveIntent(TraversalDirection.left),
        SingleActivator(LogicalKeyboardKey.arrowRight): _ZoneMoveIntent(TraversalDirection.right),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
      },
      child: Actions(
        actions: {_ZoneMoveIntent: _ZoneMoveAction()},
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, event) => SystemKeyboard.handle(event) ?? KeyEventResult.ignored,
          child: child,
        ),
      ),
    );
  }
}

enum RevealMode {
  minimal,

  anchored,
}

class RevealBox extends StatefulWidget {
  const RevealBox({super.key, required this.child});

  final Widget child;

  @override
  State<RevealBox> createState() => _RevealBoxState();
}

class _RevealBoxState extends State<RevealBox> {
  @override
  Widget build(BuildContext context) => widget.child;
}

class RevealController extends ScrollController {
  RevealController({this.mode = RevealMode.minimal, this.anchor = 0, this.margin = 48, super.initialScrollOffset});

  static bool edgeScrolling = false;

  final RevealMode mode;
  final double anchor;
  final double margin;

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _SmoothWheelPosition(
        physics: physics,
        context: context,
        initialPixels: initialScrollOffset,
        keepScrollOffset: keepScrollOffset,
        oldPosition: oldPosition,
        debugLabel: debugLabel,
      );
}

class _SmoothWheelPosition extends ScrollPositionWithSingleContext {
  _SmoothWheelPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  static const _wheelDuration = Duration(milliseconds: 200);

  ScrollActivity? _wheelActivity;
  double _wheelTarget = 0;

  @override
  void pointerScroll(double delta) {
    if (delta == 0 || Effects.reduced) {
      _wheelActivity = null;
      super.pointerScroll(delta);
      return;
    }
    final from = activity != null && identical(activity, _wheelActivity) ? _wheelTarget : pixels;
    final target = (from + delta).clamp(minScrollExtent, maxScrollExtent);
    if ((target - pixels).abs() < 0.5) return;
    _wheelTarget = target;
    updateUserScrollDirection(delta < 0 ? ScrollDirection.forward : ScrollDirection.reverse);
    animateTo(target, duration: _wheelDuration, curve: Curves.easeOutCubic);
    _wheelActivity = activity;
  }

  void glideTo(double to, Duration duration) {
    final current = activity;
    final velocity = current is DrivenScrollActivity ? current.velocity : 0.0;
    final distance = to - pixels;
    final seconds = duration.inMicroseconds / Duration.microsecondsPerSecond;
    final slope = distance.abs() < 1 || velocity * distance <= 0 ? 0.0 : (velocity * seconds / distance).clamp(0.0, 3.0);
    _wheelActivity = null;
    animateTo(to, duration: duration, curve: slope < 0.2 ? Curves.easeOutCubic : _Glide(slope));
  }
}

class _Glide extends Curve {
  const _Glide(this.slope);

  final double slope;

  @override
  double transformInternal(double t) {
    final t2 = t * t;
    final t3 = t2 * t;
    return -2 * t3 + 3 * t2 + slope * (t3 - 2 * t2 + t);
  }
}

final _lastReveal = Expando<DateTime>('reveal');

void revealFocused(BuildContext context, {Duration duration = const Duration(milliseconds: 230)}) {
  RenderObject? target = context.findRenderObject();
  var scrollable = Scrollable.maybeOf(context);
  var top = false;
  for (FocusNode? n = Focus.maybeOf(context); n != null; n = n.parent) {
    if (n is ZoneScopeNode) {
      top = n.revealsTop;
      break;
    }
  }
  final box = context.findAncestorStateOfType<_RevealBoxState>();
  while (scrollable != null && target != null && target.attached) {
    final position = scrollable.position;
    if (box != null &&
        box.mounted &&
        axisDirectionToAxis(position.axisDirection) == Axis.vertical &&
        Scrollable.maybeOf(box.context) == scrollable) {
      target = box.context.findRenderObject() ?? target;
    }
    final viewport = RenderAbstractViewport.maybeOf(target);
    if (viewport == null) break;
    final controller = scrollable.widget.controller;
    final policy = controller is RevealController ? controller : RevealController();

    final leading = viewport.getOffsetToReveal(target, 0).offset;
    final trailing = viewport.getOffsetToReveal(target, 1).offset;
    double to;
    if (top && axisDirectionToAxis(position.axisDirection) == Axis.vertical) {
      to = position.minScrollExtent;
      top = false;
    } else if (policy.mode == RevealMode.anchored &&
        RevealController.edgeScrolling &&
        axisDirectionToAxis(position.axisDirection) == Axis.horizontal) {
      if (position.pixels > leading - policy.anchor) {
        to = leading - policy.anchor;
      } else if (position.pixels < trailing + policy.anchor) {
        to = trailing + policy.anchor;
      } else {
        to = position.pixels;
      }
    } else if (policy.mode == RevealMode.anchored) {
      to = leading - policy.anchor;
    } else if (trailing + policy.margin <= position.minScrollExtent) {
      to = position.minScrollExtent;
    } else if (position.pixels > leading - policy.margin) {
      to = leading - policy.margin;
    } else if (position.pixels < trailing + policy.margin) {
      to = trailing + policy.margin;
    } else {
      to = position.pixels;
    }
    to = to.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((to - position.pixels).abs() > 0.5) {
      if (Effects.reduced) {
        position.jumpTo(to);
      } else {
        final now = DateTime.now();
        final last = _lastReveal[position];
        final chained = last != null && now.difference(last) < duration;
        _lastReveal[position] = now;
        if (position is _SmoothWheelPosition) {
          position.glideTo(to, chained ? const Duration(milliseconds: 200) : duration);
        } else {
          position.animateTo(to, duration: duration, curve: Curves.easeOutCubic);
        }
      }
    }
    target = scrollable.context.findRenderObject();
    scrollable = Scrollable.maybeOf(scrollable.context);
  }
}
