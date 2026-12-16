import 'dart:convert';

import 'package:web/web.dart' as web;

class SharedPreferences {
  SharedPreferences._();

  static final _instance = SharedPreferences._();

  static Future<SharedPreferences> getInstance() async => _instance;

  static String _key(String key) => 'flutter.$key';

  Object? _get(String key) {
    final raw = web.window.localStorage.getItem(_key(key));
    return raw == null ? null : jsonDecode(raw);
  }

  Future<bool> _set(String key, Object value) async {
    web.window.localStorage.setItem(_key(key), jsonEncode(value));
    return true;
  }

  Set<String> getKeys() => {
        for (var i = 0; i < web.window.localStorage.length; i++)
          if (web.window.localStorage.key(i) case final k? when k.startsWith('flutter.')) k.substring(8),
      };

  bool containsKey(String key) => web.window.localStorage.getItem(_key(key)) != null;

  Object? get(String key) => _get(key);

  String? getString(String key) => _get(key) as String?;

  bool? getBool(String key) => _get(key) as bool?;

  int? getInt(String key) => (_get(key) as num?)?.toInt();

  double? getDouble(String key) => (_get(key) as num?)?.toDouble();

  List<String>? getStringList(String key) => (_get(key) as List?)?.cast<String>();

  Future<bool> setString(String key, String value) => _set(key, value);

  Future<bool> setBool(String key, bool value) => _set(key, value);

  Future<bool> setInt(String key, int value) => _set(key, value);

  Future<bool> setDouble(String key, double value) => _set(key, value);

  Future<bool> setStringList(String key, List<String> value) => _set(key, value);

  Future<bool> remove(String key) async {
    web.window.localStorage.removeItem(_key(key));
    return true;
  }

  Future<void> reload() async {}
}
