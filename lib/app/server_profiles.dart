import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/emby/server_kind.dart';

@immutable
final class ServerProfile {
  const ServerProfile({
    required this.url,
    required this.kind,
    required this.token,
    required this.userId,
    this.name = '',
    this.username = '',
    this.hubLink,
    this.moveFrom,
    this.settings = const {},
  });

  final String url;
  final ServerKind kind;
  final String token;
  final String userId;
  final String name;
  final String username;
  final String? hubLink;
  final String? moveFrom;
  final Map<String, Object?> settings;

  String get host => Uri.tryParse(url)?.host ?? url;

  String get label => name.isNotEmpty ? name : host;

  String get detail => username.isEmpty ? host : '$username · $host';

  static String _norm(String url) => url.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');

  bool isFor(String url, String userId) => _norm(this.url) == _norm(url) && this.userId == userId;

  Map<String, Object?> toJson() => {
        'url': url,
        'kind': kind.name,
        'token': token,
        'userId': userId,
        'name': name,
        'username': username,
        'hubLink': ?hubLink,
        'moveFrom': ?moveFrom,
        'settings': settings,
      };

  static ServerProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['url'], token = raw['token'], userId = raw['userId'];
    if (url is! String || token is! String || userId is! String || token.isEmpty || userId.isEmpty) return null;
    return ServerProfile(
      url: url,
      kind: ServerKind.parse(raw['kind'] as String?),
      token: token,
      userId: userId,
      name: raw['name'] is String ? raw['name'] as String : '',
      username: raw['username'] is String ? raw['username'] as String : '',
      hubLink: raw['hubLink'] is String ? raw['hubLink'] as String : null,
      moveFrom: raw['moveFrom'] is String ? raw['moveFrom'] as String : null,
      settings: raw['settings'] is Map ? Map<String, Object?>.from(raw['settings'] as Map) : const {},
    );
  }
}

abstract final class ServerProfiles {
  static const _key = 'servers.v1';

  static List<ServerProfile> parse(String? raw) {
    try {
      final list = raw == null ? null : jsonDecode(raw);
      return [for (final p in list is List ? list : const []) ?ServerProfile.fromJson(p)];
    } catch (e) {
      debugPrint('[servers] stored list unreadable: $e');
      return const [];
    }
  }

  static List<ServerProfile> upsert(List<ServerProfile> list, ServerProfile profile) {
    final at = list.indexWhere((p) => p.isFor(profile.url, profile.userId));
    if (at < 0) return [...list, profile];
    return [for (final (i, p) in list.indexed) i == at ? profile : p];
  }

  static List<ServerProfile> without(List<ServerProfile> list, String url, String userId) =>
      [for (final p in list) if (!p.isFor(url, userId)) p];

  static Future<List<ServerProfile>> load() async => parse((await SharedPreferences.getInstance()).getString(_key));

  static Future<void> save(List<ServerProfile> list) async =>
      (await SharedPreferences.getInstance()).setString(_key, jsonEncode([for (final p in list) p.toJson()]));
}
