import 'package:flutter/widgets.dart';

class _NoDelegate extends LocalizationsDelegate<Object> {
  const _NoDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<Object> load(Locale locale) => Future.value(Object());

  @override
  bool shouldReload(_NoDelegate old) => false;
}

abstract final class GlobalMaterialLocalizations {
  static const LocalizationsDelegate<Object> delegate = _NoDelegate();
}

abstract final class GlobalCupertinoLocalizations {
  static const LocalizationsDelegate<Object> delegate = _NoDelegate();
}

abstract final class GlobalWidgetsLocalizations {
  static const LocalizationsDelegate<Object> delegate = _NoDelegate();
}
