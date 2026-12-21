import 'dart:async';

export 'dart:typed_data' show ByteData, Endian, Float32List, Float64List, Int32List, Int64List, Uint8List;

typedef VoidCallback = void Function();
typedef ValueChanged<T> = void Function(T value);
typedef DebugPrintCallback = void Function(String? message, {int? wrapWidth});

DebugPrintCallback debugPrint = (message, {wrapWidth}) => print(message);

const bool kIsWeb = true;
const bool kReleaseMode = bool.fromEnvironment('dart.vm.product');
const bool kProfileMode = false;
const bool kDebugMode = !kReleaseMode;

enum TargetPlatform { android, fuchsia, iOS, linux, macOS, windows }

TargetPlatform get defaultTargetPlatform => TargetPlatform.linux;

class _Immutable {
  const _Immutable();
}

const immutable = _Immutable();
const visibleForTesting = _Immutable();
const protected = _Immutable();
const mustCallSuper = _Immutable();

Future<R> compute<M, R>(FutureOr<R> Function(M message) callback, M message, {String? debugLabel}) async =>
    callback(message);

abstract class Listenable {
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
}

abstract class ValueListenable<T> extends Listenable {
  T get value;
}

class ChangeNotifier implements Listenable {
  final List<VoidCallback> _listeners = [];

  bool get hasListeners => _listeners.isNotEmpty;

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  void dispose() => _listeners.clear();

  void notifyListeners() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }
}

class ValueNotifier<T> extends ChangeNotifier implements ValueListenable<T> {
  ValueNotifier(this._value);

  T _value;

  @override
  T get value => _value;

  set value(T v) {
    if (v == _value) return;
    _value = v;
    notifyListeners();
  }
}

bool setEquals<T>(Set<T>? a, Set<T>? b) => a == null ? b == null : b != null && a.length == b.length && a.containsAll(b);

bool listEquals<T>(List<T>? a, List<T>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool mapEquals<K, V>(Map<K, V>? a, Map<K, V>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (!b.containsKey(e.key) || b[e.key] != e.value) return false;
  }
  return true;
}

class SynchronousFuture<T> implements Future<T> {
  SynchronousFuture(this._value);

  final T _value;

  @override
  Stream<T> asStream() => Stream.value(_value);

  @override
  Future<T> catchError(Function onError, {bool Function(Object error)? test}) => this;

  @override
  Future<R> then<R>(FutureOr<R> Function(T value) onValue, {Function? onError}) {
    final result = onValue(_value);
    return result is Future<R> ? result : SynchronousFuture<R>(result);
  }

  @override
  Future<T> timeout(Duration timeLimit, {FutureOr<T> Function()? onTimeout}) => Future.value(_value);

  @override
  Future<T> whenComplete(FutureOr<dynamic> Function() action) {
    final result = action();
    return result is Future ? result.then((_) => _value) : this;
  }
}
