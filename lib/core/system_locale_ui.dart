import 'dart:ui' show PlatformDispatcher;

String systemLanguageCode() => PlatformDispatcher.instance.locale.languageCode;
