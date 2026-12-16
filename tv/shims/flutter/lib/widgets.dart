import 'foundation.dart';

export 'foundation.dart';

enum TraversalDirection { up, right, down, left }

class DiagnosticsNode {
  String toDescription() => '';
}

class FlutterErrorDetails {
  String exceptionAsString() => '';
  DiagnosticsNode? get context => null;
  String? get library => null;
  StackTrace? get stack => null;
}

class FlutterError extends Error {
  FlutterError(this.message);

  final String message;

  static void Function(FlutterErrorDetails details)? onError;

  @override
  String toString() => message;
}

class Locale {
  const Locale(this.languageCode, [this.countryCode]);

  final String languageCode;
  final String? countryCode;

  String? get scriptCode => null;

  @override
  String toString() => countryCode == null ? languageCode : '${languageCode}_$countryCode';

  @override
  bool operator ==(Object other) => other is Locale && other.languageCode == languageCode && other.countryCode == countryCode;

  @override
  int get hashCode => Object.hash(languageCode, countryCode);
}

abstract class BuildContext {
  T? dependOnInheritedWidgetOfExactType<T extends InheritedWidget>();

  T? getInheritedWidgetOfExactType<T extends InheritedWidget>();
}

class Key {
  const Key(String value);
}

abstract class Widget {
  const Widget({Key? key});
}

abstract class InheritedWidget extends Widget {
  const InheritedWidget({super.key, required Widget child});
}

abstract class InheritedNotifier<T extends Listenable> extends InheritedWidget {
  const InheritedNotifier({super.key, this.notifier, required super.child});

  final T? notifier;
}

abstract class LocalizationsDelegate<T> {
  const LocalizationsDelegate();

  bool isSupported(Locale locale);

  Future<T> load(Locale locale);

  bool shouldReload(covariant LocalizationsDelegate<T> old);
}

class Localizations {
  static T? of<T>(BuildContext context, Type type) => null;
}

class TextScaler {
  const TextScaler();

  double scale(double value) => value;
}

abstract final class MediaQuery {
  static TextScaler textScalerOf(BuildContext context) => const TextScaler();
}

class PlatformDispatcher {
  static final instance = PlatformDispatcher();
  bool Function(Object error, StackTrace stack)? onError;
}

class WidgetsBinding {
  static final instance = WidgetsBinding();

  void addPostFrameCallback(void Function(Duration) callback) => Future.microtask(() => callback(Duration.zero));
}

class RouteSettings {
  String? get name => null;
}

class Route<T> {
  RouteSettings get settings => RouteSettings();
}

class NavigatorObserver {
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {}
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {}
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {}
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {}
}
