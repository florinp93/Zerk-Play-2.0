import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/emby/server_kind.dart';
import '../core/host.dart';
import '../data/season_events.dart';
import '../playback/player_settings.dart';
import 'app_settings.dart';
import 'interface_defaults.dart';
import 'release.dart';

final class HubFeatures {
  const HubFeatures({
    this.requests = false,
    this.together = false,
    this.profiles = false,
    this.redownload = false,
  });

  factory HubFeatures.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return HubFeatures(
      requests: j['requests'] == true,
      together: j['together'] == true,
      profiles: j['profiles'] == true,
      redownload: j['redownload'] == true,
    );
  }

  final bool requests;
  final bool together;
  final bool profiles;
  final bool redownload;
}

final class HubBranding {
  const HubBranding({this.name = '', this.logo, this.accent});

  factory HubBranding.fromJson(Object? raw, {Uri? hub}) {
    final j = raw is Map ? raw : const {};
    final logo = Uri.tryParse(j['logo'] as String? ?? '');
    final fromHub = logo != null &&
        hub != null &&
        (logo.isScheme('https') || logo.isScheme('http')) &&
        (hub.isScheme('https') || hub.isScheme('http')) &&
        logo.origin == hub.origin &&
        RegExp(r'/b/[A-Za-z0-9]+/[a-f0-9]{16}\.png$').hasMatch(logo.path);
    final hex = j['accent'] is String ? (j['accent'] as String).replaceFirst('#', '') : '';
    return HubBranding(
      name: j['name'] is String ? (j['name'] as String).trim() : '',
      logo: fromHub ? logo : null,
      accent: hex.length == 6 ? int.tryParse('ff$hex', radix: 16) : null,
    );
  }

  final String name;
  final Uri? logo;
  final int? accent;
}

final class OwnerHome {
  const OwnerHome({this.order = const [], this.hidden = const {}, this.rows = const []});

  factory OwnerHome.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return OwnerHome(
      order: [for (final id in j['order'] as List? ?? const []) if (id is String) id],
      hidden: {for (final id in j['hidden'] as List? ?? const []) if (id is String) id},
      rows: [
        for (final r in j['rows'] as List? ?? const [])
          if (r is Map && r['id'] is String)
            if (EventRow.fromJson(r) case final row?) (id: r['id'] as String, row: row),
      ],
    );
  }

  final List<String> order;
  final Set<String> hidden;
  final List<({String id, EventRow row})> rows;

  bool get isEmpty => order.isEmpty && hidden.isEmpty && rows.isEmpty;
}

final class OwnerCollections {
  const OwnerCollections({this.order = const [], this.films = const {}});

  factory OwnerCollections.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    List<String> keys(Object? v) => [for (final k in v is List ? v : const []) if (k is String) k];
    final films = j['films'] is Map ? j['films'] as Map : const {};
    return OwnerCollections(
      order: keys(j['order']),
      films: {for (final MapEntry(:key, :value) in films.entries) '$key': keys(value)},
    );
  }

  final List<String> order;
  final Map<String, List<String>> films;

  bool get hasOrder => order.isNotEmpty;

  static String key({int? tmdbId, required String id}) =>
      tmdbId != null ? 'tmdb:$tmdbId' : 'emby:${id.replaceAll('-', '').toLowerCase()}';

  List<T> sorted<T>(List<T> items, String Function(T) keyOf, List<String> order) {
    if (order.isEmpty) return items;
    final rank = {for (final (i, k) in order.indexed) k: i};
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final ra = rank[keyOf(a.$2)], rb = rank[keyOf(b.$2)];
        if (ra != null && rb != null) return ra.compareTo(rb);
        if (ra != null) return -1;
        if (rb != null) return 1;
        return a.$1.compareTo(b.$1);
      });
    return [for (final (_, item) in indexed) item];
  }
}

final class HubStatus {
  const HubStatus({this.up = true, this.maintenance = false, this.message = '', this.since});

  factory HubStatus.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return HubStatus(
      up: j['up'] != false,
      maintenance: j['maintenance'] == true,
      message: j['message'] is String ? (j['message'] as String).trim() : '',
      since: DateTime.tryParse(j['since'] as String? ?? ''),
    );
  }

  final bool up;
  final bool maintenance;
  final String message;
  final DateTime? since;
}

final class HubConfig {
  HubConfig(this.json)
      : serverName = (json['server'] as Map?)?['name'] as String? ?? '',
        serverUrl = (json['server'] as Map?)?['url'] as String? ?? '',
        serverKind = ServerKind.parse((json['server'] as Map?)?['kind'] as String?),
        base = Uri.tryParse(json['hub'] as String? ?? ''),
        features = HubFeatures.fromJson(json['features']),
        branding = HubBranding.fromJson(json['branding'], hub: Uri.tryParse(json['hub'] as String? ?? '')),
        home = OwnerHome.fromJson(json['home']),
        collections = OwnerCollections.fromJson(json['collections']),
        status = HubStatus.fromJson(json['status']),
        refreshAfter = Duration(hours: (json['refreshHours'] as num?)?.toInt() ?? 6);

  final Map<String, Object?> json;
  final String serverName;
  final String serverUrl;
  final ServerKind serverKind;
  final Uri? base;
  final HubFeatures features;
  final HubBranding branding;
  final OwnerHome home;
  final OwnerCollections collections;
  final HubStatus status;
  final Duration refreshAfter;

  String get displayName => branding.name.isNotEmpty ? branding.name : serverName;

  Map<Object?, Object?> get interfaceDefaults => _map('interface');

  Map<String, Object?> get playerDefaults => json['player'] is Map ? Map<String, Object?>.from(json['player'] as Map) : const {};

  List<Map<String, Object?>> get fixes => [
        for (final f in json['fixes'] as List? ?? const [])
          if (f is Map && f['id'] is String && f['setting'] is String) Map<String, Object?>.from(f),
      ];

  String _text(String key) => json[key] is String ? json[key] as String : '';

  Map _map(String key) => json[key] is Map ? json[key] as Map : const {};

  AppSettings applyTo(AppSettings s, {String? previousLanguage}) {
    final seerr = _map('seerr');
    final tv = _map('liveTv');
    final accounts = [
      for (final a in tv['xtreamAccounts'] as List? ?? const [])
        if (a is List && a.length == 2) ('${a[0]}', '${a[1]}'),
    ];
    final language = _text('metadataLanguage');
    final following = s.metadataLanguage == (s.hubMetadataLanguage ?? previousLanguage ?? '');
    return InterfaceDefaults.apply(s, interfaceDefaults).copyWith(
      tmdbApiKey: _text('tmdbApiKey'),
      mdblistApiKey: _text('mdblistApiKey'),
      metadataLanguage: following ? language : null,
      hubMetadataLanguage: following ? language : null,
      seerrUrl: seerr['enabled'] == true ? '${seerr['url']}' : '',
      seerrApiKey: seerr['enabled'] == true ? 'hub' : '',
      xtreamUrl: '${tv['xtreamUrl'] ?? ''}',
      xtreamAccounts: accounts,
      playlistUrl: '${tv['playlistUrl'] ?? ''}',
      playlistGuideUrl: '${tv['playlistGuideUrl'] ?? ''}',
      onboarded: true,
    );
  }
}

final class HubLinkException implements Exception {
  const HubLinkException(this.code, this.message);

  final String code;
  final String message;

  bool get dropsLink => code == 'revoked' || code == 'unknown-code' || code == 'inactive';

  @override
  String toString() => message;
}

final class HubInvite {
  HubInvite.fromJson(this.code, this.hub, Map<String, Object?> j)
      : server = j['server'] is String ? j['server'] as String : '',
        usable = j['usable'] == true,
        accessDays = (j['accessDays'] as num?)?.toInt(),
        mail = j['mail'] == true,
        oneTime = j['oneTime'] == true,
        existing = j['existing'] == true,
        url = j['url'] is String ? j['url'] as String : '',
        kind = ServerKind.parse(j['kind'] as String?);

  final String code;
  final String hub;
  final String server;
  final bool usable;
  final int? accessDays;
  final bool mail;
  final bool oneTime;
  final bool existing;
  final String url;
  final ServerKind kind;

  bool get canRetry => oneTime && url.isNotEmpty;

  bool get asksEmail => mail && accessDays != null;
}

abstract final class HubLink {
  static const _key = 'hub.link.v1';

  static String get defaultHub => Release.hub;

  static HubConfig? _config;
  static String? _code;
  static String? _hub;
  static DateTime? _linkedAt;

  static final changed = ValueNotifier<int>(0);

  static String? droppedMessage;

  static HubConfig? get config => _config;

  static bool get linked => _config != null;

  static Uri? get base => _config?.base;

  static HubFeatures get features => _config?.features ?? const HubFeatures();

  static String? get code => _code;

  static String get hub => _hub ?? defaultHub;

  static int _era = 0;

  static int get era => _era;

  static Future<String?> stored() async => (await SharedPreferences.getInstance()).getString(_key);

  static Future<void> restore(String? raw) async {
    await unlink();
    if (raw == null) return;
    await (await SharedPreferences.getInstance()).setString(_key, raw);
    await load();
    changed.value++;
  }

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, Object?>;
      _code = j['code'] as String?;
      _hub = j['hub'] as String?;
      _linkedAt = DateTime.tryParse(j['linkedAt'] as String? ?? '');
      final config = j['config'];
      if (config is Map<String, Object?>) _config = HubConfig(config);
      PlayerSettings.serverDefaults = _config?.playerDefaults ?? const {};
      _fixesDone = [for (final id in prefs.getStringList(_doneKey) ?? const <String>[]) id];
    } catch (e) {
      debugPrint('[hub] stored link unreadable: $e');
    }
  }

  static bool get due => olderThan(_config?.refreshAfter ?? Duration.zero);

  static bool olderThan(Duration age) {
    final at = _linkedAt;
    return _config != null && (at == null || DateTime.now().difference(at) > age);
  }

  static Uri _endpoint(String hub, [String path = '/api/app/link']) {
    var h = hub.trim();
    if (!h.contains('://')) h = 'https://$h';
    final uri = Uri.parse(h);
    return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: path);
  }

  static String _target(String? hub) => (hub == null || hub.trim().isEmpty) ? defaultHub : hub.trim();

  static Future<Map<String, Object?>> _call(String target, Future<http.Response> Function() send) async {
    final http.Response res;
    try {
      res = await send().timeout(const Duration(seconds: 30));
    } catch (e) {
      throw HubLinkException('unreachable', 'Could not reach $target. Check your connection and try again.');
    }
    Object? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      json = null;
    }
    if (res.statusCode == 200 && json is Map<String, Object?>) return json;
    final map = json is Map ? json : const {};
    throw HubLinkException('${map['code'] ?? 'http-${res.statusCode}'}', '${map['message'] ?? 'The hub answered ${res.statusCode}.'}');
  }

  static Uri _inviteEndpoint(String hub, String code) =>
      _endpoint(hub, '/api/app/invite/${code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '')}');

  static Future<HubInvite> invite(String code, {String? hub}) async {
    final target = _target(hub);
    final json = await _call(target, () => http.get(_inviteEndpoint(target, code), headers: {'accept': 'application/json'}));
    return HubInvite.fromJson(code, target, json);
  }

  static Future<String> acceptInvite(HubInvite invite, {required String username, required String password, String email = ''}) async {
    final json = await _call(
      invite.hub,
      () => http.post(
        _inviteEndpoint(invite.hub, invite.code),
        headers: {'content-type': 'application/json', 'accept': 'application/json'},
        body: jsonEncode({'username': username, 'password': password, if (email.isNotEmpty) 'email': email}),
      ),
    );
    final code = json['code'];
    if (code is! String || code.isEmpty) throw const HubLinkException('bad-config', 'The hub sent an incomplete setup.');
    return code;
  }

  static Future<({String code, String username, String? password})> useOneTime(HubInvite invite, {String? quickCode}) async {
    final device = await deviceId();
    final json = await _call(
      invite.hub,
      () => http.post(
        _inviteEndpoint(invite.hub, invite.code),
        headers: {'content-type': 'application/json', 'accept': 'application/json'},
        body: jsonEncode({'device': device, 'quickCode': ?quickCode}),
      ),
    );
    final code = json['code'], username = json['username'], password = json['password'];
    if (code is! String || username is! String || (password is! String && quickCode == null)) {
      throw const HubLinkException('bad-config', 'The hub sent an incomplete setup.');
    }
    return (code: code, username: username, password: password is String ? password : null);
  }

  static Future<String> deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var device = prefs.getString('hub.deviceId');
    if (device == null) {
      device = const Uuid().v4();
      await prefs.setString('hub.deviceId', device);
    }
    return device;
  }

  static const _doneKey = 'hub.fixesDone';

  static List<String> _fixesDone = [];

  static Future<void> markFixDone(String id) async {
    if (_fixesDone.contains(id)) return;
    _fixesDone = [..._fixesDone, id];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_doneKey, _fixesDone);
  }

  static bool fixDone(String id) => _fixesDone.contains(id);

  static Future<HubConfig> redeem(String code, {String? hub}) async {
    final prefs = await SharedPreferences.getInstance();
    final device = await deviceId();
    final era = _era;
    final target = _target(hub);
    if (target.isEmpty) throw const HubLinkException('no-hub', 'Enter the hub address your server owner gave you.');
    final http.Response res;
    try {
      res = await http
          .post(
            _endpoint(target),
            headers: {'content-type': 'application/json', 'accept': 'application/json'},
            body: jsonEncode({
              'code': code,
              'device': {
                'id': device,
                'name': Host.isAndroid ? 'Android TV' : Host.isLinux ? 'Linux' : 'Windows',
                'platform': Host.isAndroid ? 'androidtv' : Host.isLinux ? 'linux' : 'windows',
                'version': Release.name,
              },
              if (_fixesDone.isNotEmpty) 'fixesDone': _fixesDone,
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw HubLinkException('unreachable', 'Could not reach $target. Check your connection and try again.');
    }
    if (era != _era) throw const HubLinkException('superseded', 'The setup changed in the meantime.');
    Object? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      json = null;
    }
    if (res.statusCode != 200 || json is! Map<String, Object?>) {
      final map = json is Map ? json : const {};
      throw HubLinkException('${map['code'] ?? 'http-${res.statusCode}'}', '${map['message'] ?? 'The hub answered ${res.statusCode}.'}');
    }
    final config = HubConfig(json);
    if (config.serverUrl.isEmpty || config.base == null) {
      throw const HubLinkException('bad-config', 'The hub sent an incomplete setup.');
    }
    _config = config;
    _code = code;
    _hub = target;
    _linkedAt = DateTime.now();
    PlayerSettings.serverDefaults = config.playerDefaults;
    final pending = {for (final f in config.fixes) f['id']};
    _fixesDone = [for (final id in _fixesDone) if (pending.contains(id)) id];
    await prefs.setStringList(_doneKey, _fixesDone);
    await prefs.setString(_key, jsonEncode({
      'code': code,
      'hub': target,
      'linkedAt': _linkedAt!.toIso8601String(),
      'config': json,
    }));
    changed.value++;
    return config;
  }

  static Future<HubConfig?> refresh() async {
    final code = _code;
    if (code == null) return null;
    try {
      return await redeem(code, hub: _hub);
    } on HubLinkException catch (e) {
      debugPrint('[hub] refresh: ${e.code} ${e.message}');
      if (e.dropsLink) await unlink();
      rethrow;
    }
  }

  static final status = ValueNotifier<HubStatus?>(null);

  static DateTime? _statusAt;

  static Future<HubStatus?> checkStatus({bool force = false}) async {
    final base = _config?.base;
    if (base == null) return status.value = null;
    final now = DateTime.now();
    final last = _statusAt;
    if (!force && last != null && now.difference(last) < const Duration(seconds: 60)) return status.value;
    _statusAt = now;
    try {
      final res = await http.get(base.resolve('status'), headers: {'accept': 'application/json'}).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) status.value = HubStatus.fromJson(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (e) {
      debugPrint('[hub] status: $e');
    }
    return status.value;
  }

  static Future<List<Map<String, Object?>>?> fetchNotifications({required String token, required String userId}) async {
    final base = _config?.base;
    if (base == null) return null;
    final res = await http.get(base.resolve('notifications'), headers: {
      'accept': 'application/json',
      'x-emby-token': token,
      'x-emby-user-id': userId,
    }).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw HubLinkException('http-${res.statusCode}', 'The hub answered ${res.statusCode}.');
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    final items = json is Map ? json['items'] : null;
    return [for (final i in items is List ? items : const []) if (i is Map) Map<String, Object?>.from(i)];
  }

  static DateTime? _lastReport;

  static Future<void> report(Map<String, Object?> report) async {
    final code = _code;
    if (code == null || _config == null) return;
    final now = DateTime.now();
    final last = _lastReport;
    if (last != null && now.difference(last) < const Duration(seconds: 20)) return;
    _lastReport = now;
    try {
      final res = await http
          .post(
            _endpoint(hub).replace(path: '/api/app/report'),
            headers: {'content-type': 'application/json', 'accept': 'application/json'},
            body: jsonEncode({'code': code, 'device': await deviceId(), 'report': {...report, 'version': Release.name}}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) debugPrint('[hub] report: ${res.statusCode}');
    } catch (e) {
      debugPrint('[hub] report: $e');
    }
  }

  static Future<void> unlink() async {
    _era++;
    PlayerSettings.serverDefaults = const {};
    status.value = null;
    _config = null;
    _code = null;
    _hub = null;
    _linkedAt = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    changed.value++;
  }
}
