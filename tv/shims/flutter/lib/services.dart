import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class PlatformException implements Exception {
  PlatformException({required this.code, this.message, this.details});

  final String code;
  final String? message;
  final Object? details;
}

class MissingPluginException implements Exception {}

class MethodCall {
  const MethodCall(this.method, [this.arguments]);

  final String method;
  final Object? arguments;
}

class MethodChannel {
  const MethodChannel(this.name);

  final String name;

  Future<T?> invokeMethod<T>(String method, [Object? arguments]) async => throw MissingPluginException();

  Future<Map<K, V>?> invokeMapMethod<K, V>(String method, [Object? arguments]) async => throw MissingPluginException();

  Future<List<T>?> invokeListMethod<T>(String method, [Object? arguments]) async => throw MissingPluginException();

  void setMethodCallHandler(Future<Object?> Function(MethodCall call)? handler) {}
}

class AssetBundle {
  static String get _base => switch (globalContext['zerkTvAssets']) { final JSString s => s.toDart, _ => '' };

  Future<ByteData> load(String key) async {
    final response = await web.window.fetch('${_base}assets/$key'.toJS).toDart;
    if (!response.ok) throw StateError('Asset $key: ${response.status}');
    return (await response.arrayBuffer().toDart).toDart.asByteData();
  }

  Future<String> loadString(String key) async {
    final response = await web.window.fetch('${_base}assets/$key'.toJS).toDart;
    if (!response.ok) throw StateError('Asset $key: ${response.status}');
    return (await response.text().toDart).toDart;
  }
}

final rootBundle = AssetBundle();
