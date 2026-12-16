import 'dart:ui' as ui;

double screenPixelWidth() => ui.PlatformDispatcher.instance.implicitView?.physicalSize.width ?? 1920;
