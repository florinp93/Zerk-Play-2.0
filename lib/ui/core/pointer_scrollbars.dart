import 'package:flutter/material.dart';

import 'input_mode.dart';

class PointerScrollBehavior extends MaterialScrollBehavior {
  const PointerScrollBehavior();

  static const _hidden = WidgetStatePropertyAll<Color>(Colors.transparent);

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    return switch (getPlatform(context)) {
      TargetPlatform.linux || TargetPlatform.macOS || TargetPlatform.windows => ValueListenableBuilder<bool>(
          valueListenable: InputMode.pointer,
          child: child,
          builder: (context, pointer, child) => ScrollbarTheme(
            data: pointer
                ? ScrollbarTheme.of(context)
                : ScrollbarTheme.of(context).copyWith(
                    thumbColor: _hidden,
                    trackColor: _hidden,
                    trackBorderColor: _hidden,
                    thumbVisibility: const WidgetStatePropertyAll(false),
                    trackVisibility: const WidgetStatePropertyAll(false),
                  ),
            child: Scrollbar(controller: details.controller, interactive: pointer, child: child!),
          ),
        ),
      _ => child,
    };
  }
}
