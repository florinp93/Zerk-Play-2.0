import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../lib/app/app_settings.dart';
import 'dom.dart';
import 'nav.dart';

const double screenWidth = 1920;
const double contentLeft = 96;
const double cardGap = 22;

extension PosterColumns on PosterSize {
  int get columns => ((screenWidth - contentLeft - 120 + cardGap) / (cardWidth + cardGap)).floor().clamp(1, 24);
}
const double rowGap = 44;
const double rowTitleHeight = 26 * 1.2 + 18;

class MediaRowZone extends Zone {
  MediaRowZone({
    required this.title,
    required this.items,
    required this.cardWidth,
    required this.areaHeight,
    required this.build,
    this.gap = cardGap,
    this.left = contentLeft,
    this.viewWidth = screenWidth,
    double? anchor,
    this.onFocusItem,
    this.onActivateItem,
  }) : anchor = anchor ?? left {
    root = div('media-row', [
      el('h2', cls: 'row-title', text: title)..px('left', left),
      _viewport = div('row-viewport', [_track = div('track')])..px('height', areaHeight),
    ])
      ..px('height', rowTitleHeight + areaHeight);
  }

  final String title;
  final List<Object> items;
  final double cardWidth;
  final double areaHeight;
  final double gap;
  final double left;
  final double viewWidth;
  final double anchor;
  final web.HTMLElement Function(Object data, int index) build;
  final void Function(Object data)? onFocusItem;
  final void Function(Object data)? onActivateItem;

  late final web.HTMLElement root;
  late final web.HTMLElement _viewport;
  late final web.HTMLElement _track;
  final _cards = <int, web.HTMLElement>{};
  double _scroll = 0;
  bool _live = false;

  double get pitch => cardWidth + gap;

  double get height => rowTitleHeight + areaHeight + rowGap;

  double get _maxScroll => math.max(0, left * 2 + items.length * pitch - gap - viewWidth);

  @override
  int get count => items.length;

  @override
  double centerX(int i) => left + i * pitch - _scroll + cardWidth / 2;

  set live(bool value) {
    if (_live == value) return;
    _live = value;
    _mount();
  }

  @override
  bool step(Dir d) {
    if (d == Dir.left && index > 0) {
      index--;
      return true;
    }
    if (d == Dir.right && index < items.length - 1) {
      index++;
      return true;
    }
    return false;
  }

  @override
  void render() {
    _scroll = (left + index * pitch - anchor).clamp(0, _maxScroll).toDouble();
    _track.moveTo(-_scroll, 0);
    _mount();
  }

  void _mount() {
    if (!_live) {
      for (final c in _cards.values) {
        c.remove();
      }
      _cards.clear();
      return;
    }
    final first = math.max(0, ((_scroll - left) / pitch).floor() - 2);
    final last = math.min(items.length - 1, ((_scroll + viewWidth) / pitch).ceil() + 2);
    _cards.removeWhere((i, c) {
      if (i >= first && i <= last) return false;
      c.remove();
      return true;
    });
    for (var i = first; i <= last; i++) {
      final card = _cards[i] ??= (build(items[i], i)
        ..px('left', left + i * pitch)
        ..px('width', cardWidth));
      if (card.parentNode == null) _track.appendChild(card);
      card.toggle('focused', focused && i == index);
    }
  }

  @override
  web.HTMLElement? get focusTarget => _cards[index];

  @override
  void onFocus() => onFocusItem?.call(items[index]);

  @override
  void activate() => onActivateItem?.call(items[index]);

  web.HTMLElement get viewport => _viewport;
}
