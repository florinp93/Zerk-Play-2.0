import 'package:flutter/widgets.dart';

import '../core/input_mode.dart';
import '../focus/focus_zone.dart';
import '../core/phone_bleed.dart';
import '../theme/tokens.dart';

class RowsScrollView extends StatelessWidget {
  const RowsScrollView({super.key, required this.controller, required this.children, this.top = 20});

  final RevealController controller;
  final List<Widget> children;
  final double top;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return ValueListenableBuilder(
      valueListenable: InputMode.pointer,
      builder: (context, pointer, _) => PhoneScrollShade(
        child: SingleChildScrollView(
        controller: controller,
        child: Padding(
          padding: EdgeInsets.only(top: top, bottom: pointer ? 60 : height * 0.5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      )),
    );
  }
}

class PageScrollView extends StatelessWidget {
  const PageScrollView({super.key, this.controller, required this.padding, required this.children});

  final ScrollController? controller;
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PhoneScrollShade(
        child: SingleChildScrollView(
          controller: controller,
          clipBehavior: Phone.on ? Clip.none : Clip.hardEdge,
          padding: Phone.on ? padding.copyWith(bottom: 48) : padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      );
}

class PhoneScrollShade extends StatefulWidget {
  const PhoneScrollShade({super.key, required this.child});

  final Widget child;

  @override
  State<PhoneScrollShade> createState() => _PhoneScrollShadeState();
}

class _PhoneScrollShadeState extends State<PhoneScrollShade> {
  final _shade = ValueNotifier(0.0);

  @override
  void dispose() {
    _shade.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (Phone.on && n.metrics.axis == Axis.vertical && n.depth == 0) {
      _shade.value = (n.metrics.pixels / 320).clamp(0.0, 0.96);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(fit: StackFit.passthrough, children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder(
                valueListenable: _shade,
                builder: (context, shade, _) => Phone.on && shade > 0
                    ? Bleed(child: ColoredBox(color: Zc.background.withValues(alpha: shade)))
                    : const SizedBox.expand(),
              ),
            ),
          ),
          widget.child,
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: PhoneBleed.underBackButton(context) ? 104 : 36,
            child: IgnorePointer(
              child: ValueListenableBuilder(
                valueListenable: _shade,
                builder: (context, shade, _) => Phone.on && shade > 0
                    ? Opacity(
                        opacity: shade / 0.96,
                        child: Bleed(
                          insets: EdgeInsets.only(top: PhoneBleed.of(context).top),
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Zc.background, Zc.background, Color(0x000B0B12)],
                                stops: [0, 0.6, 1],
                              ),
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),
        ]),
      );
}

class PhoneSplit extends StatelessWidget {
  const PhoneSplit({super.key, required this.leading, required this.gap, required this.body, this.center = false});

  final Widget leading;
  final double gap;
  final Widget body;
  final bool center;

  @override
  Widget build(BuildContext context) => Phone.portrait
      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [leading, SizedBox(height: gap / 2), body])
      : Row(
          crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [leading, SizedBox(width: gap), Expanded(child: body)],
        );
}
