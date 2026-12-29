import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:flutter/widgets.dart';

import '../theme/tokens.dart';
import 'input_mode.dart';
import 'phone_bleed.dart';

class TvScale extends StatefulWidget {
  const TvScale({super.key, required this.child, this.textScale = 1, this.interfaceScale = 1});

  static const designWidth = 1920.0;
  static const designHeight = 1080.0;
  static const maxHeight = 1200.0;

  final Widget child;

  final double textScale;

  final double interfaceScale;

  static double _interface = 1;

  static double get interface => _interface;

  static final videoUnderlay = ValueNotifier(false);

  static Size displaySize(FlutterView view) {
    try {
      final size = view.display.size;
      _displayMissing = false;
      return size;
    } on Error {
      if (!_displayMissing) debugPrint('[display] the display of this window is not reported, using the window size');
      _displayMissing = true;
      return view.physicalSize;
    }
  }

  static bool _displayMissing = false;

  static double decodeRatio(BuildContext context) {
    final view = View.maybeOf(context);
    final display = view == null ? null : displaySize(view);
    if (display == null || display.isEmpty) return MediaQuery.devicePixelRatioOf(context);
    return math.min(display.width / designWidth, display.height / designHeight) * _interface;
  }

  @override
  State<TvScale> createState() => _TvScaleState();
}

class _TvScaleState extends State<TvScale> {
  void _adopt(bool on, bool portrait) {
    if (Phone.on == on && Phone.portrait == portrait) return;
    Phone.on = on;
    Phone.portrait = portrait;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (on) InputMode.usePointer();
      void mark(Element e) {
        e.markNeedsBuild();
        e.visitChildren(mark);
      }
      (context as Element).visitChildren(mark);
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Phone.playback,
        builder: (context, _, _) => _scaled(context),
      );

  Widget _scaled(BuildContext context) {
    final interfaceScale = widget.interfaceScale;
    final textScale = widget.textScale;
    final child = widget.child;
    final mq = MediaQuery.of(context);
    return LayoutBuilder(builder: (context, box) {
      if (!box.hasBoundedWidth || !box.hasBoundedHeight || box.maxWidth == 0 || box.maxHeight == 0) return child;
      TvScale._interface = interfaceScale;
      final phone = Phone.fits(box.maxWidth, box.maxHeight);
      _adopt(phone, phone && box.maxHeight > box.maxWidth);
      final scale = phone
          ? Phone.scaleFor(box.maxWidth, box.maxHeight) * interfaceScale
          : Phone.playerFits(box.maxWidth, box.maxHeight)
              ? box.maxHeight / Phone.playerHeight * interfaceScale
              : math.min(box.maxWidth / TvScale.designWidth, box.maxHeight / TvScale.designHeight) * interfaceScale;
      final size = Size(
          box.maxWidth / scale, phone ? box.maxHeight / scale : math.min(box.maxHeight / scale, TvScale.maxHeight / interfaceScale));
      return ValueListenableBuilder<bool>(
        valueListenable: TvScale.videoUnderlay,
        builder: (context, underlay, child) => ColoredBox(color: underlay ? const Color(0x00000000) : Zc.background, child: child),
        child: Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: size.width * scale,
            height: size.height * scale,
            child: FittedBox(
              fit: BoxFit.fill,
              alignment: Alignment.topLeft,
              child: SizedBox.fromSize(
                size: size,
                child: MediaQuery(
                  data: mq.copyWith(
                    size: size,
                    devicePixelRatio: mq.devicePixelRatio * scale,
                    textScaler: textScale == 1 ? TextScaler.noScaling : TextScaler.linear(textScale),
                    padding: phone ? mq.padding / scale : EdgeInsets.zero,
                    viewPadding: phone ? mq.viewPadding / scale : EdgeInsets.zero,
                    viewInsets: phone ? mq.viewInsets / scale : null,
                  ),
                  child: _PhoneInsets(child: child),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _PhoneInsets extends StatelessWidget {
  const _PhoneInsets({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final safe = Phone.on ? mq.padding : EdgeInsets.zero;
    return Padding(
      padding: safe,
      child: MediaQuery(
        data: mq.copyWith(
          size: Size(mq.size.width - safe.horizontal, mq.size.height - safe.vertical),
          padding: EdgeInsets.zero,
          viewPadding: EdgeInsets.zero,
          viewInsets: mq.viewInsets.copyWith(bottom: math.max(0, mq.viewInsets.bottom - safe.bottom)),
        ),
        child: PhoneBleed(insets: safe, child: child),
      ),
    );
  }
}
