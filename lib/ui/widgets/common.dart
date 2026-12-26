import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/card_marks.dart';
import '../core/effects.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import 'focus_glow.dart';

class FocusFrame extends StatelessWidget {
  const FocusFrame({
    super.key,
    required this.focused,
    required this.child,
    this.radius = Zs.radius,
    this.scale = 1.06,
    this.ringColor = Colors.white,
    this.glowColor,
  });

  final bool focused;
  final Widget child;
  final double radius;
  final double scale;
  final Color ringColor;
  final Color? glowColor;

  @override
  Widget build(BuildContext context) {
    final r = CardMarks.rounded ? radius : 0.0;
    final framed = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        border: focused ? Border.all(color: ringColor, width: 3, strokeAlign: BorderSide.strokeAlignOutside) : null,
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(r), child: child),
    );
    return AnimatedScale(
      scale: focused ? scale : 1,
      duration: Zm.normal,
      curve: Zm.curve,
      child: FocusGlow(focused: focused, radius: r, color: glowColor ?? Zc.accent, child: framed),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = Zc.surfaceTop, this.textColor = Zc.text, this.icon, this.outlined = false});

  final String text;
  final Color color;
  final Color textColor;
  final IconData? icon;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: outlined ? Colors.transparent : color,
        borderRadius: BorderRadius.circular(8),
        border: outlined ? Border.all(color: textColor.withValues(alpha: 0.6), width: 1.5) : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 18, color: textColor), const SizedBox(width: 5)],
        Text(text, style: Zt.caption.copyWith(color: textColor, fontWeight: FontWeight.w700, fontSize: 16, letterSpacing: 0.4)),
      ]),
    );
  }
}

class RatingPill extends StatelessWidget {
  const RatingPill(this.value, {super.key});

  final double value;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.star_rounded, color: Zc.rating, size: 24),
      const SizedBox(width: 4),
      Text(value.toStringAsFixed(1), style: Zt.meta.copyWith(color: Zc.text)),
    ]);
  }
}

class ProgressStrip extends StatelessWidget {
  const ProgressStrip(this.value, {super.key, this.height = 5});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      color: Colors.black.withValues(alpha: 0.55),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: value.clamp(0.02, 1.0),
        child: Container(color: Zc.accent),
      ),
    );
  }
}

class MetaLine extends StatelessWidget {
  const MetaLine(this.parts, {super.key, this.leading = const [], this.trailing = const [], this.style});

  final List<String?> parts;
  final List<Widget> leading;
  final List<Widget> trailing;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final texts = parts.whereType<String>().where((s) => s.isNotEmpty).toList();
    if (Phone.on) {
      return Wrap(
        spacing: 18,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [...leading, for (final t in texts) Text(t, style: style ?? Zt.meta), ...trailing],
      );
    }
    final children = <Widget>[...leading];
    for (final t in texts) {
      if (children.isNotEmpty) children.add(Text('  ·  ', style: style ?? Zt.meta));
      children.add(Text(t, style: style ?? Zt.meta));
    }
    children.addAll(trailing);
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: children);
  }
}

class _CompactActions extends InheritedWidget {
  const _CompactActions({required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_CompactActions>() != null;

  @override
  bool updateShouldNotify(_CompactActions old) => false;
}

class TitleActions extends StatelessWidget {
  const TitleActions({super.key, required this.spacing, required this.runSpacing, required this.children});

  final double spacing;
  final double runSpacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!Phone.on) return Wrap(spacing: spacing, runSpacing: runSpacing, children: children);
    Widget row(Iterable<Widget> items) =>
        Wrap(runSpacing: 14, children: [for (final c in items) _GapAfter(gap: 14, child: c)]);
    final first = children.firstOrNull;
    if (!Phone.portrait || first is! TvButton || !first.primary) return row(children);
    return _CompactActions(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: EdgeInsets.only(right: Phone.side), child: first),
        const SizedBox(height: 16),
        row(children.skip(1)),
      ]),
    );
  }
}

class _GapAfter extends SingleChildRenderObjectWidget {
  const _GapAfter({required this.gap, required super.child});

  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGapAfter(gap);

  @override
  void updateRenderObject(BuildContext context, _RenderGapAfter renderObject) => renderObject.gap = gap;
}

class _RenderGapAfter extends RenderProxyBox {
  _RenderGapAfter(this._gap);

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  Size _with(Size s) => s.width == 0 ? Size.zero : Size(s.width + _gap, s.height);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_with(child!.getDryLayout(constraints.loosen())));

  @override
  void performLayout() {
    child!.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.constrain(_with(child!.size));
  }
}

class TvButton extends StatelessWidget {
  const TvButton({
    super.key,
    required this.label,
    this.icon,
    this.onSelect,
    this.primary = false,
    this.accent,
    this.autofocus = false,
    this.focusNode,
    this.compact = false,
    this.collapsed = false,
    this.iconColor,
    this.focusedIconColor,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;
  final Color? focusedIconColor;
  final VoidCallback? onSelect;
  final bool primary;
  final Color? accent;
  final bool autofocus;
  final FocusNode? focusNode;

  final bool compact;

  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      focusNode: focusNode,
      onSelect: onSelect,
      builder: (context, focused) {
        final bg = focused ? Colors.white : (primary ? accent ?? Zc.accent : Colors.white.withValues(alpha: 0.12));
        final fg = focused ? Zc.background : Colors.white;
        final ic = (focused ? focusedIconColor ?? iconColor : iconColor) ?? fg;
        if ((collapsed || !primary && _CompactActions.of(context)) && icon != null) {
          return ExpandingPill(focused: focused, primary: primary, accent: accent, leading: Icon(icon, color: ic, size: 30),
              label: Text(label, style: Zt.label.copyWith(color: fg, fontSize: 22)));
        }
        return AnimatedScale(
          scale: focused ? 1.06 : 1,
          duration: Zm.fast,
          curve: Zm.curve,
          child: FocusGlow(
            focused: focused,
            radius: 32,
            color: Colors.white,
            strength: 0.3,
            duration: Zm.fast,
            child: AnimatedContainer(
              duration: Zm.fast,
              height: 64,
              padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 30),
              width: compact ? 64 : null,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(32),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) Icon(icon, color: ic, size: 30),
                if (!compact) ...[
                  if (icon != null) const SizedBox(width: 10),
                  if (Phone.on)
                    Flexible(
                      child: Text(label,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.label.copyWith(color: fg, fontSize: 22)),
                    )
                  else
                    Text(label, style: Zt.label.copyWith(color: fg, fontSize: 22)),
                ],
              ]),
            ),
          ),
        );
      },
    );
  }
}

class ExpandingPill extends StatelessWidget {
  const ExpandingPill({
    super.key,
    required this.focused,
    required this.leading,
    required this.label,
    this.primary = false,
    this.accent,
    this.pad = 17,
  });

  final bool focused;
  final Widget leading;
  final Widget label;
  final bool primary;
  final Color? accent;

  final double pad;

  @override
  Widget build(BuildContext context) {
    final bg = focused ? Colors.white : (primary ? accent ?? Zc.accent : Colors.white.withValues(alpha: 0.12));
    return AnimatedScale(
      scale: focused ? 1.06 : 1,
      duration: Zm.fast,
      curve: Zm.curve,
      child: FocusGlow(
        focused: focused,
        radius: 32,
        color: Colors.white,
        strength: 0.3,
        duration: Zm.fast,
        child: AnimatedContainer(
          duration: Zm.fast,
          height: 64,
          constraints: const BoxConstraints(minWidth: 64),
          padding: EdgeInsets.only(left: pad, right: focused ? 30 : pad),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(32),
          ),
          child: AnimatedSize(
            duration: Zm.fast,
            curve: Zm.curve,
            alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              leading,
              if (focused) ...[const SizedBox(width: 12), label],
            ]),
          ),
        ),
      ),
    );
  }
}

class TitleArt extends StatelessWidget {
  const TitleArt({super.key, required this.title, this.subtitle, this.icon = Icons.movie_outlined});

  final String title;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final hue = (title.hashCode % 360).abs().toDouble();
    final c1 = HSLColor.fromAHSL(1, hue, 0.35, 0.22).toColor();
    final c2 = HSLColor.fromAHSL(1, (hue + 40) % 360, 0.40, 0.12).toColor();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c1, c2]),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: Colors.white38, size: 40),
        const SizedBox(height: 10),
        if (title.isNotEmpty)
          Text(title, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis,
              style: Zt.label.copyWith(color: Colors.white70)),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(subtitle!, textAlign: TextAlign.center, maxLines: 1, style: Zt.caption),
          ),
      ]),
    );
  }
}

const requestTint = ColorFilter.matrix(<double>[
  0.55, 0.35, 0.10, 0, 0,
  0.25, 0.65, 0.10, 0, 0,
  0.25, 0.35, 0.40, 0, 0,
  0, 0, 0, 1, 0,
]);

class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.width, this.height, this.radius = Zs.radius});

  final double? width;
  final double? height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100), value: 0.5);

  @override
  void initState() {
    super.initState();
    if (!Effects.reduced) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 0.7).animate(_c),
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(color: Zc.surfaceHigh, borderRadius: BorderRadius.circular(widget.radius)),
      ),
    );
  }
}

void showToast(BuildContext context, String text, {Duration duration = const Duration(seconds: 3), Widget? leading}) {
  final overlay = context is StatefulElement && context.state is OverlayState
      ? context.state as OverlayState
      : Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => Positioned(
      top: 60,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Zm.normal,
            builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, -16 * (1 - t)), child: child)),
            child: Material(
              color: Zc.surfaceTop,
              borderRadius: BorderRadius.circular(30),
              elevation: 12,
              child: Padding(
                padding: EdgeInsets.fromLTRB(leading == null ? 32 : 10, leading == null ? 16 : 10, 32, leading == null ? 16 : 10),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (leading != null) ...[leading, const SizedBox(width: 16)],
                  Text(text, style: Zt.label.copyWith(fontSize: 22)),
                ]),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future.delayed(duration, entry.remove);
}
