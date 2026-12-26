import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'scroll_arrows.dart';

double get contentLeft => Phone.on ? Phone.side : Zs.railCollapsed + 56;

double posterGridCardWidth(double width, int columns) =>
    ((width - contentLeft - Phone.right() - Zs.cardGap * (columns - 1)) / columns).clamp(100.0, 600.0);

int posterGridColumns(double width, double cardWidth) =>
    ((width - contentLeft - Phone.right() + Zs.cardGap) / (cardWidth * (Phone.portrait ? 0.75 : 1) + Zs.cardGap)).floor().clamp(1, 24);

double captionSpace(BuildContext context, double base) =>
    base + 48 * (MediaQuery.textScalerOf(context).scale(1) - 1).clamp(0.0, 2.0);

class MediaRow extends StatefulWidget {
  const MediaRow({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    required this.height,
    this.trailingTitle,
    this.gap = Zs.cardGap,
    this.left,
    this.idOf,
  });

  final double? left;

  double get inset => left ?? contentLeft;

  final String title;
  final Widget? trailingTitle;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final Object? Function(int index)? idOf;

  final double height;
  final double gap;

  @override
  State<MediaRow> createState() => _MediaRowState();
}

class _MediaRowState extends State<MediaRow> {
  late final _controller = RevealController(mode: RevealMode.anchored, anchor: widget.inset);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _itemAt(BuildContext context, int index) {
    final child = widget.itemBuilder(context, index);
    final id = widget.idOf?.call(index);
    return id == null ? child : KeyedSubtree(key: ValueKey(id), child: child);
  }

  int? _indexOfKey(Key key) {
    if (key is! ValueKey) return null;
    for (var i = 0; i < widget.itemCount; i++) {
      if (widget.idOf!(i) == key.value) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: EdgeInsets.only(left: widget.inset, bottom: 18),
        child: Row(children: [
          Text(widget.title, style: Zt.rowTitle),
          if (widget.trailingTitle != null) ...[const SizedBox(width: 16), widget.trailingTitle!],
        ]),
      ),
      SizedBox(
        height: widget.height,
        child: PointerScrollArrows(
          controller: _controller,
          leftInset: widget.inset,
          child: FocusZone(
            debugLabel: 'row:${widget.title}',
            child: ListView.separated(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
              padding: EdgeInsets.symmetric(horizontal: widget.inset),
              itemCount: widget.itemCount,
              separatorBuilder: (_, _) => SizedBox(width: widget.gap),
              itemBuilder: _itemAt,
              findItemIndexCallback: widget.idOf == null ? null : _indexOfKey,
            ),
          ),
        ),
      ),
    ]);
  }
}

class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key, required this.cardWidth, required this.cardHeight, this.count = 8});

  final double cardWidth;
  final double cardHeight;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: EdgeInsets.only(left: contentLeft, bottom: 18),
        child: SkeletonBox(width: 240, height: 28, radius: 6),
      ),
      SizedBox(
        height: cardHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: contentLeft),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: Zs.cardGap),
          itemBuilder: (_, _) => SkeletonBox(width: cardWidth, height: cardHeight),
        ),
      ),
    ]);
  }
}
