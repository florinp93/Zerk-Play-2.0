import 'package:flutter/material.dart';

import 'phone.dart';

class PhoneBleed extends InheritedWidget {
  const PhoneBleed({super.key, required this.insets, this.backButton = false, required super.child});

  final EdgeInsets insets;
  final bool backButton;

  static bool underBackButton(BuildContext context) =>
      Phone.on && (context.dependOnInheritedWidgetOfExactType<PhoneBleed>()?.backButton ?? false);

  static EdgeInsets of(BuildContext context) =>
      Phone.on ? context.dependOnInheritedWidgetOfExactType<PhoneBleed>()?.insets ?? EdgeInsets.zero : EdgeInsets.zero;

  @override
  bool updateShouldNotify(PhoneBleed old) => old.insets != insets || old.backButton != backButton;
}

class Bleed extends StatelessWidget {
  const Bleed({super.key, required this.child, this.insets});

  final Widget child;
  final EdgeInsets? insets;

  @override
  Widget build(BuildContext context) {
    final edges = insets ?? PhoneBleed.of(context);
    if (edges == EdgeInsets.zero) return child;
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth + edges.horizontal, height = box.maxHeight + edges.vertical;
      return Transform.translate(
        offset: Offset(-edges.left, -edges.top),
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: width,
          maxWidth: width,
          minHeight: height,
          maxHeight: height,
          child: child,
        ),
      );
    });
  }
}

Future<T?> showAppDialog<T>({required BuildContext context, required WidgetBuilder builder, bool barrierDismissible = true}) {
  if (!Phone.on) return showDialog<T>(context: context, barrierDismissible: barrierDismissible, builder: builder);
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: Colors.transparent,
    builder: (context) => Stack(fit: StackFit.expand, children: [
      const IgnorePointer(child: Bleed(child: ColoredBox(color: Colors.black54))),
      builder(context),
    ]),
  );
}

class BleedClipper extends CustomClipper<Rect> {
  const BleedClipper(this.insets);

  final EdgeInsets insets;

  @override
  Rect getClip(Size size) => insets.inflateRect(Offset.zero & size);

  @override
  bool shouldReclip(BleedClipper old) => old.insets != insets;
}
